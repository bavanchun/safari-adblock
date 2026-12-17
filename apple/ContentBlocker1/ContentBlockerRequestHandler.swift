import Foundation
import OSLog
import SafariAdblockShared

/// Serves `active/blocker-1.json` from the App Group, or the placeholder rule when the app has
/// not produced rules yet.
final class ContentBlockerRequestHandler: NSObject, NSExtensionRequestHandling {
    private static let blockerNumber = 1
    private static let log = Logger(subsystem: "io.github.bavanchun.safariadblock", category: "ContentBlocker1")

    func beginRequest(with context: NSExtensionContext) {
        let provider: NSItemProvider
        if let fromFile = Self.activeRulesProvider() {
            provider = fromFile
        } else {
            provider = NSItemProvider(item: Placeholder.data as NSData, typeIdentifier: "public.json")
        }
        let item = NSExtensionItem()
        item.attachments = [provider]
        context.completeRequest(returningItems: [item], completionHandler: nil)
    }

    /// nil means "serve the placeholder": no group container (logged, it means a signing or
    /// entitlement problem), or no rules written yet.
    private static func activeRulesProvider() -> NSItemProvider? {
        let group: AppGroup
        do {
            group = try AppGroup.fromBundle()
        } catch {
            log.error("App Group unavailable, serving placeholder rules: \(String(describing: error), privacy: .public)")
            return nil
        }
        let file = group.activeFile(blockerNumber)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return NSItemProvider(contentsOf: file)
    }
}
