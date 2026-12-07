import AppKit
import AshCore
import Observation
import ServiceManagement

@Observable @MainActor
final class SettingsModel {
    private let hotKeys: HotKeys
    private var refused: HotKey?
    private(set) var active: HotKey?
    private(set) var shortcutNote = ""
    private(set) var spotlight = false
    private(set) var secureInput = false
    private(set) var installed = false
    private(set) var loginEnabled = false
    private(set) var needsApproval = false
    private(set) var permissions = Permissions()

    /// What macOS says about the Apple events commands send. Two apps, so
    /// two fields: a dictionary costs more code than it saves.
    struct Permissions: Equatable {
        var finder = SystemCommands.Permission.unknown
        var loginWindow = SystemCommands.Permission.unknown
        subscript(target: SystemCommands.Target) -> SystemCommands.Permission {
            get { target == .finder ? finder : loginWindow }
            set { if target == .finder { finder = newValue } else { loginWindow = newValue } }
        }
    }

    init(hotKeys: HotKeys) { self.hotKeys = hotKeys }

    func refresh() {
        active = hotKeys.slot.active
        spotlight = active?.isTakenBySpotlight(prefs: HotKey.systemPrefs()) ?? false
        secureInput = HotKeys.isSecureInputActive
        if let refused, let active {
            shortcutNote = "macOS refused \(refused.title), so Ash still opens with \(active.title)."
        } else if let refused {
            shortcutNote = "macOS refused \(refused.title). Choose it again or pick another shortcut."
        } else if let active, spotlight {
            shortcutNote = "Spotlight is using \(active.title). Turn off “Show Spotlight search” in Keyboard Shortcuts → Spotlight."
        } else {
            shortcutNote = active == nil ? "No shortcut is active. Choose one to open Ash." : ""
        }
        installed = LoginItem.isInstalled
        let status = LoginItem.status
        needsApproval = installed && status == .requiresApproval
        loginEnabled = installed && (status == .enabled || needsApproval)
        for target in SystemCommands.Target.allCases { checkPermission(target, ask: false) }
    }

    /// Asks macOS, or opens Privacy & Security once the person has said no.
    func allow(_ target: SystemCommands.Target) {
        if permissions[target] == .denied { return SystemCommands.openAutomationSettings() }
        checkPermission(target, ask: true)
    }

    /// Off the main thread: asking waits for the person to answer. One queue,
    /// so answers arrive in order, and while macOS asks only its answer counts.
    private static let permissionQueue = DispatchQueue(label: "ash.permissions", qos: .userInitiated)

    private func checkPermission(_ target: SystemCommands.Target, ask: Bool) {
        guard permissions[target] != .asking else { return }
        if ask { permissions[target] = .asking }
        Self.permissionQueue.async {
            let result = SystemCommands.permission(target, ask: ask)
            DispatchQueue.main.async {
                if ask || self.permissions[target] != .asking { self.permissions[target] = result }
            }
        }
    }

    func select(_ key: HotKey) {
        if hotKeys.slot.activate(key) {
            key.save()
            refused = nil
        } else {
            refused = key
        }
        refresh()
    }

    func setLogin(_ on: Bool) {
        LoginItem.set(on)
        refresh()
    }

    func openKeyboardShortcuts() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Shortcuts") {
            NSWorkspace.shared.open(url)
        }
    }

    func openLoginItems() { SMAppService.openSystemSettingsLoginItems() }
}
