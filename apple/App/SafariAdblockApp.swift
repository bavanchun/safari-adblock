import SafariAdblockKit
import SafariAdblockShared
import SwiftUI

@main
struct SafariAdblockApp: App {
    @State private var model: AppModel

    init() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        let command: UpdateCommand?
        do {
            command = try UpdateCommand.parse(arguments)
        } catch {
            FileHandle.standardError.write(Data("\(error)\n\(UpdateCommand.usage)\n".utf8))
            exit(2)
        }
        if let command, command.exitWhenDone {
            MainActor.assumeIsolated { HeadlessUpdate.run(command) }  // never returns
        }
        _model = State(initialValue: AppModel(startupCommand: command))
    }

    var body: some Scene {
        WindowGroup {
            ContentView(model: model)
                .task { await model.start() }
        }
        .windowResizability(.contentSize)
    }
}
