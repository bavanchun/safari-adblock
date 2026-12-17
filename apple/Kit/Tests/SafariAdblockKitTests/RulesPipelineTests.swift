import SafariAdblockShared
import XCTest
@testable import SafariAdblockKit

final class RulesPipelineTests: XCTestCase {
    private func fixtureList() throws -> FetchedList {
        let text = try goldenFixtureText()
        return FetchedList(name: "golden", text: text, lines: 18, bytes: text.utf8.count)
    }

    func testConvertsRealFixtureIntoValidRuleJSON() async throws {
        let output = try await RulesPipeline.convert(
            lists: [try fixtureList()], maxRulesPerBlocker: RulesPipeline.defaultMaxRulesPerBlocker, blockerCount: 1)
        XCTAssertEqual(output.blockers.count, 1)
        XCTAssertEqual(output.stats.outputRules, 10)
        let rules = try JSONSerialization.jsonObject(with: Data(output.blockers[0].utf8)) as? [[String: Any]]
        XCTAssertEqual(rules?.count, 10)
    }

    func testPadsUnusedBlockersWithPlaceholder() async throws {
        let output = try await RulesPipeline.convert(
            lists: [try fixtureList()], maxRulesPerBlocker: RulesPipeline.defaultMaxRulesPerBlocker, blockerCount: 3)
        XCTAssertEqual(output.blockers.count, 3)
        XCTAssertEqual(output.blockers[1], Placeholder.rules)
        XCTAssertEqual(output.blockers[2], Placeholder.rules)
    }

    func testMoreBlockersThanInstalledIsAnError() async throws {
        do {
            _ = try await RulesPipeline.convert(lists: [try fixtureList()], maxRulesPerBlocker: 8, blockerCount: 1)
            XCTFail("expected tooManyBlockers")
        } catch RulesPipelineError.tooManyBlockers(let produced, let available) {
            XCTAssertEqual(produced, 2)
            XCTAssertEqual(available, 1)
        }
    }

    func testPlaceholderIsValidJSONWithOneRule() throws {
        let rules = try JSONSerialization.jsonObject(with: Placeholder.data) as? [[String: Any]]
        XCTAssertEqual(rules?.count, 1)
    }

    func testStageWritesBlockersSkippedAndReport() async throws {
        let group = try makeTemporaryGroup()
        let output = try await RulesPipeline.convert(
            lists: [try fixtureList()], maxRulesPerBlocker: RulesPipeline.defaultMaxRulesPerBlocker, blockerCount: 1)
        let staged = try RulesPipeline.stage(output, in: group)
        let names = try FileManager.default.contentsOfDirectory(atPath: staged.path).sorted()
        XCTAssertEqual(names, ["blocker-1.json", "report.json", "skipped.json"])
        let skipped = try JSONSerialization.jsonObject(with: Data(contentsOf: staged.appendingPathComponent("skipped.json")))
        XCTAssertEqual((skipped as? [Any])?.count, 6)
    }
}
