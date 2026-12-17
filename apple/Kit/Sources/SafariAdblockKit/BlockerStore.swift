import Foundation
import SafariAdblockShared

/// Moves staged rules into `base/` and publishes them to `active/`, and can undo the last commit.
///
/// Today `active` is a plain copy of `base`. Allowlist assembly, which has to rewrite `active`
/// from `base`, plugs in at `publish`.
public struct BlockerStore: Sendable {
    public struct Rollback: Sendable {
        fileprivate let hadBase: Bool
        /// Blocker numbers whose active file existed before the commit (copied to `work/backup`).
        fileprivate let hadActive: Set<Int>
        fileprivate let blockerCount: Int
    }

    private let group: AppGroup
    private var backupDirectory: URL { group.workDirectory.appendingPathComponent("backup", isDirectory: true) }

    public init(group: AppGroup) {
        self.group = group
    }

    /// Replaces `base/` with the staged directory and the active files with its blockers.
    /// On a failure part-way through, the previous state is restored before the error is thrown.
    public func commit(staged: URL, blockerCount: Int) throws -> Rollback {
        let fm = FileManager.default
        try fm.createDirectory(at: group.activeDirectory, withIntermediateDirectories: true)
        try? fm.removeItem(at: backupDirectory)
        try fm.createDirectory(at: backupDirectory, withIntermediateDirectories: true)

        var hadActive = Set<Int>()
        for n in 1...blockerCount where fm.fileExists(atPath: group.activeFile(n).path) {
            try fm.copyItem(at: group.activeFile(n), to: backupFile(n))
            hadActive.insert(n)
        }
        let hadBase = fm.fileExists(atPath: group.baseDirectory.path)
        if hadBase {
            try fm.moveItem(at: group.baseDirectory, to: backupDirectory.appendingPathComponent("base", isDirectory: true))
        }
        let rollback = Rollback(hadBase: hadBase, hadActive: hadActive, blockerCount: blockerCount)

        do {
            try fm.moveItem(at: staged, to: group.baseDirectory)
            for n in 1...blockerCount {
                try publish(blocker: n)
            }
        } catch {
            try? self.rollback(rollback)
            throw error
        }
        return rollback
    }

    /// Puts back what `commit` replaced.
    public func rollback(_ token: Rollback) throws {
        let fm = FileManager.default
        try? fm.removeItem(at: group.baseDirectory)
        if token.hadBase {
            try fm.moveItem(at: backupDirectory.appendingPathComponent("base", isDirectory: true), to: group.baseDirectory)
        }
        for n in 1...token.blockerCount {
            if token.hadActive.contains(n) {
                try replace(group.activeFile(n), withContentsOf: backupFile(n))
            } else {
                try? fm.removeItem(at: group.activeFile(n))
            }
        }
    }

    /// Drops the rollback copies once a commit is final.
    public func discardBackup() {
        try? FileManager.default.removeItem(at: backupDirectory)
    }

    private func publish(blocker n: Int) throws {
        try replace(group.activeFile(n), withContentsOf: group.baseFile(n))
    }

    private func backupFile(_ n: Int) -> URL {
        backupDirectory.appendingPathComponent("active-\(AppGroup.blockerFileName(n))")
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
