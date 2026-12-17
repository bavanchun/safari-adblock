import Foundation
import SafariAdblockShared

/// Serves `active/blocker-1.json` from the App Group, or the placeholder rule when the app has
/// not produced rules yet.
final class ContentBlockerRequestHandler: NSObject, NSExtensionRequestHandling {
    private static let blockerNumber = 1

    func beginRequest(with context: NSExtensionContext) {
        let provider: NSItemProvider
        if let group = try? AppGroup.fromBundle(),
           FileManager.default.fileExists(atPath: group.activeFile(Self.blockerNumber).path),
           let fromFile = NSItemProvider(contentsOf: group.activeFile(Self.blockerNumber)) {
            provider = fromFile
        } else {
            provider = NSItemProvider(item: Placeholder.data as NSData, typeIdentifier: "public.json")
        }
        let item = NSExtensionItem()
        item.attachments = [provider]
        context.completeRequest(returningItems: [item], completionHandler: nil)
    }
}
