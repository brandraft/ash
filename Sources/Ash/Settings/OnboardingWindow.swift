import AppKit
import SwiftUI

/// Built when first shown and rebuilt on every show, so it always starts on
/// the page asked for and costs nothing while closed.
@MainActor
final class OnboardingWindow: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let settings: SettingsModel
    private let onOpen: () -> Void

    init(settings: SettingsModel, onOpen: @escaping () -> Void) {
        self.settings = settings
        self.onOpen = onOpen
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 470),
                          styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: true)
        window.title = "Welcome to Ash"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        super.init()
        window.delegate = self
    }

    func show(page: OnboardingView.Page = .welcome) {
        settings.refresh()
        window.contentViewController = NSHostingController(rootView: OnboardingView(
            settings: settings, page: page) { [weak self] in self?.finish() })
        window.setContentSize(NSSize(width: 560, height: 470))
        window.center()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func finish() {
        window.orderOut(nil)
        // Called from a SwiftUI button: let its action finish before the views go.
        DispatchQueue.main.async { [weak self] in self?.window.contentViewController = nil }
        onOpen()
    }

    func windowDidBecomeKey(_ notification: Notification) { settings.refresh() }

    /// Closed for good after the first run: let the SwiftUI views go.
    func windowWillClose(_ notification: Notification) { window.contentViewController = nil }
}
