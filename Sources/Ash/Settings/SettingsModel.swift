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
    var welcome = false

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
