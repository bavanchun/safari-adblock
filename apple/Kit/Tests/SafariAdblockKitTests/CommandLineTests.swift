import XCTest
@testable import SafariAdblockKit

final class CommandLineTests: XCTestCase {
    func testNoArgumentsIsNormalLaunch() throws {
        XCTAssertNil(try UpdateCommand.parse([]))
    }

    func testUpdateAndExit() throws {
        XCTAssertEqual(
            try UpdateCommand.parse(["--update-now", "--exit"]),
            UpdateCommand(maxRulesPerBlocker: nil, exitWhenDone: true))
    }

    func testMaxRules() throws {
        XCTAssertEqual(
            try UpdateCommand.parse(["--update-now", "--exit", "--max-rules", "5000"]),
            UpdateCommand(maxRulesPerBlocker: 5000, exitWhenDone: true))
    }

    func testIgnoresCocoaOverrides() throws {
        XCTAssertNil(try UpdateCommand.parse(["-NSDocumentRevisionsDebugMode", "YES"]))
    }

    func testRejectsBadUsage() {
        XCTAssertThrowsError(try UpdateCommand.parse(["--exit"]))
        XCTAssertThrowsError(try UpdateCommand.parse(["--update-now", "--max-rules"]))
        XCTAssertThrowsError(try UpdateCommand.parse(["--update-now", "--max-rules", "0"]))
        XCTAssertThrowsError(try UpdateCommand.parse(["--update-now", "--max-rules", "abc"]))
        XCTAssertThrowsError(try UpdateCommand.parse(["--bogus"]))
    }
}
