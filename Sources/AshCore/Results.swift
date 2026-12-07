import Foundation

/// One row in the result list.
public enum ResultItem: Sendable, Equatable {
    case calculation(String)
    case open(Launchable)
    case website(URL)
    case webSearch(String, SearchEngine)
}

public enum Results {
    public static let maxRows = 8

    /// Calculator answer first, then a keyword search (`gh ash`) and an
    /// address the user typed, unless an app is called exactly that (or, for
    /// a keyword, the whole text names an app: `gh desktop`, but not a
    /// settings pane: `w apple` still searches), then apps,
    /// folders and commands, and a web search as the last row.
    public static func make(
        for text: String,
        index: SearchIndex,
        usage: Usage,
        engine: SearchEngine,
        calculate: (String) -> String?,
        now: Date = .now,
        frontmostBundleID: String? = nil,
        keyboardLayout: KeyboardLayout = .qwerty
    ) -> [ResultItem] {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return [] }
        var rows: [ResultItem] = []
        if let answer = calculate(trimmed) { rows.append(.calculation(answer)) }
        let keyword = SearchKeyword.match(trimmed).map { ResultItem.webSearch($0.query, $0.engine) }
        let typed = [keyword, URLDetector.url(for: trimmed).map(ResultItem.website)].compactMap { $0 }
        let slots = maxRows - rows.count - typed.count - 1
        let apps = Ranker.rank(trimmed, in: index, usage: usage, limit: slots, now: now,
                               frontmostBundleID: frontmostBundleID, keyboardLayout: keyboardLayout)
        let named = !typed.isEmpty && apps.first.map { app in
            let query = Query(trimmed)
            return Query(app.name).compact == query.compact
                || keyword != nil && app.kind == .app && (Matcher.match(query, SearchKey(app.name))?.tier ?? .typo) >= .wordChunks
        } ?? false
        if !named { rows += typed }
        rows += apps.map(ResultItem.open)
        if named { rows += typed }
        rows.append(.webSearch(trimmed, engine))
        return rows
    }
}
