import SafariAdblockKit
import SafariAdblockShared
import XCTest

/// Runs inside the signed app, so these check the real entitlements and container, not a
/// stand-in directory.
final class SigningAndAppGroupTests: XCTestCase {
    func testAppResolvesItsGroupContainerAndCanWriteIt() throws {
        let group = try AppGroup.fromBundle(.main)
        let dir = group.root.appendingPathComponent("tests", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("round-trip-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }

        try Data("shared".utf8).write(to: file, options: .atomic)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "shared")
    }

    func testExtensionIsEmbeddedAndUsesTheSameGroup() throws {
        let appex = Bundle.main.bundleURL.appendingPathComponent("Contents/PlugIns/ContentBlocker1.appex")
        let extensionBundle = try XCTUnwrap(Bundle(url: appex), "ContentBlocker1.appex is not embedded in the app")
        let appGroup = try AppGroup.identifier(in: .main)
        XCTAssertEqual(try AppGroup.identifier(in: extensionBundle), appGroup)
        XCTAssertEqual(
            extensionBundle.bundleIdentifier,
            BlockerIdentity.extensionIdentifier(appBundleIdentifier: try XCTUnwrap(Bundle.main.bundleIdentifier), blocker: 1))
    }

    /// WebKit only initialises inside a running app, so the compiler check lives here.
    func testWebKitAcceptsPlaceholderAndRejectsMalformedRules() async throws {
        let validator = WebKitRulesValidator()
        let ok = await validator.validate(json: Placeholder.rules, blocker: 1, rules: 1)
        XCTAssertNil(ok.error, "WebKit rejected the placeholder rule")

        let malformed = try String(
            contentsOf: Self.repoRoot.appendingPathComponent("scripts/validator-fixtures/malformed.json"), encoding: .utf8)
        let bad = await validator.validate(json: malformed, blocker: 1, rules: 0)
        XCTAssertNotNil(bad.error, "WebKit accepted malformed rules")

        let empty = await validator.validate(json: "[]", blocker: 1, rules: 0)
        XCTAssertNotNil(empty.error, "an empty rule list must stay invalid, which is why the placeholder exists")
    }

    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // AppTests
        .deletingLastPathComponent()  // apple
        .deletingLastPathComponent()  // repo root
}
