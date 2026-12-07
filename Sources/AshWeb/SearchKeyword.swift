import Foundation

/// A word and a space before a query picks where to search: `gh ash`,
/// `yt lofi`, `w lisbon`, `maps coffee`. No `g`: the last row already
/// searches the default engine.
public enum SearchKeyword {
    static let engines: [String: SearchEngine] = {
        let language = Locale.preferredLanguages.first?.split(separator: "-").first.map(String.init)
        let wiki = language.map { $0.count == 2 && $0.allSatisfy(\.isLetter) } == true ? language ?? "en" : "en"
        return [
            "ddg": SearchEngine(name: "DuckDuckGo", template: "https://duckduckgo.com/?q=%s"),
            "gh": SearchEngine(name: "GitHub", template: "https://github.com/search?q=%s"),
            "yt": SearchEngine(name: "YouTube", template: "https://www.youtube.com/results?search_query=%s"),
            "w": SearchEngine(name: "Wikipedia", template: "https://\(wiki).wikipedia.org/w/index.php?search=%s"),
            "maps": SearchEngine(name: "Maps", template: "maps://?q=%s"),
        ]
    }()

    /// The engine and the query after the keyword, or nil when the text does
    /// not start with a keyword followed by something to search for.
    public static func match(_ text: String) -> (engine: SearchEngine, query: String)? {
        guard let space = text.firstIndex(of: " "), let engine = engines[text[..<space].lowercased()] else { return nil }
        let query = text[space...].trimmingCharacters(in: .whitespaces)
        return query.isEmpty ? nil : (engine, query)
    }
}
