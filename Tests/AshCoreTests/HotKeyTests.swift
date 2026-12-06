import Foundation
import Testing
@testable import AshCore

@Suite struct HotKeyTests {
    func defaults() -> UserDefaults {
        let name = "ash-tests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    @Test func defaultsToOptionSpaceAndRemembersTheChoice() {
        let d = defaults()
        #expect(HotKey.saved(in: d) == .optionSpace)
        HotKey.commandSpace.save(in: d)
        #expect(HotKey.saved(in: d) == .commandSpace)
        d.set("somethingElse", forKey: "HotKey")
        #expect(HotKey.saved(in: d) == .optionSpace)
    }

    static func spotlight(_ enabled: Any, _ modifiers: Int) -> [String: Any] {
        ["64": ["enabled": enabled, "value": ["parameters": [32, 49, modifiers], "type": "standard"]]]
    }

    @Test func spotlightHoldsCommandSpaceUntilTurnedOff() {
        // Never changed: the preference is absent and Spotlight has ⌘Space.
        #expect(HotKey.commandSpace.isTakenBySpotlight(prefs: nil))
        #expect(HotKey.commandSpace.isTakenBySpotlight(prefs: [:]))
        #expect(!HotKey.optionSpace.isTakenBySpotlight(prefs: nil))
        #expect(HotKey.commandSpace.isTakenBySpotlight(prefs: Self.spotlight(true, 1 << 20)))
        #expect(!HotKey.commandSpace.isTakenBySpotlight(prefs: Self.spotlight(false, 1 << 20)))
        // The preferences file stores 0 and 1; device bits sit beside the modifiers.
        #expect(!HotKey.commandSpace.isTakenBySpotlight(prefs: Self.spotlight(0, 1 << 20)))
        #expect(HotKey.commandSpace.isTakenBySpotlight(prefs: Self.spotlight(1, (1 << 20) | 0x100)))
        // Spotlight moved onto ⌥Space.
        #expect(!HotKey.commandSpace.isTakenBySpotlight(prefs: Self.spotlight(true, 1 << 19)))
        #expect(HotKey.optionSpace.isTakenBySpotlight(prefs: Self.spotlight(true, 1 << 19)))
    }

    @MainActor final class FakeCarbon {
        var refused: Set<String> = []
        var live: [String] = []
        func register(_ key: HotKey) -> String? {
            guard !refused.contains(key.id) else { return nil }
            live.append(key.id)
            return key.id
        }
        func unregister(_ id: String) { live.removeAll { $0 == id } }
    }

    @MainActor @Test func onlyOneShortcutIsEverRegistered() {
        let carbon = FakeCarbon()
        let slot = HotKeySlot(register: carbon.register, unregister: carbon.unregister)
        #expect(slot.activate(.optionSpace))
        #expect(slot.activate(.commandSpace))
        #expect(carbon.live == ["commandSpace"])
        #expect(slot.active == .commandSpace)
        #expect(slot.activate(.commandSpace))
        #expect(carbon.live == ["commandSpace"])
    }

    @MainActor @Test func aFailedChoicePutsThePreviousOneBack() {
        let carbon = FakeCarbon()
        let slot = HotKeySlot(register: carbon.register, unregister: carbon.unregister)
        slot.activate(.optionSpace)
        carbon.refused = ["commandSpace"]
        #expect(!slot.activate(.commandSpace))
        #expect(slot.active == .optionSpace)
        #expect(carbon.live == ["optionSpace"])
    }

    @MainActor @Test func ifNothingCanBeRegisteredNothingClaimsToBe() {
        let carbon = FakeCarbon()
        let slot = HotKeySlot(register: carbon.register, unregister: carbon.unregister)
        slot.activate(.optionSpace)
        carbon.refused = ["commandSpace", "optionSpace"]
        #expect(!slot.activate(.commandSpace))
        #expect(slot.active == nil)
        #expect(carbon.live.isEmpty)
        // Recovers once registration works again.
        carbon.refused = []
        #expect(slot.activate(.optionSpace))
        #expect(slot.active == .optionSpace)
    }
}

@Suite struct InstallationTests {
    @Test(arguments: [
        ("/Applications/Ash.app", true),
        ("/Applications/Utilities/Ash.app", true),
        ("/Users/me/Applications/Ash.app", true),
        ("/Volumes/Ash/Ash.app", false),
        ("/private/var/folders/x/T/AppTranslocation/1234/d/Ash.app", false),
        ("/Users/me/Downloads/Ash.app", false),
        ("/Users/me/code/ash/build/Ash.app", false),
        ("/ApplicationsOld/Ash.app", false),
    ])
    func onlyApplicationsFoldersCount(path: String, installed: Bool) {
        #expect(Installation.isInApplications(URL(fileURLWithPath: path), home: "/Users/me") == installed)
    }
}

extension HotKeyTests {
    @Test func malformedSpotlightParameters() {
        let prefs: [String: Any] = ["64": ["enabled": true, "value": ["parameters": [32, 49]]]]
        #expect(!HotKey.commandSpace.isTakenBySpotlight(prefs: prefs))
    }
}

extension InstallationTests {
    @Test func resolvesDotDotBeforeTestingMembership() {
        let url = URL(filePath: "/Applications/../Library/Tools.app")
        #expect(!Installation.isInApplications(url))
    }
}
