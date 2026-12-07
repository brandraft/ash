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
    private(set) var look = LauncherLook.saved()
    @ObservationIgnored private let applyLook: (LauncherLook) -> Void
    /// Where Spotlight's shortcut is read from; the self-test swaps it.
    @ObservationIgnored var systemPrefs: () -> [String: Any]? = HotKey.systemPrefs

    init(hotKeys: HotKeys, applyLook: @escaping (LauncherLook) -> Void) {
        self.hotKeys = hotKeys
        self.applyLook = applyLook
    }

    func refresh() {
        active = hotKeys.slot.active
        spotlight = active?.isTakenBySpotlight(prefs: systemPrefs()) ?? false
        secureInput = HotKeys.isSecureInputActive
        if let refused, let active {
            shortcutNote = "macOS refused \(refused.title), so Ash still opens with \(active.title)."
        } else if let refused {
            shortcutNote = "macOS refused \(refused.title). Choose it again or pick another shortcut."
        } else {
            shortcutNote = active == nil ? "No shortcut is active. Choose one to open Ash." : ""
        }
        installed = LoginItem.isInstalled
        let status = LoginItem.status
        needsApproval = installed && status == .requiresApproval
        loginEnabled = installed && (status == .enabled || needsApproval)
    }

    /// Spotlight's claim alone, cheap enough to check every second while the
    /// steps to turn it off are on screen.
    func refreshSpotlight() {
        let taken = active?.isTakenBySpotlight(prefs: systemPrefs()) ?? false
        if taken != spotlight { spotlight = taken }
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

    func setLook(_ look: LauncherLook) {
        guard look != self.look else { return }
        self.look = look
        look.save()
        applyLook(look)
    }

    func setLogin(_ on: Bool) {
        LoginItem.set(on)
        refresh()
    }

    /// No link reaches the Keyboard Shortcuts sheet, so the steps say the rest.
    func openKeyboardSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func openLoginItems() { SMAppService.openSystemSettingsLoginItems() }
}
