import AppKit
import SwiftUI

@main
struct VDLApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some Scene {
        Window("VDL", id: "main") {
            ContentView(model: .shared)
                .frame(minWidth: 680, minHeight: 520)
        }
        .defaultSize(width: 900, height: 760)
        .commands {
            CommandGroup(after: .appInfo) {
                CheckForUpdatesButton(updater: .shared)
            }
            CommandGroup(replacing: .newItem) {
                Button("Open Links File…") { AppModel.shared.showOpenPanel() }
                    .keyboardShortcut("o")
            }
            CommandMenu("Downloads") {
                // ⌘V outside a text field does the same; this one works anywhere.
                Button("Add Links from Clipboard") { AppModel.shared.pasteLinks() }
                    .keyboardShortcut("v", modifiers: [.command, .shift])
                Divider()
                Button("Retry Failed") { AppModel.shared.retryFailed() }
                Button("Cancel All") { AppModel.shared.queue.cancelAll() }
                Button("Clear Finished") { AppModel.shared.queue.clearFinished() }
                Divider()
                Button("Choose Download Folder…") { AppModel.shared.chooseOutputDirectory() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
            }
            CommandGroup(after: .help) {
                Button("Licences") { AppModel.shared.showLicenses() }
                    .disabled(AppModel.shared.licensesFolder == nil)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var keyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched as a bare executable (swift run) rather than from the .app.
        NSApp.setActivationPolicy(.regular)
        // Starts Sparkle's scheduled checks (VDL.app only).
        MainActor.assumeIsolated { _ = Updater.shared }
        NSApp.activate(ignoringOtherApps: true)
        // Start with nothing focused: AppKit would otherwise put the cursor in the
        // link field, and ⌘V would paste into it instead of adding the links.
        DispatchQueue.main.async { NSApp.windows.forEach { $0.makeFirstResponder(nil) } }
        // ⌘V anywhere but a text field adds the clipboard's links.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
                  event.charactersIgnoringModifiers == "v",
                  !(event.window?.firstResponder is NSTextView) else { return event }
            MainActor.assumeIsolated { AppModel.shared.pasteLinks() }
            return nil
        }
    }

    // Links files and .webloc files dropped on the Dock icon or opened from Finder.
    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated { AppModel.shared.add(urls) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            let queue = AppModel.shared.queue
            if queue.hasActiveItems {
                let alert = NSAlert()
                alert.messageText = "Downloads are still in progress."
                alert.informativeText = "They'll pick up where they left off the next time you open VDL."
                alert.addButton(withTitle: "Keep Downloading")
                alert.addButton(withTitle: "Quit")
                guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
            }
            queue.stopForQuit()
            return .terminateNow
        }
    }
}
