import AppKit
import AshCore
import Testing
@testable import Ash

@MainActor @Suite struct IconAtlasTests {
    let settingsPath = "/System/Applications/System Settings.app"

    func warm(_ atlas: IconAtlas, items: [Launchable], appearance: NSAppearance, style: String = IconAtlas.styleKey()) async {
        await withCheckedContinuation { continuation in
            atlas.warm(items, appearance: appearance, styleKey: style) { continuation.resume() }
        }
    }

    @Test func reusesTilesAndKeepsOldImagesAlive() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let atlas = IconAtlas(directory: folder)
        let appearance = try #require(NSAppearance(named: .aqua))
        let settings = Launchable(id: settingsPath, name: "Settings", kind: .app, url: URL(filePath: settingsPath))
        let pane = Launchable(id: "displays", name: "Displays", kind: .settingsPane, url: URL(filePath: "/Displays"))
        let url = folder.appending(path: "icons-aqua-\(IconAtlas.styleKey()).atlas")
        await warm(atlas, items: [settings, pane], appearance: appearance)
        let original = try #require(atlas.icon(for: settings))
        #expect(atlas.icon(for: pane) === original)
        #expect(original.width == 64 && original.height == 64 && original.bytesPerRow == 256)
        let attributes = try url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        #expect(attributes.fileSize == 2 * 16_384)
        await warm(atlas, items: [settings, pane], appearance: appearance)
        #expect(try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate == attributes.contentModificationDate)
        // Fewer items reuse the file: the launch index has no folders yet,
        // and the scan that follows adds them back.
        let other = Launchable(id: "/System/Applications/Music.app", name: "Music", kind: .app, url: URL(filePath: "/System/Applications/Music.app"))
        await warm(atlas, items: [settings, other], appearance: appearance)
        let both = try url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        #expect(both.fileSize == 3 * 16_384)
        await warm(atlas, items: [settings], appearance: appearance)
        #expect(atlas.icon(for: settings) != nil)
        await warm(atlas, items: [other], appearance: appearance)
        #expect(try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate == both.contentModificationDate)
        #expect(atlas.icon(for: settings) == nil)
        #expect(atlas.icon(for: other) != nil)
        let oldPixels = try #require(original.dataProvider?.data)
        #expect(CFDataGetLength(oldPixels) == 16_384)
        #expect((oldPixels as Data).contains { $0 != 0 })
    }

    @Test func changingSystemBuildOrIconStyleReplacesTheAtlas() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data().write(to: folder.appending(path: "icons-aqua.atlas"))
        let atlas = IconAtlas(directory: folder)
        let app = Launchable(id: settingsPath, name: "Settings", kind: .app, url: URL(filePath: settingsPath))
        let appearance = try #require(NSAppearance(named: .aqua))
        var keys: Set<String> = []
        for (build, theme, tint) in [("A", "Default", 0), ("B", "Default", 0), ("B", "Dark", 0),
                                    ("B", "Clear", 0), ("B", "Tinted", 1), ("B", "Tinted", 2)] {
            let style = IconAtlas.styleKey(build: build, defaults: ["AppleIconAppearanceTheme": theme, "AppleIconAppearanceTintColor": tint])
            #expect(keys.insert(style).inserted)
            await warm(atlas, items: [app], appearance: appearance, style: style)
            #expect(atlas.icon(for: app) != nil)
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["icons-aqua-\(style).atlas"])
        }
    }

    @Test func rendersWhenAtlasCannotBeWritten() async throws {
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try Data().write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let atlas = IconAtlas(directory: file)
        let appearance = try #require(NSAppearance(named: .darkAqua))
        let app = Launchable(id: settingsPath, name: "Settings", kind: .app, url: URL(filePath: settingsPath))
        await warm(atlas, items: [app], appearance: appearance)
        #expect(atlas.icon(for: app)?.width == 64)
    }
}
