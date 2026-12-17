import SafariAdblockShared
import XCTest
@testable import SafariAdblockKit

private struct StubValidator: RulesValidating {
    var error: String?
    func validate(json: String, blocker: Int, rules: Int) async -> UpdateStatus.Validation {
        .init(blocker: blocker, rules: rules, seconds: 0, error: error)
    }
}

private final class StubReloader: ContentBlockerReloading, @unchecked Sendable {
    let outcomes: [UpdateStatus.Reload.Outcome]
    private(set) var calls = 0
    /// Runs on every call, to break things between commit and rollback.
    var onReload: (() -> Void)?
    init(_ outcomes: [UpdateStatus.Reload.Outcome]) { self.outcomes = outcomes }
    func reload(identifier: String) async -> UpdateStatus.Reload {
        onReload?()
        defer { calls += 1 }
        return .init(identifier: identifier, outcome: outcomes[min(calls, outcomes.count - 1)])
    }
}

final class UpdateServiceTests: XCTestCase {
    private let spec = ListSpec(name: "golden", url: URL(string: "https://lists.example.test/golden.txt")!, minimumLines: 10)

    override func tearDown() {
        StubURLProtocol.replies = [:]
    }

    private func service(
        _ group: AppGroup, validatorError: String? = nil, reloads: [UpdateStatus.Reload.Outcome] = [.ok],
        reply: StubURLProtocol.Reply? = nil, onReload: (() -> Void)? = nil
    ) throws -> (UpdateService, StubReloader) {
        let body = Data(try goldenFixtureText().utf8)
        StubURLProtocol.replies = [spec.url.absoluteString: reply ?? .body(body, status: 200)]
        let reloader = StubReloader(reloads)
        reloader.onReload = onReload
        let service = UpdateService(
            group: group,
            configuration: UpdateConfiguration(appBundleIdentifier: "test.app", lists: [spec]),
            fetcher: ListFetcher(session: StubURLProtocol.session()),
            validator: StubValidator(error: validatorError),
            reloader: reloader)
        return (service, reloader)
    }

    private func activeText(_ group: AppGroup) -> String? { try? String(contentsOf: group.activeFile(1), encoding: .utf8) }

    func testSuccessfulUpdateWritesRulesAndStatus() async throws {
        let group = try makeTemporaryGroup()
        let (service, reloader) = try service(group)
        let status = await service.run()
        XCTAssertEqual(status.result, .ok)
        XCTAssertEqual(status.exitCode, 0)
        XCTAssertEqual(status.outputRules, 10)
        XCTAssertEqual(status.reload.map(\.identifier), ["test.app.ContentBlocker1"])
        XCTAssertEqual(reloader.calls, 1)
        XCTAssertGreaterThan(status.activeBytes[0], 0)
        XCTAssertNotNil(activeText(group))
        let saved = try UpdateStatus.read(from: group.statusFile)  // dates are stored to the second
        XCTAssertEqual(saved.result, status.result)
        XCTAssertEqual(saved.lists, status.lists)
        XCTAssertEqual(saved.activeBytes, status.activeBytes)
        XCTAssertTrue(FileManager.default.fileExists(atPath: group.listsDirectory.appendingPathComponent("golden.txt").path))
    }

    func testFetchFailureKeepsPreviousRules() async throws {
        let group = try makeTemporaryGroup()
        _ = await (try service(group)).0.run()
        let before = activeText(group)

        let status = await (try service(group, reply: .failure(.timedOut))).0.run()
        XCTAssertEqual(status.result, .failed)
        XCTAssertEqual(status.failure?.stage, "fetch")
        XCTAssertEqual(status.exitCode, 1)
        XCTAssertEqual(activeText(group), before)
    }

    func testCompileErrorIsReportedAsValidationNotReload() async throws {
        let group = try makeTemporaryGroup()
        let (service, reloader) = try service(group, validatorError: "Failed to parse the JSON String.")
        let status = await service.run()
        XCTAssertEqual(status.result, .failed)
        XCTAssertEqual(status.failure?.stage, "validate")
        XCTAssertEqual(reloader.calls, 0)
        XCTAssertNil(activeText(group))
    }

    func testExtensionNotEnabledKeepsNewRulesAndHasOwnExitCode() async throws {
        let group = try makeTemporaryGroup()
        let (service, _) = try service(group, reloads: [.notEnabled])
        let status = await service.run()
        XCTAssertEqual(status.result, .extensionNotEnabled)
        XCTAssertEqual(status.exitCode, 3)
        XCTAssertNil(status.failure)
        XCTAssertNotNil(activeText(group))
    }

    func testFailedReloadRestoresPreviousRules() async throws {
        let group = try makeTemporaryGroup()
        _ = await (try service(group)).0.run()
        let before = activeText(group)
        // Change the list so the second run produces different rules.
        let changed = Data((try goldenFixtureText() + "||extra.example.test^\n").utf8)
        let (service, reloader) = try service(group, reloads: [.failed, .ok], reply: .body(changed, status: 200))

        let status = await service.run()
        XCTAssertEqual(status.result, .failed)
        XCTAssertEqual(status.failure?.stage, "reload")
        XCTAssertEqual(activeText(group), before)
        XCTAssertEqual(reloader.calls, 2, "previous rules are reloaded after the restore")
    }

    func testFailedRollbackKeepsBackupAndReportsRollbackStage() async throws {
        let group = try makeTemporaryGroup()
        _ = await (try service(group)).0.run()
        let before = activeText(group)
        let changed = Data((try goldenFixtureText() + "||extra.example.test^\n").utf8)
        // Destroy the backup after the commit, so restoring base/ must fail.
        let breakBackup = {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: group.workDirectory.path)) ?? []
            for name in names where name.hasPrefix("backup-") {
                try? FileManager.default.removeItem(
                    at: group.workDirectory.appendingPathComponent(name).appendingPathComponent("base"))
            }
        }
        let (service, reloader) = try service(
            group, reloads: [.failed], reply: .body(changed, status: 200), onReload: breakBackup)

        let status = await service.run()
        XCTAssertEqual(status.result, .failed)
        XCTAssertEqual(status.failure?.stage, "rollback")
        XCTAssertEqual(status.exitCode, 1)
        XCTAssertFalse(status.failure?.message.contains("restored)") ?? true)
        XCTAssertNotEqual(activeText(group), before, "active was not restored, and the status says so")
        XCTAssertEqual(reloader.calls, 1, "no reload of rules that were not restored")
        let names = try FileManager.default.contentsOfDirectory(atPath: group.workDirectory.path)
        XCTAssertTrue(names.contains { $0.hasPrefix("backup-") }, "backup kept for recovery")
    }

    func testSecondUpdateWhileLockIsHeldReportsBusy() async throws {
        let group = try makeTemporaryGroup()
        let lock = try UpdateLock.acquire(in: group)
        let status = await (try service(group)).0.run()
        XCTAssertEqual(status.result, .failed)
        XCTAssertEqual(status.failure?.stage, "busy")
        XCTAssertNil(activeText(group))

        lock.release()
        let retry = await (try service(group)).0.run()
        XCTAssertEqual(retry.result, .ok)
    }

    func testListsCacheIsUntouchedWhenUpdateFails() async throws {
        let group = try makeTemporaryGroup()
        let (service, _) = try service(group, validatorError: "bad")
        _ = await service.run()
        XCTAssertFalse(FileManager.default.fileExists(atPath: group.listsDirectory.path))
    }
}
