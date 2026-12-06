import Foundation

/// Something Ash can open by name: an app or a System Settings pane.
public struct Launchable: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable { case app, settingsPane }

    /// Resolved path of the bundle. Stable across launches, so usage is keyed by it.
    public let id: String
    public let name: String
    /// Other names the item answers to: bundle names, former names, aliases.
    public let aliases: [String]
    public let searchTerms: [String]
    public let infoModified: Date?
    public let kind: Kind
    /// What to open: the bundle for apps, an `x-apple.systempreferences:` URL for panes.
    public let url: URL
    public let modified: Date
    public let bundleID: String?

    public init(id: String, name: String, aliases: [String] = [], searchTerms: [String] = [], kind: Kind, url: URL, modified: Date = .distantPast, bundleID: String? = nil, infoModified: Date? = nil) {
        self.id = id
        self.name = name
        self.aliases = aliases
        self.searchTerms = searchTerms
        self.infoModified = infoModified
        self.kind = kind
        self.url = url
        self.modified = modified
        self.bundleID = bundleID
    }

    func renamed(_ newName: String) -> Launchable {
        Launchable(id: id, name: newName, aliases: [name] + aliases, searchTerms: searchTerms, kind: kind, url: url, modified: modified, bundleID: bundleID, infoModified: infoModified)
    }
}
