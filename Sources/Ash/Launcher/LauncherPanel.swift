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
    var onReturn: (() -> Void)?
    var onReveal: (() -> Void)?

    private static func isReturn(_ event: NSEvent) -> Bool {
        event.keyCode == 36 || event.keyCode == 76 // Return, keypad Enter
    }

    /// Keypad Enter also carries .numericPad, so compare modifier keys only.
    private static func modifiers(_ event: NSEvent) -> NSEvent.ModifierFlags {
        event.modifierFlags.intersection([.command, .shift, .option, .control])
    }

    /// ⌘↩ never reaches the text field as a newline, so catch it here,
    /// with ⌘R: the letter as typed with ⌘, which layouts like Dvorak –
    /// QWERTY ⌘ change, and the R key by position for layouts whose letter
    /// there is not Latin.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard Self.modifiers(event) == .command else { return super.performKeyEquivalent(with: event) }
        if Self.isReturn(event) {
            onCommandReturn?()
            return true
        }
        let letter = event.characters?.lowercased()
        if letter == "r" || event.keyCode == 15 && letter?.first?.isASCII == false {
            onReveal?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// ⌥ or ⌃ may still be down from the shortcut (⌥Space) when Return comes.
    /// The field editor turns ⌥↩ and ⌃↩ into other commands, or none, so
    /// they are taken here and open like Return.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, Self.isReturn(event), !Self.modifiers(event).isDisjoint(with: [.option, .control]),
           !Self.modifiers(event).contains(.command) {
            onReturn?()
        } else {
            super.sendEvent(event)
        }
    }
}

/// Top-down coordinates for hand-placed subviews.
class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
