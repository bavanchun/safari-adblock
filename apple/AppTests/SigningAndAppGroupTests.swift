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
}
