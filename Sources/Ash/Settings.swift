import AppKit
import AshCore
import ServiceManagement

/// Open at Login, decided from what the system reports rather than from a
/// flag of our own. The only thing saved is the person's own choice, written
/// by the checkbox; until they make one, Ash opens at login.
@MainActor
enum LoginItem {
    static let choiceKey = "OpenAtLogin"
    /// Where Ash was when it registered. macOS keeps one login item per
    /// bundle ID with the path it was registered from, so an older copy
    /// (Ash 0.1 run from the disk image or Downloads) leaves one that still
    /// reports `.enabled` but opens that copy.
    static let pathKey = "LoginItemPath"

    static var isInstalled: Bool { Installation.isInApplications(Bundle.main.bundleURL) }
    static var wanted: Bool { UserDefaults.standard.object(forKey: choiceKey) as? Bool ?? true }
    static var status: SMAppService.Status { SMAppService.mainApp.status }

    /// At launch: register if wanted and not already on. Retries by itself
    /// after a failure, because nothing is remembered but the choice.
    static func reconcile() {
        guard isInstalled, wanted else { return }
        let ours = UserDefaults.standard.string(forKey: pathKey) == Bundle.main.bundleURL.path
        if ours, status == .enabled || status == .requiresApproval { return }
        if status == .enabled { try? SMAppService.mainApp.unregister() }
        register()
    }

    private static func register() {
        do {
            try SMAppService.mainApp.register()
            UserDefaults.standard.set(Bundle.main.bundleURL.path, forKey: pathKey)
        } catch {}
    }

    static func set(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: choiceKey)
        guard isInstalled else { return }
        if on {
            register()
            if status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } else {
            try? SMAppService.mainApp.unregister()
        }
    }
}

