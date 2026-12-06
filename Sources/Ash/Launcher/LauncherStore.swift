import AppKit
import AshCore

@MainActor
final class LauncherStore {
    private(set) var query = ""
    private(set) var results: [ResultItem] = []
    private(set) var selected = 0
    var index = SearchIndex([]) {
        didSet {
            onIndexChanged?()
            if !query.isEmpty && selected == 0 { search(query) }
        }
    }
    var usage = Usage()
    var calculator: Calculator? {
        didSet { if !query.isEmpty && selected == 0 { search(query) } }
    }
    var engine = SearchEngine.google
    var keyboardLayout = KeyboardLayout.qwerty {
        didSet { if !query.isEmpty { search(query) } }
    }
    var frontmostBundleID: String?
    var onIndexChanged: (() -> Void)?
    var onResultsChanged: (() -> Void)?
    var onUse: ((Usage) -> Void)?

    func search(_ text: String) {
        query = text
        results = Results.make(for: text, index: index, usage: usage, engine: engine,
                               calculate: { calculator?.evaluate($0) }, frontmostBundleID: frontmostBundleID,
                               keyboardLayout: keyboardLayout)
        selected = 0
        onResultsChanged?()
    }

    func reset() {
        query = ""
        results = []
        selected = 0
        frontmostBundleID = nil
    }

    func select(_ index: Int) {
        guard !results.isEmpty else { return }
        selected = (index % results.count + results.count) % results.count
    }

    func recordUsage(for item: ResultItem) {
        guard case .open(let launchable) = item else { return }
        let skipped = results.prefix(selected).first { if case .open = $0 { true } else { false } }
        var skippedTopID: String?
        if case .open(let top) = skipped { skippedTopID = top.id }
        usage.record(launchable.id, query: query, skippedTopID: skippedTopID, frontmostBundleID: frontmostBundleID)
        onUse?(usage)
    }
}
