import Foundation
import SafariAdblockShared
import WebKit

public protocol RulesValidating: Sendable {
    /// `rules` is the rule count already known from conversion; it is only echoed back.
    /// Compiles the JSON with WebKit's content rule list compiler, the one Safari uses.
    func validate(json: String, blocker: Int, rules: Int) async -> UpdateStatus.Validation
}

public struct WebKitRulesValidator: RulesValidating {
    public init() {}

    public func validate(json: String, blocker: Int, rules: Int) async -> UpdateStatus.Validation {
        let start = Date()
        let error = await compile(json)
        return UpdateStatus.Validation(
            blocker: blocker, rules: rules, seconds: Date().timeIntervalSince(start), error: error)
    }

    @MainActor
    private func compile(_ json: String) async -> String? {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("rule-validation-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            return "cannot create validation store: \(error.localizedDescription)"
        }
        guard let store = WKContentRuleListStore(url: dir) else { return "cannot open rule list store" }
        return await withCheckedContinuation { continuation in
            store.compileContentRuleList(forIdentifier: "validate", encodedContentRuleList: json) { list, error in
                if let error {
                    let hint = (error as NSError).userInfo[NSHelpAnchorErrorKey] as? String
                    continuation.resume(returning: hint ?? error.localizedDescription)
                } else if list == nil {
                    continuation.resume(returning: "compiler returned no rule list")
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}
