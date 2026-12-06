import AppKit
import AshCore
import SwiftUI

@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let model: SettingsModel

    init(hotKeys: HotKeys, onTry: @escaping () -> Void) {
        model = SettingsModel(hotKeys: hotKeys)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 200), styleMask: [.titled, .closable],
                          backing: .buffered, defer: true)
        super.init()
        let host = NSHostingController(rootView: SettingsView(model: model) { [weak window] in
            window?.orderOut(nil)
            onTry()
        })
        host.sizingOptions = [.preferredContentSize]
        window.contentViewController = host
        window.isReleasedWhenClosed = false
        window.delegate = self
    }

    func select(_ key: HotKey) { model.select(key) }
    func refresh() { model.refresh() }

    func show(welcome: Bool) {
        model.welcome = welcome
        model.refresh()
        window.title = welcome ? "Welcome to Ash" : "Ash Settings"
        if let content = window.contentView {
            content.layoutSubtreeIfNeeded()
            window.setContentSize(content.fittingSize)
        }
        window.center()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) { refresh() }
}