/// Settings, which is also the welcome on first launch. Built the first time
/// it is opened, so it costs nothing while Ash sits idle.
@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let hotKeys: HotKeys
    private let onTry: () -> Void
    /// The last choice macOS would not register, until one works.
    private var refused: HotKey?

    private let welcome = NSStackView()
    private let welcomeBody = SettingsWindow.label("", size: 13)
    private let popup = NSPopUpButton()
    private let hotKeyNote = SettingsWindow.label("", size: 11, secondary: true)
    private let keyboardShortcuts = NSButton(title: "Open Keyboard Shortcuts…", target: nil, action: nil)
    private let login = NSButton(checkboxWithTitle: "Open Ash at login", target: nil, action: nil)
    private let loginNote = SettingsWindow.label("", size: 11, secondary: true)
    private let loginItems = NSButton(title: "Open Login Items…", target: nil, action: nil)

    /// `onTry` runs after the welcome's Open Ash button closes the window.
    init(hotKeys: HotKeys, onTry: @escaping () -> Void) {
        self.hotKeys = hotKeys
        self.onTry = onTry
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 10), styleMask: [.titled, .closable],
                          backing: .buffered, defer: false)
        super.init()
        window.title = "Ash Settings"
        window.isReleasedWhenClosed = false
        window.delegate = self
        build()
    }

    private static func label(_ text: String, size: CGFloat, secondary: Bool = false, bold: Bool = false) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size)
        if secondary { field.textColor = .secondaryLabelColor }
        field.preferredMaxLayoutWidth = 392
        return field
    }

    private func build() {
        let icon = NSImageView(image: NSApp.applicationIconImage ?? NSImage())
        icon.setFrameSize(NSSize(width: 64, height: 64))
        icon.widthAnchor.constraint(equalToConstant: 64).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 64).isActive = true
        // The window's 392 points of text width, less the icon and its gap.
        welcomeBody.preferredMaxLayoutWidth = 392 - 64 - 14
        let text = NSStackView(views: [Self.label("Ash is ready", size: 17, bold: true), welcomeBody])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 4
        let tryIt = NSButton(title: "Open Ash", target: self, action: #selector(tryAsh))
        tryIt.keyEquivalent = "\r"
        let intro = NSStackView(views: [icon, text])
        intro.alignment = .centerY
        intro.spacing = 14
        welcome.setViews([intro, tryIt], in: .leading)
        welcome.orientation = .vertical
        welcome.alignment = .leading
        welcome.spacing = 12

        for key in HotKey.all {
            popup.addItem(withTitle: key.title)
            popup.lastItem?.representedObject = key.id
        }
        popup.target = self
        popup.action = #selector(choose)
        popup.setAccessibilityLabel("Open Ash with")
        let hotKeyRow = NSStackView(views: [Self.label("Open Ash with", size: 13), popup])
        hotKeyRow.spacing = 8
        keyboardShortcuts.target = self
        keyboardShortcuts.action = #selector(openKeyboardShortcuts)
        keyboardShortcuts.controlSize = .small

        login.target = self
        login.action = #selector(toggleLogin)
        loginItems.target = self
        loginItems.action = #selector(openLoginItems)
        loginItems.controlSize = .small

        let stack = NSStackView(views: [welcome, hotKeyRow, hotKeyNote, keyboardShortcuts, login, loginNote, loginItems])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.setCustomSpacing(20, after: welcome)
        stack.setCustomSpacing(16, after: keyboardShortcuts)
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 22, right: 24)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            content.widthAnchor.constraint(equalToConstant: 440),
        ])
        window.contentView = content
    }

    func show(welcome isWelcome: Bool) {
        welcome.isHidden = !isWelcome
        window.title = isWelcome ? "Welcome to Ash" : "Ash Settings"
        refresh()
        window.center()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// Spotlight's shortcut and the login item can change in System Settings
    /// while this is open, so everything is read again whenever it comes back.
    func windowDidBecomeKey(_ notification: Notification) { refresh() }

    func refresh() {
        let active = hotKeys.slot.active
        popup.selectItem(at: HotKey.all.firstIndex(of: active ?? refused ?? HotKey.saved()) ?? 0)
        welcomeBody.stringValue = active.map { "Press \($0.title) anywhere to open Ash. Type to find an app or a setting, calculate, convert, or open a website." }
            ?? "Choose a shortcut below to open Ash."

        let spotlight = active.map { $0.isTakenBySpotlight(prefs: HotKey.systemPrefs()) } ?? false
        if let refused, active == nil {
            hotKeyNote.stringValue = "No shortcut is active: macOS refused \(refused.title). Choose it again or pick another."
        } else if active == nil {
            hotKeyNote.stringValue = "No shortcut is active. Choose one to open Ash."
        } else if let refused, let active {
            hotKeyNote.stringValue = "macOS refused \(refused.title), so Ash still opens with \(active.title)."
        } else if spotlight, let active {
            hotKeyNote.stringValue = "Spotlight is using \(active.title). Turn off “Show Spotlight search” in Keyboard Shortcuts → Spotlight, and Ash gets it right away."
        } else {
            hotKeyNote.stringValue = ""
        }
        hotKeyNote.isHidden = hotKeyNote.stringValue.isEmpty
        keyboardShortcuts.isHidden = !spotlight

        let installed = LoginItem.isInstalled
        let status = LoginItem.status
        login.isEnabled = installed
        login.state = installed && (status == .enabled || status == .requiresApproval) ? .on : .off
        if !installed {
            loginNote.stringValue = "Move Ash to your Applications folder to open it at login."
        } else if status == .requiresApproval {
            loginNote.stringValue = "macOS needs your OK: allow Ash in System Settings → General → Login Items."
        } else {
            loginNote.stringValue = ""
        }
        loginNote.isHidden = loginNote.stringValue.isEmpty
        loginItems.isHidden = !(installed && status == .requiresApproval)
        // Hidden rows leave the stack, so the window shrinks to what is shown.
        if let content = window.contentView {
            content.layoutSubtreeIfNeeded()
            let size = content.fittingSize
            var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
            frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
            window.setFrame(frame, display: true)
        }
    }

    @objc private func choose() {
        guard let id = popup.selectedItem?.representedObject as? String, let key = HotKey.all.first(where: { $0.id == id }) else { return }
        select(key)
    }

    /// Saved only when it took, so a refused combo never comes back at launch.
    func select(_ key: HotKey) {
        if hotKeys.slot.activate(key) {
            key.save()
            refused = nil
        } else {
            refused = key
        }
        refresh()
    }

    @objc private func toggleLogin() {
        LoginItem.set(login.state == .on)
        refresh()
    }

    @objc private func openKeyboardShortcuts() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Shortcuts") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openLoginItems() { SMAppService.openSystemSettingsLoginItems() }

    @objc private func tryAsh() {
        window.orderOut(nil)
        onTry()
    }
}
