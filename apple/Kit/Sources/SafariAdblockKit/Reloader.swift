import Foundation
import SafariAdblockShared
import SafariServices

public protocol ContentBlockerReloading: Sendable {
    func reload(identifier: String) async -> UpdateStatus.Reload
}

/// Asks Safari to reload one content blocker extension, after checking that Safari knows it
/// and that the user enabled it: a disabled or unknown extension is reported as such rather
/// than as a failed reload, so it is not mistaken for a broken rule file.
public struct SafariContentBlockerReloader: ContentBlockerReloading {
    public init() {}

    public func reload(identifier: String) async -> UpdateStatus.Reload {
        let state: Result<Bool, Error> = await withCheckedContinuation { continuation in
            SFContentBlockerManager.getStateOfContentBlocker(withIdentifier: identifier) { state, error in
                if let state {
                    continuation.resume(returning: .success(state.isEnabled))
                } else {
                    continuation.resume(returning: .failure(error ?? CocoaError(.fileReadUnknown)))
                }
            }
        }
        switch state {
        case .failure(let error):
            return Self.outcome(identifier: identifier, error: error)
        case .success(false):
            return UpdateStatus.Reload(
                identifier: identifier, outcome: .notEnabled,
                message: "extension is installed but not enabled in Safari")
        case .success(true):
            break
        }
        let error: Error? = await withCheckedContinuation { continuation in
            SFContentBlockerManager.reloadContentBlocker(withIdentifier: identifier) { error in
                continuation.resume(returning: error)
            }
        }
        return Self.outcome(identifier: identifier, error: error)
    }

    static func outcome(identifier: String, error: Error?) -> UpdateStatus.Reload {
        guard let error else { return UpdateStatus.Reload(identifier: identifier, outcome: .ok) }
        let ns = error as NSError
        let notFound = ns.domain == SFErrorDomain && ns.code == SFErrorCode.noExtensionFound.rawValue
        return UpdateStatus.Reload(
            identifier: identifier,
            outcome: notFound ? .extensionNotFound : .failed,
            message: "\(ns.domain) \(ns.code): \(ns.localizedDescription)")
    }
}
