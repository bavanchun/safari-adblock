import XCTest
@testable import SafariAdblockCore

private let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()  // CoreSmokeTests
    .deletingLastPathComponent()  // Tests
    .deletingLastPathComponent()  // CoreSmoke
    .deletingLastPathComponent()  // apple
    .deletingLastPathComponent()  // repo root

private let coreTests = repoRoot.appendingPathComponent("crates/core/tests")

private func read(_ url: URL) throws -> String {
    try String(contentsOf: url, encoding: .utf8)
}

private struct ExpectedStats: Decodable {
    let inputLines: UInt32
    let filters: UInt32
    let convertedFilters: UInt32
    let skipped: UInt32
    let outputRules: UInt32
    let duplicatesRemoved: UInt32
    let blockers: UInt32
    let rulesPerBlocker: [UInt32]
    let exceptionRules: UInt32
    let importantRules: UInt32

    enum CodingKeys: String, CodingKey {
        case inputLines = "input_lines"
        case filters
        case convertedFilters = "converted_filters"
        case skipped
        case outputRules = "output_rules"
        case duplicatesRemoved = "duplicates_removed"
        case blockers
        case rulesPerBlocker = "rules_per_blocker"
        case exceptionRules = "exception_rules"
        case importantRules = "important_rules"
    }
}

final class CoreSmokeTests: XCTestCase {
    private func convertGolden() throws -> ConversionResult {
        let text = try read(coreTests.appendingPathComponent("fixtures/golden.txt"))
        return try convert(
            sources: [ListSource(name: "golden", text: text)],
            options: ConvertOptions(maxRulesPerBlocker: 8)
        )
    }

    func testBlockersMatchGoldenBytes() throws {
        let result = try convertGolden()
        XCTAssertEqual(result.blockers.count, 2)
        for (index, blocker) in result.blockers.enumerated() {
            let name = String(format: "blocker-%02d.json", index)
            let expected = try read(coreTests.appendingPathComponent("golden/\(name)"))
            XCTAssertEqual(Array(blocker.utf8), Array(expected.utf8), "\(name) differs from the golden file")
        }
    }

    func testStatsMatchGoldenStats() throws {
        let stats = try convertGolden().stats
        let data = try Data(contentsOf: coreTests.appendingPathComponent("golden/stats.json"))
        let expected = try JSONDecoder().decode(ExpectedStats.self, from: data)
        XCTAssertEqual(stats.inputLines, expected.inputLines)
        XCTAssertEqual(stats.filters, expected.filters)
        XCTAssertEqual(stats.convertedFilters, expected.convertedFilters)
        XCTAssertEqual(stats.skipped, expected.skipped)
        XCTAssertEqual(stats.outputRules, expected.outputRules)
        XCTAssertEqual(stats.duplicatesRemoved, expected.duplicatesRemoved)
        XCTAssertEqual(stats.blockers, expected.blockers)
        XCTAssertEqual(stats.rulesPerBlocker, expected.rulesPerBlocker)
        XCTAssertEqual(stats.exceptionRules, expected.exceptionRules)
        XCTAssertEqual(stats.importantRules, expected.importantRules)
    }

    func testDefaultOptionsUseSafariLimit() {
        XCTAssertEqual(defaultConvertOptions().maxRulesPerBlocker, 150_000)
    }

    func testZeroMaxRulesThrowsInvalidMaxRules() {
        XCTAssertThrowsError(
            try convert(
                sources: [ListSource(name: "x", text: "||example.com^")],
                options: ConvertOptions(maxRulesPerBlocker: 0)
            )
        ) { error in
            guard case CoreError.InvalidMaxRules(let value, let max) = error else {
                return XCTFail("expected CoreError.InvalidMaxRules, got \(error)")
            }
            XCTAssertEqual(value, 0)
            XCTAssertEqual(max, 150_000)
        }
    }

    func testCoreVersionMatchesWorkspaceVersion() throws {
        let manifest = try read(repoRoot.appendingPathComponent("Cargo.toml"))
        let match = manifest.range(of: #"(?m)^version = "([^"]+)""#, options: .regularExpression)
        let line = try XCTUnwrap(match.map { String(manifest[$0]) }, "no workspace version in Cargo.toml")
        let version = line.split(separator: "\"")[1]
        XCTAssertEqual(coreVersion(), String(version))
    }

    func testPinnedRealListsConvertToOneBlocker() throws {
        let lists = repoRoot.appendingPathComponent("lists")
        let sums = lists.appendingPathComponent("SHA256SUMS")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: sums.path), "lists/ is missing; run scripts/fetch-lists.sh")

        let check = Process()
        check.executableURL = URL(fileURLWithPath: "/usr/bin/shasum")
        check.arguments = ["-a", "256", "-c", "SHA256SUMS", "--quiet"]
        check.currentDirectoryURL = lists
        check.standardOutput = FileHandle.nullDevice
        check.standardError = FileHandle.nullDevice
        try check.run()
        check.waitUntilExit()
        try XCTSkipUnless(check.terminationStatus == 0, "lists/ does not match lists/SHA256SUMS")

        let sources = try ["easylist", "easyprivacy"].map {
            ListSource(name: $0, text: try read(lists.appendingPathComponent("\($0).txt")))
        }
        let result = try convert(sources: sources, options: defaultConvertOptions())
        XCTAssertEqual(result.blockers.count, 1)
        XCTAssertEqual(result.stats.rulesPerBlocker, [135_572])
    }
}
