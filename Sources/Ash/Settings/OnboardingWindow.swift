import AppKit
import SwiftUI

/// Built when first shown and rebuilt on every show, so it always starts on
/// the page asked for and costs nothing while closed.
@MainActor
final class OnboardingWindow: NSObject, NSWindowDelegate {
    let window = AshPanel(size: NSSize(width: 560, height: 470), style: .fullSizeContentView)
    /// From `show()` until "Open Ash" or closing, hidden or not.
    private(set) var isOpen = false
    private let settings: SettingsModel
    private let onOpen: () -> Void

    init(settings: SettingsModel, onOpen: @escaping () -> Void) {
        self.settings = settings
        self.onOpen = onOpen
        super.init()
        window.title = "Welcome to Ash"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.delegate = self
    }

    func show(page: OnboardingView.Page = .welcome) {
        isOpen = true
        settings.refresh()
        window.contentViewController = NSHostingController(rootView: OnboardingView(
            settings: settings, page: page) { [weak self] in self?.finish() })
        window.setContentSize(NSSize(width: 560, height: 470))
        window.center()
        window.present()
    }

    private func finish() {
        isOpen = false
        window.orderOut(nil)
        // Called from a SwiftUI button: let its action finish before the views
        // go, unless the window was shown again in between.
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isOpen else { return }
            self.window.contentViewController = nil
        }
        onOpen()
    }

    func windowDidBecomeKey(_ notification: Notification) { settings.refresh() }

    /// Closed for good after the first run: let the SwiftUI views go.
    func windowWillClose(_ notification: Notification) {
        isOpen = false
        window.contentViewController = nil
    }
}
