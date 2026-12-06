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

    var onCommandReturn: (() -> Void)?

    /// ⌘↩ never reaches the text field as a newline, so catch it here.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let isReturn = event.keyCode == 36 || event.keyCode == 76 // Return, keypad Enter
        // Keypad Enter also carries .numericPad, so compare modifier keys only.
        if isReturn, event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command {
            onCommandReturn?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// Top-down coordinates for hand-placed subviews.
class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class SearchField: NSTextField {
    init() {
        super.init(frame: .zero)
        isBordered = false
        drawsBackground = false
        focusRingType = .none
        font = .systemFont(ofSize: 20, weight: .regular)
        textColor = .labelColor
        usesSingleLineMode = true
        lineBreakMode = .byTruncatingHead
        cell?.isScrollable = true
        placeholderAttributedString = NSAttributedString(string: "Search, calculate, or open a URL", attributes: [
            .foregroundColor: NSColor.tertiaryLabelColor, .font: NSFont.systemFont(ofSize: 20, weight: .regular),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }
}

/// All result rows, drawn by one view. Eight text fields and image views per
/// keystroke cost layout passes and a deep layer tree to commit; drawing the
/// rows directly keeps a keystroke to one small redraw.
final class ResultList: FlippedView {
    private(set) var items: [ResultItem] = []
    private var lines: [Line] = []
    var selected = 0 { didSet { if selected != oldValue { needsDisplay = true } } }
    var onHover: ((Int) -> Void)?
    var onClick: ((Int) -> Void)?

    private struct Line {
        let icon: NSImage?
        let isSymbol: Bool
        let title: NSAttributedString
        let kind: String
        let action: String
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ items: [ResultItem], selected: Int, icons: Icons) {
        self.items = items
        self.selected = selected
        lines = items.map { Self.line(for: $0, icons: icons) }
        needsDisplay = true
    }

    private static let truncating: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return style
    }()

    private static func line(for item: ResultItem, icons: Icons) -> Line {
        func text(_ s: String, _ font: NSFont) -> NSAttributedString {
            NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: truncating])
        }
        let regular = NSFont.systemFont(ofSize: 14, weight: .regular)
        switch item {
        case .calculation(let answer):
            return Line(icon: symbol("equal"), isSymbol: true,
                        title: text(answer, .monospacedDigitSystemFont(ofSize: 17, weight: .semibold)), kind: "Calculator", action: "Copy")
        case .open(let launchable):
            return Line(icon: icons.icon(for: launchable), isSymbol: false, title: text(launchable.name, regular),
                        kind: launchable.kind == .app ? "" : "System Settings",
                        action: launchable.kind == .app ? "Open" : "Open Settings")
        case .website(let url):
            return Line(icon: symbol("globe"), isSymbol: true,
                        title: text(url.absoluteString.replacingOccurrences(of: "https://", with: ""), regular), kind: "Website", action: "Open URL")
        case .webSearch(let query, let engine):
            return Line(icon: symbol("magnifyingglass"), isSymbol: true,
                        title: text("Search \(engine.name) for “\(query)”", regular), kind: "Web Search", action: "Search")
        }
    }

    static func spoken(_ item: ResultItem) -> String {
        switch item {
        case .calculation(let answer): "\(answer), calculation, Return copies"
        case .open(let launchable): launchable.kind == .app ? "\(launchable.name), app" : "\(launchable.name), System Settings"
        case .website(let url): "\(url.host() ?? url.absoluteString), website"
        case .webSearch(let query, let engine): "Search \(engine.name) for \(query)"
        }
    }

    private static let accessoryFont = NSFont.systemFont(ofSize: 12, weight: .regular)
    private static let highlight = NSColor(name: nil) {
        $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 1, alpha: 0.12) : NSColor(white: 0, alpha: 0.07)
    }

    override func draw(_ dirtyRect: NSRect) {
        let width = bounds.width
        for (i, line) in lines.enumerated() {
            let row = NSRect(x: 0, y: CGFloat(i) * Metrics.rowHeight, width: width, height: Metrics.rowHeight)
            guard row.intersects(dirtyRect) else { continue }
            let isSelected = i == selected
            if isSelected {
                Self.highlight.setFill()
                // Concentric with the glass: its 26 pt corners, 6 pt further out.
                NSBezierPath(roundedRect: row, xRadius: 20, yRadius: 20).fill()
            }
            if let icon = line.icon {
                let size = line.isSymbol ? icon.size : NSSize(width: Icons.points, height: Icons.points)
                let frame = NSRect(x: 12 + (Icons.points - size.width) / 2, y: row.midY - size.height / 2,
                                   width: size.width, height: size.height)
                icon.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
            // Apps need no label: the icon says it. Everything else names its kind.
            let label = isSelected ? "\(line.action)  ↩" : line.kind
            let accessory = NSAttributedString(string: label, attributes: [
                .font: Self.accessoryFont, .foregroundColor: NSColor.secondaryLabelColor,
            ])
            let accessorySize = accessory.size()
            let accessoryX = width - 14 - accessorySize.width
            accessory.draw(at: NSPoint(x: accessoryX, y: row.midY - accessorySize.height / 2))
            let titleHeight = line.title.size().height
            line.title.draw(with: NSRect(x: 56, y: row.midY - titleHeight / 2, width: accessoryX - 56 - 16, height: titleHeight),
                            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
    }

    private func row(at event: NSEvent) -> Int? {
        let y = convert(event.locationInWindow, from: nil).y
        let i = Int(y / Metrics.rowHeight)
        return items.indices.contains(i) ? i : nil
    }

    override func mouseMoved(with event: NSEvent) { if let i = row(at: event) { onHover?(i) } }
    override func mouseDown(with event: NSEvent) { if let i = row(at: event) { onClick?(i) } }

    private static var symbols: [String: NSImage] = [:]
    static func symbol(_ name: String) -> NSImage? {
        if let hit = symbols[name] { return hit }
        let config = NSImage.SymbolConfiguration(pointSize: 17, weight: .medium)
            .applying(.init(hierarchicalColor: .secondaryLabelColor))
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
        symbols[name] = image
        return image
    }
}
