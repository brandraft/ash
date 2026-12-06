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

