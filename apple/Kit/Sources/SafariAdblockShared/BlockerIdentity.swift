import Foundation

public enum BlockerIdentity {
    /// Number of content blocker extension targets compiled into the app.
    public static let blockerCount = 1

    public static func extensionIdentifier(appBundleIdentifier: String, blocker number: Int) -> String {
        "\(appBundleIdentifier).ContentBlocker\(number)"
    }
}
