import Foundation
import Observation
import SafariAdblockKit
import SafariAdblockShared

@MainActor
@Observable
final class AppModel {
    private(set) var status: UpdateStatus?
    private(set) var isUpdating = false
    private(set) var setupError: String?

    private let startupCommand: UpdateCommand?

    init(startupCommand: UpdateCommand?) {
        self.startupCommand = startupCommand
        if let group = try? AppGroup.fromBundle() {
            status = try? UpdateStatus.read(from: group.statusFile)
        }
    }

    /// Builds the update service for the signed app: group id from Info.plist, own bundle id.
    nonisolated static func makeService(_ command: UpdateCommand?) throws -> UpdateService {
        let group = try AppGroup.fromBundle()
        guard let bundleID = Bundle.main.bundleIdentifier else { throw AppGroupError.identifierMissing }
        var configuration = UpdateConfiguration(appBundleIdentifier: bundleID)
        if let max = command?.maxRulesPerBlocker { configuration.maxRulesPerBlocker = max }
        return UpdateService(group: group, configuration: configuration)
    }

    func start() async {
        if startupCommand != nil { await update() }
    }

    func update() async {
        guard !isUpdating else { return }
        isUpdating = true
        defer { isUpdating = false }
        do {
            status = try await Self.makeService(startupCommand).run()
            setupError = nil
        } catch {
            setupError = "\(error)"
        }
    }
}
