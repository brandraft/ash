import Foundation
import Testing
import AshCatalog
@testable import AshUsage
@testable import AshSearch

let timingAsserted = ProcessInfo.processInfo.environment["CI"] == nil

/// Names from a real Mac: the macOS 26 system apps plus common third-party apps
/// and settings panes. The point is to rank against realistic neighbors.
let appNames = """
1Password, Activity Monitor, AirPort Utility, App Store, Apps, Arc, Archive Utility, Audio MIDI Setup,
Automator, Bluetooth File Exchange, Books, Boot Camp Assistant, Calculator, Calendar, Camera, ChatGPT,
Chess, Claude, Clock, ColorSync Utility, Console, Contacts, Cursor, Dictionary, Digital Color Meter,
Discord, Disk Utility, Docker, FaceTime, Feedback Assistant, Figma, Find My, Finder, Firefox, Font Book,
Freeform, Games, Ghostty, Google Chrome, Grapher, Home, Image Capture, Image Playground, iPhone Mirroring,
iTerm, Journal, Keychain Access, Keynote, Linear, Mail, Maps, Messages, Microsoft Excel, Microsoft Outlook,
Microsoft Teams, Microsoft Word, Migration Assistant, Music, News, Notes, Notion, Numbers, Obsidian, Pages,
Passwords, Phone, Photo Booth, Photos, Podcasts, Postman, Preview, QuickTime Player, Reminders,
Screen Sharing, Screenshot, Script Editor, Shortcuts, Simulator, Siri, Slack, Spotify, Stickies, Stocks,
System Information, System Settings, Tailscale, Telegram, Terminal, TextEdit, Time Machine, Tips, TV,
Visual Studio Code, Voice Memos, VoiceOver Utility, Weather, WhatsApp, Xcode, Zed, zoom.us
"""

let paneNames = "Wi-Fi, Bluetooth, Network, Displays, Keyboard, Sound, Battery, Spotlight, Wallpaper, Desktop & Dock, Date & Time, Privacy & Security, Lock Screen"

