import Foundation
import SafariAdblockShared

public struct UpdateConfiguration: Sendable {
    public var lists: [ListSpec]
    public var maxRulesPerBlocker: UInt32
    public var blockerCount: Int
    public var appBundleIdentifier: String

    public init(
        appBundleIdentifier: String,
        lists: [ListSpec] = ListSpec.defaults,
        maxRulesPerBlocker: UInt32 = RulesPipeline.defaultMaxRulesPerBlocker,
        blockerCount: Int = BlockerIdentity.blockerCount
    ) {
        self.appBundleIdentifier = appBundleIdentifier
        self.lists = lists
        self.maxRulesPerBlocker = maxRulesPerBlocker
        self.blockerCount = blockerCount
    }
}

/// One full update: download, convert, validate, store, reload. Any failure before the commit
/// leaves the previous rules untouched; a failed reload restores them.
public struct UpdateService: Sendable {
    private let group: AppGroup
    private let configuration: UpdateConfiguration
    private let fetcher: ListFetcher
    private let validator: any RulesValidating
    private let reloader: any ContentBlockerReloading

    public init(
        group: AppGroup, configuration: UpdateConfiguration, fetcher: ListFetcher = ListFetcher(),
        validator: any RulesValidating = WebKitRulesValidator(),
        reloader: any ContentBlockerReloading = SafariContentBlockerReloader()
    ) {
        self.group = group
        self.configuration = configuration
        self.fetcher = fetcher
        self.validator = validator
        self.reloader = reloader
    }

    /// Never throws: every outcome, failures included, is a status, also saved to `status.json`.
    public func run() async -> UpdateStatus {
        let status = await execute()
        try? FileManager.default.createDirectory(at: group.root, withIntermediateDirectories: true)
        try? status.write(to: group.statusFile)
        return status
    }

    private func execute() async -> UpdateStatus {
        let started = Date()
        var status = UpdateStatus(result: .failed, startedAt: started, finishedAt: started)

        func fail(_ stage: String, _ error: Error) -> UpdateStatus {
            status.failure = .init(stage: stage, message: "\(error)")
            status.finishedAt = Date()
            return status
        }

        // 1. Download. Nothing is written until every list passed its checks.
        var fetched: [FetchedList] = []
        do {
            for spec in configuration.lists {
                fetched.append(try await fetcher.fetch(spec))
            }
        } catch {
            return fail("fetch", error)
        }
        status.lists = fetched.map { .init(name: $0.name, lines: $0.lines, bytes: $0.bytes) }

        // 2. Convert off the main thread.
        let output: PipelineOutput
        do {
            output = try await RulesPipeline.convert(
                lists: fetched, maxRulesPerBlocker: configuration.maxRulesPerBlocker,
                blockerCount: configuration.blockerCount)
        } catch {
            return fail("convert", error)
        }
        status.outputRules = Int(output.stats.outputRules)
        status.rulesPerBlocker = output.stats.rulesPerBlocker.map(Int.init)
        status.skippedRules = Int(output.stats.skipped)

        // 3. Compile with WebKit so a bad rule file is reported as such, not as a reload error.
        for (index, json) in output.blockers.enumerated() {
            // Padding blockers hold the one-rule placeholder, which has no entry in the stats.
            let count = index < output.stats.rulesPerBlocker.count ? Int(output.stats.rulesPerBlocker[index]) : 1
            let v = await validator.validate(json: json, blocker: index + 1, rules: count)
            status.validation.append(v)
        }
        if let bad = status.validation.first(where: { $0.error != nil }) {
            return fail("validate", ValidationFailure(blocker: bad.blocker, message: bad.error ?? ""))
        }

        // 4. Store. Everything that rewrites base/ or active/ runs under the update lock.
        let lock: UpdateLock
        do {
            lock = try UpdateLock.acquire(in: group)
        } catch UpdateLockError.busy {
            return fail("busy", UpdateLockError.busy)
        } catch {
            return fail("store", error)
        }
        defer { lock.release() }

        let store = BlockerStore(group: group)
        store.sweepStaging()
        let rollback: BlockerStore.Rollback
        do {
            let staged = try RulesPipeline.stage(output, in: group)
            rollback = try store.commit(staged: staged, blockerCount: configuration.blockerCount)
        } catch {
            return fail("store", error)
        }

        status.activeBytes = activeSizes()

        // 5. Reload each blocker. Safari not knowing or not enabling the extension is not a rules problem:
        // the new rules stay and load when the extension is enabled. Any other failure undoes
        // the commit and reloads the previous rules.
        for n in 1...configuration.blockerCount {
            status.reload.append(await reloader.reload(identifier: extensionIdentifier(n)))
        }
        if let failed = status.reload.first(where: { $0.outcome == .failed }) {
            do {
                try store.rollback(rollback)
            } catch {
                // The backup stays on disk so the previous rules can be recovered by hand.
                status.activeBytes = activeSizes()
                return fail("rollback", RollbackFailure(
                    reload: failed.message ?? failed.identifier, rollback: "\(error)", backup: rollback.backup.lastPathComponent))
            }
            for n in 1...configuration.blockerCount {
                _ = await reloader.reload(identifier: extensionIdentifier(n))
            }
            store.discard(rollback)
            status.activeBytes = activeSizes()
            return fail("reload", ReloadFailure(identifier: failed.identifier, message: failed.message ?? ""))
        }
        store.discard(rollback)
        // Cached only after the rules are committed, so a failed update leaves lists/ as it was.
        do { try cacheLists(fetched) } catch { /* the cache is an optimisation; rules are already live */ }

        status.result = status.reload.contains { $0.outcome == .extensionNotFound || $0.outcome == .notEnabled } ? .extensionNotEnabled : .ok
        status.finishedAt = Date()
        return status
    }

    private func extensionIdentifier(_ n: Int) -> String {
        BlockerIdentity.extensionIdentifier(appBundleIdentifier: configuration.appBundleIdentifier, blocker: n)
    }

    private func activeSizes() -> [Int] {
        (1...configuration.blockerCount).map { n in
            let size = try? FileManager.default.attributesOfItem(atPath: group.activeFile(n).path)[.size] as? Int
            return size ?? 0
        }
    }

    private func cacheLists(_ lists: [FetchedList]) throws {
        try FileManager.default.createDirectory(at: group.listsDirectory, withIntermediateDirectories: true)
        for list in lists {
            try Data(list.text.utf8).write(
                to: group.listsDirectory.appendingPathComponent("\(list.name).txt"), options: .atomic)
        }
    }
}

struct ValidationFailure: Error, CustomStringConvertible {
    let blocker: Int
    let message: String
    var description: String { "blocker \(blocker) rejected by WebKit: \(message)" }
}

struct ReloadFailure: Error, CustomStringConvertible {
    let identifier: String
    let message: String
    var description: String { "reload of \(identifier) failed, previous rules restored: \(message)" }
}

struct RollbackFailure: Error, CustomStringConvertible {
    let reload: String
    let rollback: String
    let backup: String
    var description: String {
        "reload failed (\(reload)) and the previous rules could not be restored (\(rollback)); "
            + "the backup is kept in work/\(backup)"
    }
}
