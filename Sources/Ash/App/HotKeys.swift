import AppKit
import AshCore
import Carbon.HIToolbox

/// The global shortcut, through Carbon's `RegisterEventHotKey`, which needs
/// no Accessibility or Input Monitoring permission, unlike an event tap.
/// Exactly one combo is registered at a time.
@MainActor
final class HotKeys {
    static var isSecureInputActive: Bool { IsSecureEventInputEnabled() }

    private let onPress: () -> Void
    private static var current: HotKeys?
    let slot = HotKeySlot<EventHotKeyRef>(register: HotKeys.register, unregister: { UnregisterEventHotKey($0) })

    init(onPress: @escaping () -> Void) {
        self.onPress = onPress
        HotKeys.current = self
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { HotKeys.current?.onPress() }
            return noErr
        }, 1, &spec, nil, nil)
    }

    /// Succeeds even when Spotlight or another app uses the same combo:
    /// whoever the system picks gets it, which is why Settings says when
    /// Spotlight holds ⌘Space. It fails only for a combo this process can't have.
    private nonisolated static func register(_ key: HotKey) -> EventHotKeyRef? {
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x4153_4821), id: 1) // "ASH!"
        let status = RegisterEventHotKey(key.keyCode, key.carbonModifiers, id, GetApplicationEventTarget(), 0, &ref)
        return status == noErr ? ref : nil
    }

    #if ASH_DEV
    /// Delivers a hot key event through the same Carbon handler a real press
    /// reaches, for the self-test (a real press needs Accessibility to fake).
    static func simulatePress() {
        var event: EventRef?
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, EventAttributes(kEventAttributeNone), &event)
        guard let event else { return }
        var id = EventHotKeyID(signature: OSType(0x4153_4821), id: 1)
        SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                          MemoryLayout<EventHotKeyID>.size, &id)
        SendEventToEventTarget(event, GetApplicationEventTarget())
        ReleaseEvent(event)
    }
    #endif
}

extension HotKey {
    /// For an `NSMenuItem` key equivalent.
    var menuModifiers: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: UInt(cocoaModifiers)) }
}
