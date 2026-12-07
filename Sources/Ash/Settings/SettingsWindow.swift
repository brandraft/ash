import AppKit
import AshCore
import SwiftUI

@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let model: SettingsModel

    init(model: SettingsModel) {
        self.model = model
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 200), styleMask: [.titled, .closable],
                          backing: .buffered, defer: true)
        super.init()
        let host = NSHostingController(rootView: SettingsView(model: model))
        host.sizingOptions = [.preferredContentSize]
        window.contentViewController = host
        window.isReleasedWhenClosed = false
        window.title = "Ash Settings"
        window.delegate = self
    }

    func select(_ key: HotKey) { model.select(key) }

    func show() {
        model.refresh()
        if let content = window.contentView {
            content.layoutSubtreeIfNeeded()
            window.setContentSize(content.fittingSize)
        }
        window.center()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) { model.refresh() }
}
