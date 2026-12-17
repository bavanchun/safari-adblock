import SafariAdblockShared
import SwiftUI

struct ContentView: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Safari Adblock").font(.title2).bold()
            statusText
            HStack {
                Button("Update now") { Task { await model.update() } }
                    .disabled(model.isUpdating)
                if model.isUpdating { ProgressView().controlSize(.small) }
            }
            Text("Enable the content blocker in Safari Settings > Extensions.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 420, alignment: .leading)
    }

    @ViewBuilder private var statusText: some View {
        if let error = model.setupError {
            Text("Setup error: \(error)").foregroundStyle(.red)
        } else if let status = model.status {
            VStack(alignment: .leading, spacing: 4) {
                Text(headline(status)).bold()
                if let rules = status.outputRules {
                    Text("\(rules) rules in \(status.rulesPerBlocker.count) blocker(s)")
                }
                if let failure = status.failure {
                    Text("\(failure.stage): \(failure.message)").foregroundStyle(.red).font(.footnote)
                }
                Text("Last run: \(status.finishedAt.formatted(date: .abbreviated, time: .standard))")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        } else {
            Text("No update has run yet.")
        }
    }

    private func headline(_ status: UpdateStatus) -> String {
        switch status.result {
        case .ok: return "Rules are up to date"
        case .extensionNotEnabled: return "Rules updated; enable the extension in Safari"
        case .failed: return "Update failed; previous rules kept"
        }
    }
}
