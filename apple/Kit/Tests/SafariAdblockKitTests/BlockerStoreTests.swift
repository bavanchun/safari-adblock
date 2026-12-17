import SafariAdblockShared
import XCTest
@testable import SafariAdblockKit

final class BlockerStoreTests: XCTestCase {
    private func stage(_ group: AppGroup, content: String) throws -> URL {
        let dir = group.workDirectory.appendingPathComponent("s-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(content.utf8).write(to: dir.appendingPathComponent("blocker-1.json"))
        return dir
    }

    private func read(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    func testCommitPublishesBaseToActive() throws {
        let group = try makeTemporaryGroup()
        let store = BlockerStore(group: group)
        _ = try store.commit(staged: try stage(group, content: "new"), blockerCount: 1)
        XCTAssertEqual(read(group.baseFile(1)), "new")
        XCTAssertEqual(read(group.activeFile(1)), "new")
    }

    func testRollbackRestoresPreviousRules() throws {
        let group = try makeTemporaryGroup()
        let store = BlockerStore(group: group)
        _ = try store.commit(staged: try stage(group, content: "old"), blockerCount: 1)
        let token = try store.commit(staged: try stage(group, content: "new"), blockerCount: 1)
        XCTAssertEqual(read(group.activeFile(1)), "new")

        try store.rollback(token)
        XCTAssertEqual(read(group.baseFile(1)), "old")
        XCTAssertEqual(read(group.activeFile(1)), "old")
    }

    func testRollbackOfFirstCommitRemovesRules() throws {
        let group = try makeTemporaryGroup()
        let store = BlockerStore(group: group)
        let token = try store.commit(staged: try stage(group, content: "new"), blockerCount: 1)
        try store.rollback(token)
        XCTAssertNil(read(group.activeFile(1)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: group.baseDirectory.path))
    }

    func testFailedCommitLeavesPreviousRules() throws {
        let group = try makeTemporaryGroup()
        let store = BlockerStore(group: group)
        _ = try store.commit(staged: try stage(group, content: "old"), blockerCount: 1)
        let missing = group.workDirectory.appendingPathComponent("does-not-exist")
        XCTAssertThrowsError(try store.commit(staged: missing, blockerCount: 1))
        XCTAssertEqual(read(group.baseFile(1)), "old")
        XCTAssertEqual(read(group.activeFile(1)), "old")
    }
}
