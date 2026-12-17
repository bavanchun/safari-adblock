import Foundation
import SafariAdblockShared

/// Moves staged rules into `base/` and publishes them to `active/`, and can undo the last commit.
/// Callers hold `UpdateLock` around commit, reload and rollback.
///
/// Today `active` is a plain copy of `base`. Allowlist assembly, which has to rewrite `active`
/// from `base`, plugs in at `publish`.
public struct BlockerStore: Sendable {
    public struct Rollback: Sendable {
        fileprivate let hadBase: Bool
        /// Blocker numbers whose active file existed before the commit (copied into `backup`).
        fileprivate let hadActive: Set<Int>
        fileprivate let blockerCount: Int
        /// Per-run directory holding what the commit replaced.
        public let backup: URL
    }

    private let group: AppGroup

    public init(group: AppGroup) {
        self.group = group
    }

    /// Removes staging directories left by runs that were killed. Call while holding the lock.
    public func sweepStaging() {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: group.workDirectory.path)) ?? []
        for name in names where name.hasPrefix("staging-") {
            try? fm.removeItem(at: group.workDirectory.appendingPathComponent(name))
        }
    }

    /// Replaces `base/` with the staged directory and the active files with its blockers.
    /// On failure the previous state is restored and the staged directory removed before the
    /// error is thrown.
    public func commit(staged: URL, blockerCount: Int) throws -> Rollback {
        let fm = FileManager.default
        let backup = group.workDirectory.appendingPathComponent("backup-\(UUID().uuidString)", isDirectory: true)
        var baseMoved = false
        var stagedMoved = false
        var hadActive = Set<Int>()
        var hadBase = false

        func token() -> Rollback {
            Rollback(hadBase: hadBase, hadActive: hadActive, blockerCount: blockerCount, backup: backup)
        }

        do {
            try fm.createDirectory(at: group.activeDirectory, withIntermediateDirectories: true)
            try fm.createDirectory(at: backup, withIntermediateDirectories: true)
            for n in 1...blockerCount where fm.fileExists(atPath: group.activeFile(n).path) {
                try fm.copyItem(at: group.activeFile(n), to: backupFile(n, in: backup))
                hadActive.insert(n)
            }
            hadBase = fm.fileExists(atPath: group.baseDirectory.path)
            if hadBase {
                try fm.moveItem(at: group.baseDirectory, to: backup.appendingPathComponent("base", isDirectory: true))
                baseMoved = true
            }
            try fm.moveItem(at: staged, to: group.baseDirectory)
            stagedMoved = true
            for n in 1...blockerCount {
                try replace(group.activeFile(n), withContentsOf: group.baseFile(n))
            }
        } catch {
            try? fm.removeItem(at: staged)
            if baseMoved || stagedMoved {
                // Keep the backup if putting things back fails, so the rules can be recovered.
                if (try? self.rollback(token())) != nil { try? fm.removeItem(at: backup) }
            } else {
                try? fm.removeItem(at: backup)
            }
            throw error
        }
        return token()
    }

    /// Puts back what `commit` replaced. The backup is kept; call `discard` when finished.
    public func rollback(_ token: Rollback) throws {
        let fm = FileManager.default
        try? fm.removeItem(at: group.baseDirectory)
        if token.hadBase {
            try fm.moveItem(at: token.backup.appendingPathComponent("base", isDirectory: true), to: group.baseDirectory)
        }
        for n in 1...token.blockerCount {
            if token.hadActive.contains(n) {
                try replace(group.activeFile(n), withContentsOf: backupFile(n, in: token.backup))
            } else {
                try? fm.removeItem(at: group.activeFile(n))
            }
        }
    }

    /// Drops the backup once a commit is final or has been rolled back.
    public func discard(_ token: Rollback) {
        try? FileManager.default.removeItem(at: token.backup)
    }

    private func backupFile(_ n: Int, in backup: URL) -> URL {
        backup.appendingPathComponent("active-\(AppGroup.blockerFileName(n))")
    }

    /// Copies next to the target and renames over it, so a reader sees the old or the new file.
    private func replace(_ target: URL, withContentsOf source: URL) throws {
        let fm = FileManager.default
        let tmp = target.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).tmp")
        try fm.copyItem(at: source, to: tmp)
        do {
            if fm.fileExists(atPath: target.path) {
                _ = try fm.replaceItemAt(target, withItemAt: tmp)
            } else {
                try fm.moveItem(at: tmp, to: target)
            }
        } catch {
            try? fm.removeItem(at: tmp)
            throw error
        }
    }
}
