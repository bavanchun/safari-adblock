import AppKit
import Foundation
import SafariAdblockKit
import SafariAdblockShared

/// `--update-now --exit`: runs one update without a window, prints the status as JSON on
/// stdout and exits with its exit code (0 ok, 1 failed, 2 bad usage, 3 extension not enabled).
///
/// WebKit, which validates the rules, aborts the process unless a real `NSApplication` run loop
/// is running, so this starts one with the `.prohibited` policy (no Dock icon, no window).
@MainActor
enum HeadlessUpdate {
    private static let delegate = Delegate()

    static func run(_ command: UpdateCommand) -> Never {
        delegate.command = command
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.delegate = delegate
        app.run()
        exit(1)  // run() only returns if the app is stopped without an exit code
    }

    private final class Delegate: NSObject, NSApplicationDelegate {
        var command: UpdateCommand?

        func applicationDidFinishLaunching(_ notification: Notification) {
            let command = self.command
            Task { @MainActor in
                let status: UpdateStatus
                do {
                    status = try await AppModel.makeService(command).run()
                } catch {
                    let now = Date()
                    status = UpdateStatus(
                        result: .failed, startedAt: now, finishedAt: now,
                        failure: .init(stage: "setup", message: "\(error)"))
                }
                if let data = try? UpdateStatus.encoder().encode(status) {
                    FileHandle.standardOutput.write(data + Data("\n".utf8))
                }
                exit(status.exitCode)
            }
        }
    }
}
