import AppKit
import AshCore

enum Metrics {
    static let width: CGFloat = 680
    static let fieldHeight: CGFloat = 52
    static let rowHeight: CGFloat = 44
    static let listPadding: CGFloat = 6
    /// Half the field height: an empty Ash is a capsule.
    static let cornerRadius: CGFloat = 26

    static func height(rows: Int) -> CGFloat {
        rows == 0 ? fieldHeight : fieldHeight + 1 + listPadding * 2 + CGFloat(rows) * rowHeight
    }
}

/// Borderless, non-activating, created once and only ever shown or hidden:
/// opening Ash never builds a window, so it is on screen in the next frame.
final class LauncherPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: Metrics.width, height: Metrics.fieldHeight),
                   styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .modalPanel
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    #if ASH_DEV
    private(set) var shadowInvalidations = 0
    override func invalidateShadow() {
        shadowInvalidations += 1
        super.invalidateShadow()
    }
    #endif

    var onCommandReturn: (() -> Void)?
    var onCopyPath: (() -> Void)?
    var onReturn: ((ResultAction) -> Void)?
    var onModifiersChanged: ((NSEvent.ModifierFlags) -> Void)?

    private static func isReturn(_ event: NSEvent) -> Bool {
        event.keyCode == 36 || event.keyCode == 76 // Return, keypad Enter
    }

    /// Keypad Enter also carries .numericPad, so compare modifier keys only.
    private static func modifiers(_ event: NSEvent) -> NSEvent.ModifierFlags {
        event.modifierFlags.intersection([.command, .shift, .option, .control])
    }

    /// ⌘↩ and ⌥⌘C never reach the text field, so catch them here.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if Self.isReturn(event), Self.modifiers(event) == .command {
            onCommandReturn?()
            return true
        }
        // The C key by position too, for layouts whose letter there is not Latin.
        let letter = event.charactersIgnoringModifiers?.lowercased()
        if letter == "c" || event.keyCode == 8 && letter?.first?.isASCII == false, Self.modifiers(event) == [.command, .option] {
            onCopyPath?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// The field editor turns ⌥↩ and ⌃↩ into different commands, or none.
    /// Every Return with ⌥ or ⌃ is taken here instead, before it gets there.
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .keyDown where Self.isReturn(event) && !Self.modifiers(event).isDisjoint(with: [.option, .control])
                && !Self.modifiers(event).contains(.command):
            if let action = ResultAction(returnWith: Self.modifiers(event)) { onReturn?(action) } else { NSSound.beep() }
        case .flagsChanged, .keyDown:
            // A key press also says which modifiers are down, in case their
            // change reached another app (⌥ let go right after ⌥Space).
            onModifiersChanged?(Self.modifiers(event))
            super.sendEvent(event)
        default:
            super.sendEvent(event)
        }
    }
}

/// Top-down coordinates for hand-placed subviews.
class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
