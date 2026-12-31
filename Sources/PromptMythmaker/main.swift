import AppKit
import PromptCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = MainWindowController()
        window = controller.window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

NSApplication.shared.setActivationPolicy(.regular)
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
