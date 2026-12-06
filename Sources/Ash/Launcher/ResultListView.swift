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
        }
    }
    var onHover: ((Int) -> Void)?
    var onClick: ((Int) -> Void)?
    var onAppearanceChanged: (() -> Void)?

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
        self.selected = selected
        guard self.items != items else { return }
        self.items = items
        reloadRows()
    }

    private func reloadRows() {
        rows = items.map(renderer.prepare)
        needsDisplay = true
    }

    private func rowRect(_ index: Int) -> NSRect {
        NSRect(x: 0, y: CGFloat(index) * Metrics.rowHeight, width: bounds.width, height: Metrics.rowHeight)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext, let icons else { return }
        for (index, row) in rows.enumerated() {
            let frame = rowRect(index)
            if needsToDraw(frame) { renderer.draw(row, in: frame, selected: index == selected, icons: icons, context: context) }
        }
    }

    private func row(at event: NSEvent) -> Int? {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return nil }
        let index = Int(point.y / Metrics.rowHeight)
        return items.indices.contains(index) ? index : nil
    }

    override func mouseMoved(with event: NSEvent) { if let index = row(at: event) { onHover?(index) } }
    override func mouseDown(with event: NSEvent) { if let index = row(at: event) { onClick?(index) } }

    static func spoken(_ item: ResultItem) -> String {
        switch item {
        case .calculation(let answer): "\(answer), calculation, Return copies"
        case .open(let item): item.kind == .app ? "\(item.name), app" : "\(item.name), System Settings"
        case .website(let url): "\(url.host() ?? url.absoluteString), website"
        case .webSearch(let query, let engine): "Search \(engine.name) for \(query)"
        }
    }
}
