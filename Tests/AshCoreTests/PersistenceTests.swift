import AshCore
import Foundation
import Testing

@Suite struct PersistenceTests {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func usageRecoversPreviousSnapshot() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "usage.json")
        let file = UsageFile(url: url)
        let now = Date.now
        var usage = Usage()
        usage.record("one", query: "Note", frontmostBundleID: "editor", now: now)
        #expect(usage.picked("one", for: "not", now: now) == 0.6)
        #expect(usage.picked("one", for: "no", now: now) == 0.35)
        #expect(usage.picked("one", for: "n", now: now) == 0.2)
        #expect(usage.transitionScore(from: "editor", to: "one", now: now) == 1)
        file.save(usage)
        let before = usage
        usage.record("two", query: "note", skippedTopID: "one", now: now)
        #expect(usage.preference("one", key: "note", decay: usage.decay(at: now)) < 0)
        file.save(usage)
        #expect(file.load() == usage)
        try Data("bad".utf8).write(to: url)
        #expect(file.load() == before)
        file.save(usage)
        file.flushNow()
        try Data().write(to: url)
        #expect(file.load() == before)
    }

    @Test func readsLegacyUsage() throws {
        let data = Data(#"{"launches":{"app":{"value":4,"at":0}},"picks":{"q":{"app":{"value":1,"at":0}}}}"#.utf8)
        let usage = try JSONDecoder().decode(Usage.self, from: data)
        let epoch = Date(timeIntervalSinceReferenceDate: 0)
        #expect(usage.frecency("app", now: epoch) == 4)
        #expect(usage.picked("app", for: "Q", now: epoch) == 1)
    }

    @Test func snapshotAndInvalidation() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "catalog.bin")
        let cache = CatalogCache(url: url, build: "A", language: "en")
        let app = Launchable(id: "editor", name: "Éditor", aliases: ["Edit"], searchTerms: ["plain text"],
                             kind: .app, url: URL(filePath: "/Editor.app"), modified: .now, bundleID: "org.editor", infoModified: .now)
        // Folders and commands are listed fresh at launch, never cached.
        let folder = Launchable(id: "/Applications", name: "Applications", kind: .folder, url: URL(filePath: "/Applications"))
        try cache.save([app, folder, SystemCommand.sleep.launchable])
        #expect(cache.load() == [app])
        #expect(CatalogCache(url: url, build: "B", language: "en").load() == nil)
        #expect(CatalogCache(url: url, build: "A", language: "fr").load() == nil)
        let bytes = try Data(contentsOf: url)
        for offset in [bytes.count - 17, bytes.count - 8] {
            for invalid in [Double.nan, .infinity, -.infinity] {
                var corrupt = bytes
                withUnsafeBytes(of: invalid.bitPattern.littleEndian) {
                    corrupt.replaceSubrange(offset..<(offset + 8), with: $0)
                }
                try corrupt.write(to: url)
                #expect(cache.load() == nil)
            }
        }
        for count in [0, 4, 6, bytes.count - 1] {
            try bytes.prefix(count).write(to: url)
            #expect(cache.load() == nil)
        }
    }

    @Test func indexesDepthAndReadsChangedPlist() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = dir.appending(path: "Group/Tools/Editor.app")
        let contents = app.appending(path: "Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist = contents.appending(path: "Info.plist")
        func write(_ flag: Any, stamp: TimeInterval) throws {
            let info: [String: Any] = ["CFBundleIdentifier":"org.example.VSCode", "CFBundlePackageType":"APPL",
                                       "CFBundleName":"Editing Tools", "LSBackgroundOnly":flag]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: plist)
            try FileManager.default.setAttributes([.modificationDate:Date(timeIntervalSince1970: stamp)], ofItemAtPath: plist.path)
        }
        try write(false, stamp: 100)
        let first = Catalog.scan(roots: [dir.path])
        #expect(first.count == 1)
        #expect(first.first?.searchTerms.contains("VSCode") == true)
        #expect(first.first?.aliases.contains("Editing Tools") == true || first.first?.name == "Editing Tools")
        for flag: Any in ["1", "true", "YES", true, NSNumber(value: 1)] {
            try write(flag, stamp: 101)
            #expect(Catalog.scan(roots: [dir.path], reusing: first).isEmpty)
        }
    }
}

@Suite struct CatalogEventTests {
    @MainActor @Test func watcherReportsNewApp() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        var changes = 0
        #expect(!CatalogWatcher.defaultRoots.contains("/System/Library/ExtensionKit/Extensions"))
        let watcher = try #require(CatalogWatcher(roots: [root.path]) { changes += 1 })
        try FileManager.default.createDirectory(at: root.appending(path: "New.app"), withIntermediateDirectories: false)
        for _ in 0..<50 where changes == 0 { try await Task.sleep(for: .milliseconds(100)) }
        withExtendedLifetime(watcher) { #expect(changes > 0) }
    }

    @Test func snapshotLoadBudget() throws {
        let items = Catalog.scan()
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let cache = CatalogCache(url: url)
        try cache.save(items)
        let elapsed = ContinuousClock().measure {
            for _ in 0..<10 { #expect(cache.load()?.count == items.count) }
        } / 10
        print("catalog snapshot: \(elapsed) per load for \(items.count) apps")
        #if !DEBUG
        if timingAsserted { #expect(elapsed < .milliseconds(1)) }
        #endif
    }
}

extension PersistenceTests {
    @Test func paneKeywordsIncludeLocalizedAnchorTerms() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let contents = root.appending(path: "Display.appex/Contents")
        let english = contents.appending(path: "Resources/en.lproj")
        try FileManager.default.createDirectory(at: english, withIntermediateDirectories: true)
        let metadata: [String: Any] = [
            "CFBundleIdentifier": "org.example.display", "CFBundleName": "Displays",
            "CFBundlePackageType": "XPC!", "CFBundleDevelopmentRegion": "en",
            "EXAppExtensionAttributes": [
                "EXExtensionPointIdentifier": "com.apple.Settings.extension.ui",
                "SettingsExtensionAttributes": [
                    "allowsXAppleSystemPreferencesURLScheme": true,
                    "SearchTerms": ["COLOR_TEMP"], "anchors": [["keywords": ["Night Shift"]]]
                ] as [String: Any]
            ] as [String: Any]
        ]
        try PropertyListSerialization.data(fromPropertyList: metadata, format: .xml, options: 0)
            .write(to: contents.appending(path: "Info.plist"))
        try Data(#""COLOR_TEMP" = "Color temperature";"#.utf8).write(to: english.appending(path: "Localizable.strings"))
        let pane = try #require(Catalog.settingsPanes(in: root.path).first)
        #expect(pane.searchTerms.contains("Night Shift"))
        #expect(pane.searchTerms.contains("Color temperature"))
    }
}
