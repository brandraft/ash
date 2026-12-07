import AppKit
import AshCore
import SwiftUI

@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let model: SettingsModel

    init(model: SettingsModel) {
        self.model = model
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 200), styleMask: [.titled, .closable, .nonactivatingPanel],
                         backing: .buffered, defer: true)
        window.hidesOnDeactivate = false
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
        window.present()
    }

    func windowDidBecomeKey(_ notification: Notification) { model.refresh() }
}

extension NSWindow {
    /// In front and taking keys, even when Ash is not the active app, as after
    /// ⌘, in the launcher, which never activates Ash. macOS may then turn
    /// `activate()` down, and `makeKeyAndOrderFront` alone leaves the window
    /// behind the front app's. Ash's windows are non-activating panels, so
    /// they become key without Ash being active.
    func present() {
        NSApp.activate()
        makeKeyAndOrderFront(nil)
        orderFrontRegardless()
    }
}
