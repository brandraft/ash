import AppKit
import AshCore
import CoreText

@MainActor
final class RowRenderer {
    struct TextLine {
        let line: CTLine
        let width: CGFloat
        let baseline: CGFloat

        init(_ text: String, font: NSFont) {
            line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                .font: font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
            ]))
            var ascent: CGFloat = 0, descent: CGFloat = 0
            width = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
            baseline = (Metrics.rowHeight - ascent + descent) / 2
        }

        func draw(at x: CGFloat, width available: CGFloat, token: CTLine, in context: CGContext) {
            guard available > 0 else { return }
            let visible: CTLine
            if width > available {
                guard let truncated = CTLineCreateTruncatedLine(line, available, .end, token) else { return }
                visible = truncated
            } else {
                visible = line
            }
            context.textPosition = CGPoint(x: x, y: baseline)
            CTLineDraw(visible, context)
        }
    }

    struct Row {
        let title: TextLine
        let kind: TextLine
        let action: TextLine
        let app: Launchable?
        let symbol: String?
    }

    private let regular = NSFont.systemFont(ofSize: 14)
    private let answer = NSFont.monospacedDigitSystemFont(ofSize: 17, weight: .semibold)
    private lazy var ellipsis = TextLine("…", font: regular).line
    private var titles: [String: TextLine] = [:]
    private var accessories: [String: TextLine] = [:]
    private var symbols: [String: (CGImage, CGSize)] = [:]

    func clearTitles() { titles.removeAll() }

    func appearanceChanged() {
        clearTitles()
        accessories.removeAll()
        symbols.removeAll()
    }

    func accessory(_ text: String) -> TextLine {
        if let line = accessories[text] { return line }
        let line = TextLine(text, font: .systemFont(ofSize: 12))
        accessories[text] = line
        return line
    }

    func prepare(_ item: ResultItem) -> Row {
        switch item {
        case .open(let app):
            let title = titles[app.id] ?? TextLine(app.name, font: regular)
            titles[app.id] = title
            switch app.kind {
            case .app:
                return Row(title: title, kind: accessory(""), action: accessory("Open  ↩"), app: app, symbol: nil)
            case .settingsPane:
                return Row(title: title, kind: accessory("System Settings"), action: accessory("Open Settings  ↩"), app: app, symbol: nil)
            case .folder:
                return Row(title: title, kind: accessory("Folder"), action: accessory("Open  ↩"), app: app, symbol: nil)
            case .command(let command):
                return Row(title: title, kind: accessory("Command"), action: accessory("Run  ↩"), app: nil, symbol: command.symbolName)
            }
        case .calculation(let value):
            return Row(title: TextLine(value, font: answer), kind: accessory("Calculator"),
                       action: accessory("Copy  ↩"), app: nil, symbol: "equal")
        case .website(let url):
            return Row(title: TextLine(url.absoluteString.replacingOccurrences(of: "https://", with: ""), font: regular),
                       kind: accessory("Website"), action: accessory("Open URL  ↩"), app: nil, symbol: "globe")
        case .webSearch(let query, let engine):
            return Row(title: TextLine("Search \(engine.name) for “\(query)”", font: regular),
                       kind: accessory("Web Search"), action: accessory("Search  ↩"), app: nil, symbol: "magnifyingglass")
        }
    }

    private func symbol(_ name: String) -> (CGImage, CGSize)? {
        if let hit = symbols[name] { return hit }
        let config = NSImage.SymbolConfiguration(pointSize: 17, weight: .medium)
            .applying(.init(hierarchicalColor: .secondaryLabelColor))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config),
              let pixels = image.cgImage(forProposedRect: nil, context: .current, hints: nil) else { return nil }
        symbols[name] = (pixels, image.size)
        return (pixels, image.size)
    }

    func draw(_ row: Row, in rect: CGRect, selected: Bool, label override: String? = nil, icons: IconAtlas, context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        let frame = CGRect(origin: .zero, size: rect.size)
        if selected {
            let dark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            context.setFillColor(CGColor(gray: dark ? 1 : 0, alpha: dark ? 0.12 : 0.07))
            context.addPath(CGPath(roundedRect: frame, cornerWidth: 20, cornerHeight: 20, transform: nil))
            context.fillPath()
        }
        if let app = row.app, let image = icons.icon(for: app) {
            context.draw(image, in: CGRect(x: 12, y: frame.midY - 16, width: 32, height: 32))
        } else if let name = row.symbol, let (image, size) = symbol(name) {
            context.draw(image, in: CGRect(x: 28 - size.width / 2, y: frame.midY - size.height / 2, width: size.width, height: size.height))
        }
        let label = selected ? override.map(accessory) ?? row.action : row.kind
        let x = frame.width - 14 - label.width
        context.setFillColor(NSColor.secondaryLabelColor.cgColor)
        label.draw(at: x, width: label.width, token: ellipsis, in: context)
        context.setFillColor(NSColor.labelColor.cgColor)
        row.title.draw(at: 56, width: x - 72, token: ellipsis, in: context)
    }
}

extension SystemCommand {
    var symbolName: String {
        switch self {
        case .lockScreen: "lock"
        case .sleep: "moon"
        case .restart: "arrow.clockwise"
        case .shutDown: "power"
        case .logOut: "rectangle.portrait.and.arrow.right"
        case .emptyTrash: "trash"
        case .toggleDarkMode: "circle.lefthalf.filled"
        }
    }
}
