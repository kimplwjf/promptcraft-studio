import AppKit
import PromptCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = MainWindowController()
        window = controller.window
        showWindow()
        configureMenuBar()
    }

    private func configureMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "text.bubble", accessibilityDescription: "PromptCraft Studio")
        statusItem.button?.setAccessibilityLabel("PromptCraft Studio 菜单")
        let menu = NSMenu()
        let openItem = NSMenuItem(title: "打开 PromptCraft Studio", action: #selector(showWindow), keyEquivalent: "0")
        openItem.target = self
        menu.addItem(openItem)
        let clipboardItem = NSMenuItem(title: "从剪贴板改写", action: #selector(rewriteClipboard), keyEquivalent: "v")
        clipboardItem.target = self
        clipboardItem.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(clipboardItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "退出", action: #selector(terminate), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        statusItem.menu = menu
    }

    @objc private func showWindow() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        (window.contentView as? MainView)?.windowController?.focusInput()
    }

    @objc private func rewriteClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showWindow()
            return
        }
        showWindow()
        (window.contentView as? MainView)?.setInputText(text, rewriteImmediately: true)
    }

    @objc private func terminate() { NSApp.terminate(nil) }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showWindow() }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

NSApplication.shared.setActivationPolicy(.regular)
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
