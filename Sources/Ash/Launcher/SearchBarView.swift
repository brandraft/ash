import AppKit

final class SearchBarView: FlippedView {
    let field = SearchField()

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: Metrics.width, height: Metrics.fieldHeight))
        let magnifier = NSImageView(frame: NSRect(x: 20, y: (Metrics.fieldHeight - 22) / 2, width: 22, height: 22))
        magnifier.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 17, weight: .medium))
        magnifier.contentTintColor = .secondaryLabelColor
        field.frame = NSRect(x: 52, y: (Metrics.fieldHeight - 26) / 2, width: Metrics.width - 72, height: 26)
        field.setAccessibilityLabel("Search Ash")
        addSubview(magnifier)
        addSubview(field)
    }

    required init?(coder: NSCoder) { nil }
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

    required init?(coder: NSCoder) { nil }
}
