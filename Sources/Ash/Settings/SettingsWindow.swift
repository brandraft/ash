import AppKit
import AshCore
import SwiftUI

@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    let window = AshPanel(size: NSSize(width: 460, height: 200))
    private let model: SettingsModel

    init(model: SettingsModel) {
        self.model = model
        super.init()
        window.title = "Ash Settings"
        window.delegate = self
    }

    func select(_ key: HotKey) { model.select(key) }

    /// The views are made on show and dropped on close, so nothing in them,
    /// like the check on Spotlight's shortcut, runs while Settings is closed.
    func show() {
        model.refresh()
        if window.contentViewController == nil {
            let host = NSHostingController(rootView: SettingsView(model: model))
            host.sizingOptions = [.preferredContentSize]
            window.contentViewController = host
        }
        if let content = window.contentView {
            content.layoutSubtreeIfNeeded()
            window.setContentSize(content.fittingSize)
        }
        window.center()
        window.present()
    }

    func windowDidBecomeKey(_ notification: Notification) { model.refresh() }

    /// A turn later, as Esc closes the panel from inside the views. Kept if
    /// shown again meanwhile.
    func windowWillClose(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.window.isVisible else { return }
            self.window.contentViewController = nil
        }
    }
}

/// Settings and the first run. Ash is never the active app while its launcher
/// is up, and macOS may turn `activate()` down then, which leaves a plain
/// window behind the front app and without keys. A non-activating panel takes
/// keys without Ash being active, and is ordered in front explicitly.
final class AshPanel: NSPanel {
    /// Held while the launcher closes, so keys go back to the app in front
    /// rather than to an Ash panel left open behind it.
    static var keyHeld = false

    init(size: NSSize, style: NSWindow.StyleMask = []) {
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: style.union([.titled, .closable, .nonactivatingPanel]),
                   backing: .buffered, defer: true)
        hidesOnDeactivate = false
        // Opens where the person is: on this Space, or over a full-screen app.
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { !Self.keyHeld && super.canBecomeKey }

    /// Clicked while behind another app's window, macOS makes it key but
    /// leaves it there, as Ash is not active.
    override func becomeKey() {
        super.becomeKey()
        orderFrontRegardless()
    }

    func present() {
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        NSApp.activate()
        makeKeyAndOrderFront(nil)
        orderFrontRegardless()
    }
}
