import AppKit
import AshCore
import CoreServices

/// Runs Ash's own commands. Lock, Sleep and Dark Mode need no permission.
/// The rest are Apple events to Finder or the login window, which macOS lets
/// through only after the person allows Ash under Automation, the first time.
@MainActor
enum SystemCommands {
    /// Apps that commands send Apple events to, in the order onboarding lists them.
    enum Target: String, CaseIterable, Identifiable, Sendable {
        case finder = "com.apple.finder"
        case loginWindow = "com.apple.loginwindow"

        var id: String { rawValue }
        var name: String { self == .finder ? "Finder" : "the login window" }
        var purpose: String { self == .finder ? "Empty Trash" : "Restart, Shut Down and Log Out" }
    }

    /// `asking` while macOS shows its prompt.
    enum Permission: Sendable { case allowed, denied, notAsked, unknown, asking }

    nonisolated static var available: [SystemCommand] {
        SystemCommand.allCases.filter { command in
            switch command {
            case .lockScreen: lockScreenFunction != nil
            case .toggleDarkMode: darkModeFunctions != nil
            default: true
            }
        }
    }

    static func run(_ command: SystemCommand) {
        switch command {
        case .lockScreen:
            _ = lockScreenFunction?()
        case .sleep:
            let pmset = Process()
            pmset.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
            pmset.arguments = ["sleepnow"]
            try? pmset.run()
        case .restart:
            send(AEEventClass(kCoreEventClass), AEEventID(kAEShowRestartDialog), to: .loginWindow)
        case .shutDown:
            send(AEEventClass(kCoreEventClass), AEEventID(kAEShowShutdownDialog), to: .loginWindow)
        case .logOut:
            send(AEEventClass(kCoreEventClass), AEEventID(kAELogOut), to: .loginWindow)
        case .emptyTrash:
            guard confirmEmptyTrash() else { return }
            send(code("fndr"), code("empt"), to: .finder)
        case .toggleDarkMode:
            guard let (get, set) = darkModeFunctions else { return }
            set(!get())
        }
    }

    /// Whether Ash may send Apple events to `target`. With `ask`, macOS shows
    /// its prompt if the person has not answered yet. Blocks, so call it off
    /// the main thread.
    nonisolated static func permission(_ target: Target, ask: Bool) -> Permission {
        // `aeDesc` points into the descriptor, which must outlive the call.
        let descriptor = NSAppleEventDescriptor(bundleIdentifier: target.rawValue)
        return withExtendedLifetime(descriptor) {
            guard let address = descriptor.aeDesc else { return .unknown }
            switch AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, ask) {
            case noErr: return .allowed
            case OSStatus(errAEEventNotPermitted): return .denied
            case OSStatus(errAEEventWouldRequireUserConsent): return .notAsked
            default: return .unknown
            }
        }
    }

    static func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Private

    private static func code(_ text: StaticString) -> FourCharCode {
        text.withUTF8Buffer { $0.reduce(0) { $0 << 8 | FourCharCode($1) } }
    }

    /// Sent off the main thread: the first send waits while macOS asks for permission.
    private static func send(_ eventClass: AEEventClass, _ eventID: AEEventID, to target: Target) {
        DispatchQueue.global(qos: .userInitiated).async {
            let event = NSAppleEventDescriptor(eventClass: eventClass, eventID: eventID,
                                               targetDescriptor: NSAppleEventDescriptor(bundleIdentifier: target.rawValue),
                                               returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
            do {
                _ = try event.sendEvent(options: [.noReply], timeout: 30)
            } catch let error as NSError where error.code == Int(errAEEventNotPermitted) {
                DispatchQueue.main.async { explainDenied(target) }
            } catch {}
        }
    }

    private static func explainDenied(_ target: Target) {
        let alert = NSAlert()
        alert.messageText = "Ash isn’t allowed to control \(target.name)"
        alert.informativeText = "To use \(target.purpose), allow Ash under Automation in Privacy & Security."
        alert.addButton(withTitle: "Open Privacy & Security")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        let open = alert.runModal() == .alertFirstButtonReturn
        // Ash has no window to return to; give focus back to the app before it.
        NSApp.hide(nil)
        if open { openAutomationSettings() }
    }

    /// macOS gives a destructive button no Return key, so a repeated Return
    /// cannot confirm; Escape cancels.
    private static func confirmEmptyTrash() -> Bool {
        let alert = NSAlert()
        alert.messageText = "Empty the Trash?"
        alert.informativeText = "This permanently erases the items in the Trash. You can’t undo it."
        let empty = alert.addButton(withTitle: "Empty Trash")
        empty.hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        let confirmed = alert.runModal() == .alertFirstButtonReturn
        NSApp.hide(nil)
        return confirmed
    }

    // Private functions, looked up at run time. If a macOS update removes
    // one, its command disappears instead of failing.
    private typealias LockScreen = @convention(c) () -> Int32
    private typealias GetDark = @convention(c) () -> Bool
    private typealias SetDark = @convention(c) (Bool) -> Void

    nonisolated private static let lockScreenFunction: LockScreen? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
              let symbol = dlsym(handle, "SACLockScreenImmediate") else { return nil }
        return unsafeBitCast(symbol, to: LockScreen.self)
    }()

    nonisolated private static let darkModeFunctions: (GetDark, SetDark)? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let get = dlsym(handle, "SLSGetAppearanceThemeLegacy"),
              let set = dlsym(handle, "SLSSetAppearanceThemeLegacy") else { return nil }
        return (unsafeBitCast(get, to: GetDark.self), unsafeBitCast(set, to: SetDark.self))
    }()
}
