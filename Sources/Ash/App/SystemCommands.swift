import AshCore
import Foundation

/// Runs Ash's own commands. None of them needs a permission.
@MainActor
enum SystemCommands {
    nonisolated static var available: [SystemCommand] {
        SystemCommand.allCases.filter { command in
            switch command {
            case .lockScreen: lockScreenFunction != nil
            case .toggleDarkMode: darkModeFunctions != nil
            case .sleep: true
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
        case .toggleDarkMode:
            guard let (get, set) = darkModeFunctions else { return }
            set(!get())
        }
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
