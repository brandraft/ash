import Foundation
import Testing
@testable import AshCore

/// Wall-clock budgets hold on a Mac, not on shared CI machines.
let timingAsserted = ProcessInfo.processInfo.environment["CI"] == nil

@Suite struct URLDetectorTests {
    @Test(arguments: [
        ("github.com", "https://github.com"),
        ("github.com/Brandraft", "https://github.com/Brandraft"),
        ("brandraft.dev", "https://brandraft.dev"),
        ("news.ycombinator.com/item?id=1", "https://news.ycombinator.com/item?id=1"),
        ("https://example.org/a b".replacingOccurrences(of: " b", with: ""), "https://example.org/a"),
        ("http://localhost:3000/x", "http://localhost:3000/x"),
        ("raspberrypi.local", "http://raspberrypi.local"),
        ("foo.local:3000", "http://foo.local:3000"),
        ("foo.localhost", "http://foo.localhost"),
        ("app.localhost:3000", "http://app.localhost:3000"),
        ("nas.INTERNAL/files", "http://nas.INTERNAL/files"),
        ("dev.test", "http://dev.test"),
        ("https://dev.test", "https://dev.test"),
        ("localhost:3000", "http://localhost:3000"),
        ("192.168.1.1", "http://192.168.1.1"),
        ("10.0.0.2:8080/admin", "http://10.0.0.2:8080/admin"),
        ("box.example.ts.net:8080", "https://box.example.ts.net:8080"),
        ("nas:5000", "http://nas:5000"),
        ("docs.rs", "https://docs.rs"),
        ("brew.sh", "https://brew.sh"),
        ("www.example.md", "https://www.example.md"),
        ("example.md/notes", "https://example.md/notes"),
    ])
    func detects(text: String, expected: String) {
        #expect(URLDetector.url(for: text)?.absoluteString == expected)
    }

    @Test(arguments: ["safari", "node.js", "file.txt", "3.14", "1.2.3.4.5", "999.1.1.1", "hello world.com",
                      "javascript://x", "file:///etc", "localhost:abc", "-bad.com", "a..com", "a..local", "-bad.test", "v1.2",
                      "main.py", "README.md", "app.zip", "12:30",
                      // Characters that are numbers but not ASCII digits once crashed Ash.
                      "١.١.١.١", "1.1.1.½", "1.2.3.٣:80", "localhost:٨٠", "nas:½"])
    func rejects(text: String) {
        #expect(URLDetector.url(for: text) == nil)
    }

    @Test func searchEngineEncodesQuery() {
        let url = SearchEngine.google.url(for: "c++ & rust?")
        #expect(url?.absoluteString == "https://www.google.com/search?q=c%2B%2B%20%26%20rust%3F")
    }
}

@Suite struct CalculatorTests {
    static let rates = """
    <gesmes:Envelope><Cube><Cube time="2026-11-06"><Cube currency="USD" rate="1.10"/>
    <Cube currency="GBP" rate="0.85"/></Cube></Cube></gesmes:Envelope>
    """

    @Test func evaluatesThroughAshCore() throws {
        let calc = try #require(Calculator(ratesXML: Self.rates, locale: Locale(identifier: "en_US")))
        #expect(calc.evaluate("2+2") == "4")
        #expect(calc.evaluate("5 km in miles") == "3.10686 mi")
        #expect(calc.evaluate("11 usd to eur") == "€10.00")
        #expect(calc.evaluate("safari") == nil)
        #expect(calc.evaluate("2 +") == nil)
        #expect(calc.evaluate("$11 to eur") == "€10.00")
        #expect(calc.evaluate("100 + 20%") == "120")
        // Rounding noise becomes 0, a tiny true value does not.
        #expect(calc.evaluate("sin(pi)") == "0")
        #expect(calc.evaluate("sin(1e-20)").map { $0 != "0" } == true)
        #expect(calc.evaluate("sin(1000*pi)") == "0")
        #expect(calc.evaluate("sin(1e15)").map { $0.hasPrefix("0.858") } == true)
        #expect(calc.evaluate("tan(1e15)") != nil)
    }

    @Test func evaluationIsFast() throws {
        let calc = try #require(Calculator(ratesXML: Self.rates))
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            for _ in 0..<100 { _ = calc.evaluate("12.5 kg to lb") }
        }
        print("calculator: \(elapsed / 100) per evaluation")
        if timingAsserted { #expect(elapsed / 100 < .milliseconds(2), "\(elapsed / 100) per evaluation") }
    }
}

