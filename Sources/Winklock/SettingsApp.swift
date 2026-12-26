import AppKit
import SwiftUI
import WinklockArt

/// The `--settings` role: one window in its own process, which quits when the window closes.
final class SettingsApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!

    static func run() -> Never {
        let app = NSApplication.shared, delegate = SettingsApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
        exit(0)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Vault.neverPrompt()
        buildMenu()
        let model = SettingsModel()
        guard model.isSetUp else { return show(model) }
        Owner.confirm("open Winklock settings") { ok in
            ok ? self.show(model) : NSApp.terminate(nil)
        }
    }

    private func show(_ model: SettingsModel) {
        window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Winklock"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: SettingsView(model: model))
        window.delegate = self
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) { NSApp.terminate(nil) }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Copy, paste and close need a menu to work from the keyboard.
    private func buildMenu() {
        let main = NSMenu(), app = NSMenu(), edit = NSMenu(title: "Edit")
        app.addItem(withTitle: "Close Settings", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        app.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        for menu in [app, edit] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        NSApp.mainMenu = main
    }
}

struct MascotView: NSViewRepresentable {
    var mood: Mascot.Mood
    var size: CGFloat

    final class Holder: NSView {
        let mascot: Mascot
        var mood: Mascot.Mood?
        init(size: CGFloat) {
            mascot = Mascot(size: size)
            super.init(frame: CGRect(x: 0, y: 0, width: size, height: size))
            wantsLayer = true
            layer?.addSublayer(mascot)
            mascot.position = CGPoint(x: size / 2, y: size / 2)
            setAccessibilityHidden(true)
        }
        required init?(coder: NSCoder) { fatalError("not used") }
        override var intrinsicContentSize: NSSize { mascot.bounds.size }
    }

    func makeNSView(context: Context) -> Holder { Holder(size: size) }
    func updateNSView(_ view: Holder, context: Context) {
        guard view.mood != mood else { return }
        view.mood = mood
        view.mascot.set(mood, animated: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
}
