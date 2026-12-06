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

    /// Calculator answer first, then an address the user typed (unless an app
    /// is called exactly that), then apps, and a web search as the last row.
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
        let website = URLDetector.url(for: trimmed)
        let slots = maxRows - rows.count - (website == nil ? 0 : 1) - 1
        let apps = Ranker.rank(trimmed, in: index, usage: usage, limit: slots, now: now,
                               frontmostBundleID: frontmostBundleID, keyboardLayout: keyboardLayout)
        let exact = apps.first.map { Query($0.name).compact == Query(trimmed).compact } ?? false
        if let website, !exact { rows.append(.website(website)) }
        rows += apps.map(ResultItem.open)
        if let website, exact { rows.append(.website(website)) }
        rows.append(.webSearch(trimmed, engine))
        return rows
    }
}