@Suite struct ResultsTests {
    let index = SearchIndex([Launchable(id: "zoom", name: "zoom.us", kind: .app, url: URL(filePath: "/zoom.app"))])

    func rows(_ text: String) -> [ResultItem] {
        Results.make(for: text, index: index, usage: Usage(), engine: .google, calculate: { $0 == "2+2" ? "4" : nil })
    }

    @Test func calculationComesFirstAndSearchLast() {
        let r = rows("2+2")
        #expect(r.first == .calculation("4"))
        #expect(r.last == .webSearch("2+2", .google))
    }

    @Test func addressBeatsFuzzyAppsButNotAnExactName() {
        #expect(rows("github.com").first == .website(URL(string: "https://github.com")!))
        if case .open(let app) = rows("zoom.us").first { #expect(app.name == "zoom.us") } else { Issue.record("expected zoom.us app first") }
    }

    /// The whole path a keystroke takes, with the real calculator.
    @Test(arguments: [("8*9", "72"), ("8x9", "72"), ("8*9=", "72"), ("2(3+4)", "14"), ("1 000 * 3", "3000")])
    func realCalculatorAnswersFirst(text: String, answer: String) throws {
        let calc = try #require(Calculator(ratesXML: nil))
        let r = Results.make(for: text, index: index, usage: Usage(), engine: .google, calculate: calc.evaluate)
        #expect(r.first == .calculation(answer))
        #expect(r.last == .webSearch(text, .google))
    }

    @Test func contextualResultsWithRemappedKeyboard() {
        let apps = ["Mail", "Maps"].map { Launchable(id: $0, name: $0, kind: .app, url: URL(filePath: "/\($0).app")) }
        let index = SearchIndex(apps)
        let now = Date.now
        var usage = Usage()
        usage.record("Mail", query: "", frontmostBundleID: "writer", now: now)
        usage.record("Maps", query: "", frontmostBundleID: "planner", now: now)
        let layout = KeyboardLayout(mapping: ["ж": "m", "ф": "a"])
        for (context, expected) in [("writer", apps[0]), ("planner", apps[1])] {
            let rows = Results.make(for: "жф", index: index, usage: usage, engine: .google, calculate: { _ in nil },
                                    now: now, frontmostBundleID: context, keyboardLayout: layout)
            #expect(rows.first == .open(expected))
        }
    }

    @Test func keywordPicksWhereToSearch() throws {
        guard case .webSearch(let query, let engine) = rows("gh  ash ui").first else { Issue.record("no keyword row"); return }
        #expect(query == "ash ui" && engine.name == "GitHub")
        #expect(engine.url(for: query)?.absoluteString == "https://github.com/search?q=ash%20ui")
        guard case .webSearch(_, let maps) = rows("Maps lisbon").first else { Issue.record("no keyword row"); return }
        #expect(maps.url(for: "lisbon")?.absoluteString == "maps://?q=lisbon")
        // Without a query, or with an unknown word, the only search is the usual one.
        for text in ["gh", "gh ", "ghx ash", "ash gh"] {
            #expect(rows(text).filter { if case .webSearch = $0 { true } else { false } } == [.webSearch(text.trimmingCharacters(in: .whitespaces), .google)])
        }
    }

    /// An app the whole text names still opens on Return; other text searches.
    @Test func appNamedByTheWholeTextBeatsAKeyword() {
        let apps = ["GitHub Desktop", "YouTube Music", "Wikipedia Reader"].map {
            Launchable(id: $0, name: $0, kind: .app, url: URL(filePath: "/\($0).app"))
        }
        let pane = Launchable(id: "pane:wallet", name: "Wallet & Apple Pay", kind: .settingsPane, url: URL(filePath: "/wallet"))
        func rows(_ text: String) -> [ResultItem] {
            Results.make(for: text, index: SearchIndex(apps + [pane]), usage: Usage(), engine: .google, calculate: { _ in nil })
        }
        #expect(rows("gh desktop").first == .open(apps[0]))
        guard case .webSearch(let query, let engine) = rows("gh desktop").dropFirst().first else { Issue.record("no keyword row"); return }
        #expect(query == "desktop" && engine.name == "GitHub")
        #expect(rows("yt music").first == .open(apps[1]))
        for text in ["gh ash", "yt lofi", "w lisbon", "w apple"] {
            guard case .webSearch = rows(text).first else { Issue.record("\(text) should search first"); continue }
        }
        // No `g`: the last row already searches the default engine.
        #expect(rows("g drive").filter { if case .webSearch = $0 { true } else { false } }.count == 1)
    }

    @Test func neverMoreThanMaxRows() {
        #expect(rows("e").count <= Results.maxRows)
        #expect(rows("").isEmpty)
    }
}

/// These read the real disk, so they describe the Mac running the tests.
@Suite struct CatalogTests {
    @Test func findsSystemAppsWherever_macOS_putsThem() {
        let names = Set(Catalog.apps().map(\.name))
        for name in ["Safari", "Finder", "Terminal", "Calculator", "System Settings", "Activity Monitor", "Keychain Access"] {
            #expect(names.contains(name), "missing \(name)")
        }
    }