func fixtureIndex() -> SearchIndex {
    func split(_ s: String) -> [String] {
        s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
    var items = split(appNames).map { name in
        Launchable(id: "/Applications/\(name).app", name: name,
                   aliases: name == "System Settings" ? ["System Preferences", "Preferences", "Settings"] : [],
                   kind: .app, url: URL(fileURLWithPath: "/Applications/\(name).app"))
    }
    items += split(paneNames).map { name in
        Launchable(id: "pane:\(name)", name: name, kind: .settingsPane, url: URL(string: "x-apple.systempreferences:\(name)")!)
    }
    items += split(folderNames).map { name in
        Launchable(id: "/Users/me/\(name)", name: name, kind: .folder, url: URL(fileURLWithPath: "/Users/me/\(name)"))
    }
    items += SystemCommand.allCases.map(\.launchable)
    return SearchIndex(items)
}

/// The folders `Catalog.places` lists, as a Mac in English names them.
let folderNames = "Home, Desktop, Documents, Downloads, Applications, Utilities, Library, Movies, Music, Pictures, Public, iCloud Drive"

/// What a person types → what they expect on top, with no usage history.
let expectations: [(String, String)] = [
    // Prefixes and exact names
    ("saf", "Safari"), ("term", "Terminal"), ("calc", "Calculator"), ("mail", "Mail"), ("tv", "TV"),
    ("photos", "Photos"), ("notes", "Notes"), ("not", "Notes"), ("xc", "Xcode"), ("finder", "Finder"),
    ("slack", "Slack"), ("zoom", "zoom.us"), ("sim", "Simulator"), ("music", "Music"), ("news", "News"),
    // Words inside names
    ("chrome", "Google Chrome"), ("code", "Visual Studio Code"), ("word", "Microsoft Word"),
    ("excel", "Microsoft Excel"), ("monitor", "Activity Monitor"), ("player", "QuickTime Player"),
    // Initials and word pieces
    ("vsc", "Visual Studio Code"), ("gc", "Google Chrome"), ("du", "Disk Utility"),
    ("actmon", "Activity Monitor"), ("ka", "Keychain Access"), ("qt", "QuickTime Player"),
    ("tm", "Time Machine"), ("fm", "Find My"), ("1p", "1Password"), ("screen sh", "Screen Sharing"),
    ("sysset", "System Settings"), ("ft", "FaceTime"),
    // Former names and settings panes
    ("system preferences", "System Settings"), ("prefs", "System Settings"), ("settings", "System Settings"),
    ("wifi", "Wi-Fi"), ("wi-fi", "Wi-Fi"), ("blue", "Bluetooth"), ("displays", "Displays"), ("battery", "Battery"),
    // Apps beat panes on equal footing
    ("spot", "Spotify"),
    // Typos and missing letters
    ("safri", "Safari"), ("termnal", "Terminal"), ("chorme", "Google Chrome"), ("ntn", "Notion"),
    ("ghosty", "Ghostty"), ("calandar", "Calendar"),
    // Case and accents
    ("SAFARI", "Safari"), ("facetime", "FaceTime"), ("itERM", "iTerm"),
    // Folders
    ("applications", "Applications"), ("downloads", "Downloads"), ("dow", "Downloads"), ("docu", "Documents"),
    ("utilities", "Utilities"), ("icloud", "iCloud Drive"), ("pictures", "Pictures"), ("desktop", "Desktop"),
    // Commands, by name or the word people use
    ("lock", "Lock Screen"), ("lock screen", "Lock Screen"), ("sleep", "Sleep"), ("restart", "Restart"),
    ("reboot", "Restart"), ("shut down", "Shut Down"), ("shutdown", "Shut Down"), ("log out", "Log Out"),
    ("empty trash", "Empty Trash"), ("dark mode", "Toggle Dark Mode"), ("light mode", "Toggle Dark Mode"),
]

@Suite struct RankingTests {
    let index: SearchIndex = {
        var idx = fixtureIndex()
        let safari = Launchable(id: "/Applications/Safari.app", name: "Safari", kind: .app, url: URL(fileURLWithPath: "/Applications/Safari.app"))
        idx = SearchIndex(idx.items + [safari])
        return idx
    }()

    @Test(arguments: expectations)
    func topResult(query: String, expected: String) {
        let top = Ranker.rank(query, in: index, usage: Usage()).first?.name
        #expect(top == expected, "\(query) → \(top ?? "nothing")")
    }

    /// "Music" and "Home" are apps and folders; the app comes first.
    @Test func appsBeatFoldersWithTheSameName() {
        for name in ["music", "home"] {
            let results = Ranker.rank(name, in: index, usage: Usage())
            #expect(results.first?.kind == .app, "\(name) → \(results.first.map { "\($0.kind)" } ?? "nothing")")
            #expect(results.dropFirst().first?.kind == .folder)
        }
    }

    /// The command and the pane share a name; the command comes first.
    @Test func lockScreenCommandBeforeThePane() {
        let kinds = Ranker.rank("lock", in: index, usage: Usage()).prefix(2).map(\.kind)
        #expect(kinds == [.command(.lockScreen), .settingsPane])
    }

    /// Commands act at once, so a stray key or a loose match never offers one.
    @Test func commandsNeedADeliberateQuery() {
        func commands(_ q: String) -> [String] {
            Ranker.rank(q, in: index, usage: Usage(), limit: 50).filter(\.isCommand).map(\.name)
        }
        for letter in "abcdefghijklmnopqrstuvwxyz" { #expect(commands(String(letter)).isEmpty, "\(letter)") }
        for loose in ["slep", "lck", "rstrt", "trsh", "eep", "ock", "sl", "lo", "re", "da"] { #expect(commands(loose).isEmpty, "\(loose)") }
        // Running Sleep once credits every prefix of "sleep"; two letters still never reach it.
        var usage = Usage()
        usage.record("command:sleep", query: "sleep")
        #expect(Ranker.rank("sl", in: index, usage: usage).first?.name == "Slack")
        #expect(Ranker.rank("sle", in: index, usage: usage).first?.name == "Sleep")
    }

    @Test func noisyQueriesDoNotMatchEverything() {
        // A short query should not drag in names that merely contain its letters.
        let results = Ranker.rank("ma", in: index, usage: Usage(), limit: 50).map(\.name)
        #expect(!results.contains("Calendar"))
        #expect(results.first == "Mail" || results.first == "Maps")
    }

    @Test func pickedQueryWinsNextTime() {
        var usage = Usage()
        #expect(Ranker.rank("c", in: index, usage: usage).first?.name != "Visual Studio Code")
        usage.record("/Applications/Visual Studio Code.app", query: "c")
        #expect(Ranker.rank("c", in: index, usage: usage).first?.name == "Visual Studio Code")
        // …but never over an exact name.
        usage.record("/Applications/Visual Studio Code.app", query: "notes")
        #expect(Ranker.rank("notes", in: index, usage: usage).first?.name == "Notes")
    }

    @Test func frequentAppWinsATie() {
        var usage = Usage()
        let now = Date.now
        for _ in 0..<5 { usage.record("/Applications/Calculator.app", query: "x", now: now) }
        #expect(Ranker.rank("cal", in: index, usage: usage, now: now).first?.name == "Calculator")
        #expect(Ranker.rank("cal", in: index, usage: Usage(), now: now).first?.name == "Calendar")
    }

    @Test func usageDecays() {
        var usage = Usage()
        let then = Date(timeIntervalSince1970: 1_000_000)
        usage.record("a", query: "q", now: then)
        #expect(abs(usage.frecency("a", now: then.addingTimeInterval(Usage.halfLife)) - 0.5) < 1e-9)
    }

    @Test func usageStaysBounded() {
        var usage = Usage()
        for i in 0..<5000 { usage.record("item\(i % 1500)", query: "query \(i)") }
        #expect(usage.launches.count <= Usage.maxItems)
        #expect(usage.picks.count <= Usage.maxQueries)
        let size = try! JSONEncoder().encode(usage).count
        #expect(size < 200_000, "usage file is \(size) bytes")
    }

    @Test func rankingIsFast() {
        let big = SearchIndex((0..<5).flatMap { _ in index.items })
        let queries = expectations.map(\.0)
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            for q in queries { _ = Ranker.rank(q, in: big, usage: Usage()) }
        }
        let perQuery = elapsed / queries.count
        print("ranking: \(perQuery) per query over \(big.items.count) items")
        // Debug builds are 10-50x slower; budgets apply to release builds.
        #if !DEBUG
        if timingAsserted { #expect(perQuery < .microseconds(500), "\(perQuery) per query") }
        #endif
    }
}
