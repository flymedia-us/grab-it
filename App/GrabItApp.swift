import SwiftUI
import AppKit
import DownloaderCore

@main struct GrabItApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()

    var body: some Scene {
        Window(AppIdentity.name, id: "main") {
            MainWindow(model: model)
                .task {
                    delegate.model = model
                    await model.start()
                }
        }
        .defaultSize(width: 740, height: 680)
        .windowToolbarStyle(.unifiedCompact)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .pasteboard) {
                Button("Paste Link") { model.pasteFromClipboard() }
                    .keyboardShortcut("v", modifiers: [.command, .shift])
                Divider()
                Button(model.actionTitle) { model.grab() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!model.canSubmit)
                Button("Inspect Link") { model.inspect() }
                    .keyboardShortcut("i", modifiers: .command)
                    .disabled(!model.canInspect)
                Divider()
                Button("Clear Finished Queue") { Task { await model.queue.clearFinished() } }
                    .keyboardShortcut("k", modifiers: .command)
                    .disabled(!model.hasFinishedJobs)
            }
        }

        Settings {
            SettingsView(model: model)
        }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?
    private var quitting = false

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !quitting else { return .terminateNow }
        if model?.busy == true {
            let alert = NSAlert()
            alert.messageText = "Cancel active work and quit?"
            alert.informativeText = "Finished files remain saved. Unfinished jobs can be retried when you reopen the app."
            alert.addButton(withTitle: "Keep App Open")
            alert.addButton(withTitle: "Cancel and Quit")
            guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        }
        quitting = true
        Task {
            await model?.quit()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
