import Foundation

/// Something Ash can open by name: an app or a System Settings pane.
public struct Launchable: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable { case app, settingsPane }

    /// Resolved path of the bundle. Stable across launches, so usage is keyed by it.
    public let id: String
    public let name: String
    /// Other names the item answers to: bundle names, former names, aliases.
    public let aliases: [String]
    public let kind: Kind
    /// What to open: the bundle for apps, an `x-apple.systempreferences:` URL for panes.
    public let url: URL
    public let modified: Date
    public let bundleID: String?

    public init(id: String, name: String, aliases: [String] = [], kind: Kind, url: URL, modified: Date = .distantPast, bundleID: String? = nil) {
        self.id = id
        self.name = name
        self.aliases = aliases
        self.kind = kind
        self.url = url
        self.modified = modified
        self.bundleID = bundleID
    }

    func renamed(_ newName: String) -> Launchable {
        Launchable(id: id, name: newName, aliases: [name] + aliases, kind: kind, url: url, modified: modified, bundleID: bundleID)
    }
}

/// Finds apps by walking the folders apps live in, instead of asking Spotlight.
/// Spotlight's index silently drops apps (region policy, damaged index, excluded
/// volumes) and returns hundreds of background agents; the folders are the
/// ground truth and a warm scan takes a few milliseconds.
public enum Catalog {
    static let home = FileManager.default.homeDirectoryForCurrentUser.path

    /// Folders searched one level below their top: `/Applications/Utilities`,
    /// `/Applications/Setapp`, `~/Applications/Chrome Apps.localized` and so on.
    static let roots = [
        "/Applications",
        home + "/Applications",
        "/System/Applications",
        "/System/Library/CoreServices/Applications",
        "/System/Cryptexes/App/System/Applications",
    ]

    /// Single apps outside those folders.
    static let extras = ["/System/Library/CoreServices/Finder.app"]

    /// Names macOS used to use. Spotlight keeps these in `kMDItemAlternateNames`,
    /// but reading them means trusting the index again.
    static let formerNames: [String: [String]] = [
        "com.apple.systempreferences": ["System Preferences", "Preferences", "Settings"],
        "com.apple.Music": ["iTunes"],
        "com.apple.ScreenContinuity": ["iPhone"],
        "com.apple.Passwords": ["Keychain Passwords"],
    ]

    /// Every app on disk, with clashing names told apart.
    public static func apps() -> [Launchable] { disambiguated(scan()) }