    @Test func noDuplicatesAfterResolvingSymlinks() {
        let apps = Catalog.apps()
        #expect(Set(apps.map(\.id)).count == apps.count)
        #expect(apps.filter { $0.name == "Safari" }.count == 1)
    }

    @Test func appsWithTheSameNameAreToldApart() {
        let names = Catalog.apps().map(\.name)
        #expect(Set(names).count == names.count, "\(Dictionary(grouping: names, by: { $0 }).filter { $0.value.count > 1 }.keys)")
    }

    @Test func settingsPanesHaveRealNames() {
        let panes = Catalog.settingsPanes().map(\.name)
        #expect(panes.contains("Bluetooth"))
        #expect(panes.contains { Query($0).compact == Query("wifi").compact })
        #expect(panes.contains("Battery") || panes.contains("Energy"))
        #expect(!panes.contains { $0.hasSuffix("Extension") })
    }

    @Test func onlyXcodeContributesAppsFromInsideItself() {
        let ids = Catalog.apps().map(\.id)
        #expect(!ids.contains { $0.contains("/Finder.app/Contents/") })
        #expect(ids.filter { $0.contains(".app/Contents/") }.allSatisfy { $0.contains("Xcode") })
    }

    @Test func clashingNamesSayWhereEachCopyLives() {
        func app(_ path: String) -> Launchable {
            Launchable(id: path, name: "Chrome", kind: .app, url: URL(fileURLWithPath: path))
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let named = Catalog.disambiguated([app("/Applications/Chrome.app"), app(home + "/Applications/Chrome.app")]).map(\.name)
        #expect(named == ["Chrome (/Applications)", "Chrome (~/Applications)"])
        // Once the copy is gone, the original name comes back.
        #expect(Catalog.disambiguated([app("/Applications/Chrome.app")]).map(\.name) == ["Chrome"])
    }

    @Test func placesListOnlyFoldersThatExist() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        for folder in ["Desktop", "Downloads", "Library/Mobile Documents/com~apple~CloudDocs"] {
            try FileManager.default.createDirectory(at: home.appending(path: folder), withIntermediateDirectories: true)
        }
        try Data().write(to: home.appending(path: "Music"))
        let places = Catalog.places(home: home.path)
        let names = places.map(\.name)
        #expect(names.first == "Home")
        for name in ["Desktop", "Downloads", "Applications", "Utilities", "Library", "iCloud Drive"] {
            #expect(names.contains(name), "missing \(name)")
        }
        #expect(!names.contains("Music") && !names.contains("Documents"))
        #expect(places.allSatisfy { $0.kind == .folder })
        #expect(places.first { $0.name == "iCloud Drive" }?.aliases == ["iCloud"])
    }

    /// A watcher event rescans with the previous scan in hand.
    @Test func rescanIsFast() {
        let first = Catalog.scan()
        let elapsed = ContinuousClock().measure { _ = Catalog.scan(reusing: first) }
        print("catalog: rescan \(elapsed), \(first.count) apps")
        if timingAsserted { #expect(elapsed < .milliseconds(20), "rescan took \(elapsed)") }
    }
}

@Suite struct AddressParsingTests {
    @Test(arguments: ["[::1]:3000", "http://[::1]:8080", "[2001:db8::1]/a", "münchen.de", "bücher.рф"])
    func networkAddress(_ text: String) { #expect(URLDetector.url(for: text) != nil) }

    @Test(arguments: ["[::1", "[::1]bad", "[::1]:65536", "[abc]:80", "http://[::1]:bad", "host:１２", "[::1]:", "1.1.1.½"])
    func malformed(_ text: String) { #expect(URLDetector.url(for: text) == nil) }

    @Test func generatedAddresses() {
        let parts = ["1", "١", "½", "[", "]", "abc", "65536", "0", "", "::", "%", "💻"]
        for a in parts { for b in parts { for c in parts {
            if let url = URLDetector.url(for: a + "." + b + ":" + c) {
                #expect(url.host() != nil)
            }
        } } }
    }
}
