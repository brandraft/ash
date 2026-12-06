import AppKit
import AshCore

/// Owns the panel and everything the user types into it. Every keystroke runs
/// synchronously on the main thread: ranking is ~0.1 ms and the calculator
/// ~0.3 ms, so results land in the same frame as the letter that caused them.
@MainActor
final class Launcher: NSObject, NSTextFieldDelegate, NSWindowDelegate {
    let panel = LauncherPanel()
    let field = SearchField()
    private let glass = NSGlassEffectView()
    private let separator = NSBox()
    private let list = ResultList(frame: NSRect(x: Metrics.listPadding, y: Metrics.fieldHeight + 1 + Metrics.listPadding,
                                                 width: Metrics.width - Metrics.listPadding * 2, height: CGFloat(Results.maxRows) * Metrics.rowHeight))
    private let icons = Icons()

    private(set) var results: [ResultItem] = []
    private(set) var selected = 0

    var index = SearchIndex([]) {
        didSet {
            let first = oldValue.items.isEmpty
            icons.warm(index.items) { [weak self] in if first { self?.prewarm(query: "a") } }
            if panel.isVisible { refresh() }
        }
    }
    var usage = Usage()
    /// Arrives off the main thread after launch and again after a rates
    /// refresh; whatever is already typed is recalculated with it, unless
    /// the person has moved the selection, which a refresh would reset.
    var calculator: Calculator? {
        didSet { if panel.isVisible && selected == 0 { refresh() } }
    }
    var engine = SearchEngine.google
    var onShow: (() -> Void)?
    /// Replaces opening for the `--keys` self-test.
    var onOpen: ((ResultItem) -> Void)?
    var onUse: ((Usage) -> Void)?

    override init() {
        super.init()
        let content = FlippedView(frame: NSRect(x: 0, y: 0, width: Metrics.width, height: Metrics.fieldHeight))
        let magnifier = NSImageView(image: NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)!
            .withSymbolConfiguration(.init(pointSize: 17, weight: .medium))!)
        magnifier.contentTintColor = .secondaryLabelColor
        magnifier.frame = NSRect(x: 20, y: (Metrics.fieldHeight - 22) / 2, width: 22, height: 22)
        field.frame = NSRect(x: 52, y: (Metrics.fieldHeight - 26) / 2, width: Metrics.width - 72, height: 26)
        field.delegate = self
        field.setAccessibilityLabel("Search Ash")
        separator.boxType = .separator
        separator.frame = NSRect(x: 0, y: Metrics.fieldHeight, width: Metrics.width, height: 1)
        for view in [magnifier, field, separator] { content.addSubview(view) }
        list.onHover = { [weak self] in self?.select($0) }
        list.onClick = { [weak self] in self?.select($0); self?.perform() }
        content.addSubview(list)
        glass.cornerRadius = Metrics.cornerRadius
        // A light wash of the window color keeps text legible over busy wallpapers.
        glass.tintColor = NSColor.windowBackgroundColor.withAlphaComponent(0.35)
        glass.contentView = content
        // The window is always tall enough for every row and transparent
        // below the glass. Only the glass changes height as results come and
        // go: resizing a window is a window server round trip per keystroke.
        let size = NSSize(width: Metrics.width, height: Metrics.height(rows: Results.maxRows))
        panel.setContentSize(size)
        let root = FlippedView(frame: NSRect(origin: .zero, size: size))
        root.addSubview(glass)
        panel.contentView = root
        panel.delegate = self
        panel.onCommandReturn = { [weak self] in self?.searchWeb() }
        icons.appearance = NSApp.effectiveAppearance
        layoutRows()
        prewarm()
    }

    /// The first time the glass is put on screen costs tens of milliseconds
    /// (materials, shaders, backing stores). Pay that at launch, invisibly,
    /// instead of on the first ⌥Space.
    /// Runs again with a real query once the apps and their icons are loaded,
    /// so the first rows ever drawn are not drawn on the first keystroke.
    private func prewarm(query: String = "") {
        guard !panel.isVisible else { return }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        field.stringValue = query
        refresh()
        panel.displayIfNeeded()
        CATransaction.flush()
        field.stringValue = ""
        refresh()
        panel.orderOut(nil)
        panel.alphaValue = 1
    }

    // MARK: Showing

    var isShown: Bool { panel.isVisible }

    func toggle() { isShown ? hide() : show() }

    func show() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let top = visible.maxY - visible.height * 0.22
            let height = Metrics.height(rows: Results.maxRows)
            panel.setFrameOrigin(NSPoint(x: visible.midX - Metrics.width / 2, y: top - height))
        }
        icons.appearance = panel.effectiveAppearance
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
        onShow?()
    }

    func hide() {
        panel.orderOut(nil)
        field.stringValue = ""
        refresh()
    }

    func windowDidResignKey(_ notification: Notification) { hide() }

    // MARK: Typing

    func controlTextDidChange(_ obj: Notification) { refresh() }

    func refresh() {
        let text = field.stringValue
        results = Results.make(for: text, index: index, usage: usage, engine: engine,
                               calculate: { [calculator] in calculator?.evaluate($0) })
        selected = 0
        layoutRows()
        announceSelection()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.insertTab(_:)):
            select(selected + 1)
        case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.insertBacktab(_:)):
            select(selected - 1)
        case #selector(NSResponder.insertNewline(_:)):
            perform()
        case #selector(NSResponder.cancelOperation(_:)):
            if field.stringValue.isEmpty { hide() } else { field.stringValue = ""; refresh() }
        default:
            return false
        }
        return true
    }

    /// ⌘↩: search the web for exactly what was typed, whatever is selected.
    func searchWeb() {
        if let last = results.last { open(last) }
    }

    func select(_ i: Int) {
        guard !results.isEmpty else { return }
        selected = (i + results.count) % results.count
        list.selected = selected
        announceSelection()
    }

    /// Rows are drawn, not views, so VoiceOver hears the selected one.
    private func announceSelection() {
        guard NSWorkspace.shared.isVoiceOverEnabled, results.indices.contains(selected) else { return }
        NSAccessibility.post(element: field, notification: .announcementRequested, userInfo: [
            .announcement: ResultList.spoken(results[selected]), .priority: NSAccessibilityPriorityLevel.medium.rawValue,
        ])
    }

    // MARK: Acting

    func perform() {
        guard results.indices.contains(selected) else { return }
        open(results[selected])
    }

    private func open(_ item: ResultItem) {
        let query = field.stringValue
        hide()
        if let onOpen { return onOpen(item) }
        switch item {
        case .calculation(let answer):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(answer, forType: .string)
        case .open(let launchable):
            usage.record(launchable.id, query: query)
            onUse?(usage)
            if launchable.kind == .app {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                NSWorkspace.shared.openApplication(at: launchable.url, configuration: config)
            } else {
                NSWorkspace.shared.open(launchable.url)
            }
        case .website(let url):
            NSWorkspace.shared.open(url)
        case .webSearch(let text, let engine):
            if let url = engine.url(for: text) { NSWorkspace.shared.open(url) }
        }
    }

    // MARK: Layout

    private func layoutRows() {
        list.show(results, selected: selected, icons: icons)
        separator.isHidden = results.isEmpty
        let height = Metrics.height(rows: results.count)
        if glass.frame.height != height {
            glass.frame = NSRect(x: 0, y: 0, width: Metrics.width, height: height)
            panel.invalidateShadow()
        }
    }
}