    /// Every app on disk, named as the apps name themselves. Bundles whose
    /// modification time has not changed since `previous` (an earlier `scan`)
    /// are reused without reading their Info.plist.
    public static func scan(reusing previous: [Launchable] = []) -> [Launchable] {
        let known = Dictionary(previous.filter { $0.kind == .app }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var seen = Set<String>()
        var found: [Launchable] = []
        func add(_ path: String) {
            let real = (path as NSString).resolvingSymlinksInPath
            guard seen.insert(real).inserted else { return }
            let modified = modificationDate(real)
            guard let item = known[real].flatMap({ $0.modified == modified ? $0 : nil }) ?? app(at: real, modified: modified)
            else { return }
            found.append(item)
            // Xcode ships Simulator, Instruments and friends inside itself.
            // Other apps' inner bundles (Finder's "Recents") are not apps.
            guard item.bundleID == "com.apple.dt.Xcode" else { return }
            for sub in ["/Contents/Applications", "/Contents/Developer/Applications"] {
                for child in bundles(in: real + sub) { add(child) }
            }
        }
        for root in roots {
            for entry in children(of: root) {
                if entry.hasSuffix(".app") {
                    add(entry)
                } else if isDirectory(entry) {
                    for nested in bundles(in: entry) { add(nested) }
                }
            }
        }
        extras.forEach(add)
        return found
    }

    /// Two apps showing the same name are indistinguishable in a list. Fall
    /// back to the file name ("Siri AI.app" calls itself "Siri"), then name
    /// where the copy lives: "Instruments (Xcode-26.3.0)", "Chrome (~/Applications)".
    public static func disambiguated(_ items: [Launchable]) -> [Launchable] {
        func renamed(_ items: [Launchable], _ newName: (Launchable) -> String) -> [Launchable] {
            let counts = Dictionary(items.map { ($0.name, 1) }, uniquingKeysWith: +)
            return items.map { item in
                let name = newName(item)
                return counts[item.name, default: 0] > 1 && name != item.name ? item.renamed(name) : item
            }
        }
        let byFile = renamed(items) { $0.url.deletingPathExtension().lastPathComponent }
        return renamed(byFile) { item in
            let parent = (item.id as NSString).deletingLastPathComponent
            let container = parent.split(separator: "/").last { $0.hasSuffix(".app") }
                .map { String($0.dropLast(4)) } ?? (parent as NSString).abbreviatingWithTildeInPath
            return "\(item.name) (\(container))"
        }
    }

    public static func settingsPanes() -> [Launchable] {
        let dir = "/System/Library/ExtensionKit/Extensions"
        return children(of: dir).compactMap { path in
            guard path.hasSuffix(".appex"), let bundle = Bundle(path: path),
                  let info = bundle.infoDictionary,
                  let attributes = info["EXAppExtensionAttributes"] as? [String: Any],
                  attributes["EXExtensionPointIdentifier"] as? String == "com.apple.Settings.extension.ui",
                  let settings = attributes["SettingsExtensionAttributes"] as? [String: Any],
                  settings["allowsXAppleSystemPreferencesURLScheme"] as? Bool == true,
                  let id = bundle.bundleIdentifier,
                  let url = URL(string: "x-apple.systempreferences:" + id)
            else { return nil }
            // Names live in different places per pane: sidebar titles (Battery
            // and Energy share one pane), the localized Info.plist, or only the
            // raw Info.plist. Take the first that reads like a name.
            let localized = bundle.localizedInfoDictionary ?? [:]
            let candidates = sidebarTitles(attributes).map { bundle.localizedString(forKey: $0, value: nil, table: nil) }
                + [localized["CFBundleDisplayName"], localized["CFBundleName"], info["CFBundleDisplayName"], info["CFBundleName"]]
                    .compactMap { $0 as? String }
            var names: [String] = []
            for name in candidates where looksLikeAName(name) && !names.contains(name) { names.append(name) }
            guard let name = names.first else { return nil }
            return Launchable(id: path, name: name, aliases: Array(names.dropFirst()), kind: .settingsPane, url: url)
        }
    }

    static func sidebarTitles(_ value: Any?) -> [String] {
        if let dict = value as? [String: Any] {
            return dict.keys.sorted().flatMap { key in
                key == "sidebar-name" ? [dict[key] as? String].compactMap { $0 } : sidebarTitles(dict[key])
            }
        }
        if let list = value as? [Any] { return list.flatMap(sidebarTitles) }
        return []
    }

    /// "Wi‑Fi", "Date & Time" and "VPN" are names; "PowerPreferences",
    /// "DisplaysExt" and "CDs & DVDs Settings Extension" are identifiers.
    static func looksLikeAName(_ s: String) -> Bool {
        guard !s.isEmpty, !s.contains("_"), !s.contains("Extension"), !s.hasSuffix("Ext") else { return false }
        let chars = Array(s)
        for i in 1..<chars.count where chars[i].isUppercase && chars[i - 1].isLowercase {
            return false
        }
        return true
    }

    static func app(at path: String, modified: Date?) -> Launchable? {
        let url = URL(fileURLWithPath: path)
        guard let modified,
              let values = try? url.resourceValues(forKeys: [.isApplicationKey, .localizedNameKey]),
              values.isApplication == true
        else { return nil }
        // Reading Info.plist is the slow part of a scan, so it happens once per
        // bundle version.
        let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
        // Helpers with no UI at all, like URL handlers, are not apps to open.
        if info?["LSBackgroundOnly"] as? Bool == true { return nil }
        var name = values.localizedName ?? url.deletingPathExtension().lastPathComponent
        if name.hasSuffix(".app") { name.removeLast(4) }
        var aliases: [String] = []
        for key in ["CFBundleDisplayName", "CFBundleName"] {
            if let other = info?[key] as? String, !other.isEmpty, other != name, !aliases.contains(other) {
                aliases.append(other)
            }
        }
        if let id = info?["CFBundleIdentifier"] as? String, let former = formerNames[id] {
            aliases += former
        }
        return Launchable(id: path, name: name, aliases: aliases, kind: .app, url: url, modified: modified,
                          bundleID: info?["CFBundleIdentifier"] as? String)
    }

    static func modificationDate(_ path: String) -> Date? {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec) + TimeInterval(info.st_mtimespec.tv_nsec) / 1e9)
    }

    static func children(of dir: String) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
        return names.filter { !$0.hasPrefix(".") }.map { dir + "/" + $0 }
    }

    static func bundles(in dir: String) -> [String] {
        children(of: dir).filter { $0.hasSuffix(".app") }
    }

    static func isDirectory(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }
}
