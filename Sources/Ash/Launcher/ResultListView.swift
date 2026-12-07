import AppKit
import AshCore

final class ResultListView: FlippedView {
    private let renderer = RowRenderer()
    private var items: [ResultItem] = []
    private var rows: [RowRenderer.Row] = []
    private weak var icons: IconAtlas?
    var selected = 0 {
        didSet {
            guard selected != oldValue else { return }
            setNeedsDisplay(rowRect(oldValue))
            setNeedsDisplay(rowRect(selected))
            if let elements = accessibilityRows {
                for (i, element) in elements.enumerated() { element.setAccessibilitySelected(i == selected) }
                NSAccessibility.post(element: self, notification: .selectedChildrenChanged)
            }
        }
    }
    /// Modifier keys held now. The selected row's label says what Return does with them.
    var modifiers: NSEvent.ModifierFlags = [] {
        didSet { if modifiers != oldValue { setNeedsDisplay(rowRect(selected)) } }
    }
    var onHover: ((Int) -> Void)?
    var onClick: ((Int, NSEvent.ModifierFlags) -> Void)?
    /// An assistive app pressed a row.
    var onPress: ((Int) -> Void)?
    var onAppearanceChanged: (() -> Void)?
    /// Built only when an assistive app asks, then kept until the rows change.
    private var accessibilityRows: [NSAccessibilityElement]?

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        renderer.appearanceChanged()
        reloadRows()
        onAppearanceChanged?()
    }

    func clearTitleCache() { renderer.clearTitles() }

    func show(_ items: [ResultItem], selected: Int, icons: IconAtlas) {
        self.icons = icons
        if self.items != items {
            self.items = items
            reloadRows()
        }
        self.selected = selected
    }

    private func reloadRows() {
        rows = items.map(renderer.prepare)
        accessibilityRows = nil
        needsDisplay = true
    }

    private func rowRect(_ index: Int) -> NSRect {
        NSRect(x: 0, y: CGFloat(index) * Metrics.rowHeight, width: bounds.width, height: Metrics.rowHeight)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext, let icons else { return }
        for (index, row) in rows.enumerated() {
            let frame = rowRect(index)
            guard needsToDraw(frame) else { continue }
            let label = index == selected ? ResultAction.label(for: items[index], flags: modifiers) : nil
            renderer.draw(row, in: frame, selected: index == selected, label: label, icons: icons, context: context)
        }
    }

    private func row(at event: NSEvent) -> Int? {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return nil }
        let index = Int(point.y / Metrics.rowHeight)
        return items.indices.contains(index) ? index : nil
    }

    override func mouseMoved(with event: NSEvent) { if let index = row(at: event) { onHover?(index) } }
    /// ⌃-click is the Mac's secondary click. Rows have no menu, so it does nothing.
    override func mouseDown(with event: NSEvent) {
        guard !event.modifierFlags.contains(.control), let index = row(at: event) else { return }
        onClick?(index, event.modifierFlags)
    }

    static func spoken(_ item: ResultItem) -> String {
        switch item {
        case .calculation(let answer): "\(answer), calculation, Return copies"
        case .open(let item):
            switch item.kind {
            case .app: "\(item.name), app"
            case .settingsPane: "\(item.name), System Settings"
            case .folder: "\(item.name), folder"
            case .command: "\(item.name), command"
            }
        case .website(let url): "\(url.host() ?? url.absoluteString), website"
        case .webSearch(let query, let engine): "Search \(engine.name) for \(query)"
        }
    }

    // MARK: Accessibility

    // Rows are drawn, not views. Each one is an element of its own, so Voice
    // Control can name and press it, and Switch Control can step through.
    override func isAccessibilityElement() -> Bool { !items.isEmpty }
    override func accessibilityRole() -> NSAccessibility.Role? { .list }
    override func accessibilityLabel() -> String? { "Results" }

    override func accessibilityChildren() -> [Any]? {
        if let accessibilityRows { return accessibilityRows }
        let elements = items.enumerated().map { index, item in
            // An assistive app may hold on to a row after the results change;
            // pressing it then does nothing rather than open whatever moved there.
            let element = RowElement { [weak self] in
                guard let self, self.items.indices.contains(index), self.items[index] == item else { return false }
                self.onPress?(index)
                return true
            }
            element.setAccessibilityRole(.button)
            element.setAccessibilityLabel(Self.spoken(item))
            element.setAccessibilityFrameInParentSpace(rowRect(index))
            element.setAccessibilityParent(self)
            element.setAccessibilitySelected(index == selected)
            return element as NSAccessibilityElement
        }
        accessibilityRows = elements
        return elements
    }

    override func accessibilityVisibleChildren() -> [Any]? { accessibilityChildren() }

    // Assistive apps call this on the main thread.
    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        let row = MainActor.assumeIsolated { () -> RowElement? in
            guard let window, let rows = accessibilityChildren() else { return nil }
            let local = convert(window.convertPoint(fromScreen: point), from: nil)
            let index = Int(local.y / Metrics.rowHeight)
            return bounds.contains(local) && rows.indices.contains(index) ? rows[index] as? RowElement : nil
        }
        return row ?? super.accessibilityHitTest(point)
    }

    override func accessibilitySelectedChildren() -> [Any]? {
        guard let rows = accessibilityChildren(), rows.indices.contains(selected) else { return [] }
        return [rows[selected]]
    }

    /// Immutable after init, and only used on the main thread.
    private final class RowElement: NSAccessibilityElement, @unchecked Sendable {
        private let press: @MainActor @Sendable () -> Bool

        init(press: @escaping @MainActor @Sendable () -> Bool) {
            self.press = press
            super.init()
        }

        // Assistive apps call this on the main thread.
        override func accessibilityPerformPress() -> Bool {
            let press = press
            return MainActor.assumeIsolated { press() }
        }
    }
}
