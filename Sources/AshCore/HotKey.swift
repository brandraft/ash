import Foundation

/// The one shortcut that opens Ash, chosen from a few presets. A recorder
/// would need far more code and still could not capture ⌘Space while
/// Spotlight holds it, which is the combo people most want.
public struct HotKey: Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    /// Carbon virtual key code (`kVK_Space` is 49).
    public let keyCode: UInt32
    /// Carbon modifier flags, as `RegisterEventHotKey` takes them.
    public let carbonModifiers: UInt32

    // Carbon's cmdKey and optionKey.
    static let command: UInt32 = 1 << 8, option: UInt32 = 1 << 11

    public static let optionSpace = HotKey(id: "optionSpace", title: "⌥Space", keyCode: 49, carbonModifiers: option)
    public static let commandSpace = HotKey(id: "commandSpace", title: "⌘Space", keyCode: 49, carbonModifiers: command)

    public static let all = [optionSpace, commandSpace]
    public static let standard = optionSpace
    static let defaultsKey = "HotKey"

    /// The saved choice, or ⌥Space. Ash 0.1 listened on ⌥Space and ⌘Space
    /// at once and saved nothing, so upgraders start on ⌥Space too.
    public static func saved(in defaults: UserDefaults = .standard) -> HotKey {
        let id = defaults.string(forKey: defaultsKey)
        return all.first { $0.id == id } ?? standard
    }

    public func save(in defaults: UserDefaults = .standard) {
        defaults.set(id, forKey: Self.defaultsKey)
    }

    /// Cocoa modifier flags, which is how `com.apple.symbolichotkeys` stores them.
    public var cocoaModifiers: Int {
        (carbonModifiers & Self.command != 0 ? 1 << 20 : 0) | (carbonModifiers & Self.option != 0 ? 1 << 19 : 0)
    }

    /// Whether Spotlight's "Show Spotlight search" shortcut (symbolic hot key
    /// 64) is on and set to this combo, so it gets the key before Ash does.
    /// `prefs` is the `AppleSymbolicHotKeys` dictionary; a shortcut never
    /// changed is absent from it and is still ⌘Space, on.
    public func isTakenBySpotlight(prefs: [String: Any]?) -> Bool {
        guard let entry = prefs?["64"] as? [String: Any] else { return self == .commandSpace }
        let enabled = (entry["enabled"] as? NSNumber)?.boolValue ?? true
        // Parameters are (character, key code, modifiers); modifiers may carry device bits.
        guard enabled, let parameters = (entry["value"] as? [String: Any])?["parameters"] as? [Int], parameters.count == 3
        else { return false }
        let modifierBits = (1 << 17) | (1 << 18) | (1 << 19) | (1 << 20)
        return parameters[1] == Int(keyCode) && parameters[2] & modifierBits == cocoaModifiers
    }

    public static func systemPrefs() -> [String: Any]? {
        CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString) as? [String: Any]
    }
}

/// Keeps exactly one shortcut registered. Registration is passed in, so the
/// switching rules are tested without Carbon.
@MainActor
public final class HotKeySlot<Registration> {
    public private(set) var active: HotKey?
    private var registration: Registration?
    private let register: (HotKey) -> Registration?
    private let unregister: (Registration) -> Void

    public init(register: @escaping (HotKey) -> Registration?, unregister: @escaping (Registration) -> Void) {
        self.register = register
        self.unregister = unregister
    }

    /// Makes `key` the only active shortcut. If it cannot be registered, the
    /// previous one is put back and false is returned; `active` always tells
    /// the truth, and is nil only if even the previous one could not return.
    @discardableResult
    public func activate(_ key: HotKey) -> Bool {
        if key == active { return true }
        let previous = active
        if let registration { unregister(registration) }
        registration = nil
        active = nil
        if let made = register(key) {
            registration = made
            active = key
            return true
        }
        if let previous, let made = register(previous) {
            registration = made
            active = previous
        }
        return false
    }
}
