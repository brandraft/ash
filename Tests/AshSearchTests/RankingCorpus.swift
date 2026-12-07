import AshCatalog
@testable import AshSearch
import AshUsage
import Foundation
import Testing

@Suite struct RankingCorpus {
    // Each row has two independently typed queries and its expected first result.
    private let corpus = """
    airp|airport u|AirPort Utility
    archi|archive ut|Archive Utility
    audiom|audio mi|Audio MIDI Setup
    autom|automa|Automator
    bootc|boot camp|Boot Camp Assistant
    calcu|calcula|Calculator
    calend|calenda|Calendar
    camer|camera|Camera
    chatg|chat gp|ChatGPT
    ches|chess|Chess
    clau|claud|Claude
    cloc|clock|Clock
    colors|color sync|ColorSync Utility
    conso|consol|Console
    conta|contac|Contacts
    curs|curso|Cursor
    dict|dictio|Dictionary
    digit|digital co|Digital Color Meter
    disco|discor|Discord
    disku|disk ut|Disk Utility
    docke|docker|Docker
    feedb|feedback as|Feedback Assistant
    figm|figma|Figma
    firefo|firefox|Firefox
    fontb|font bo|Font Book
    freef|freefo|Freeform
    grap|graph|Grapher
    imagec|image ca|Image Capture
    imagep|image pl|Image Playground
    iphonem|iphone mir|iPhone Mirroring
    jour|journ|Journal
    keycha|keychain ac|Keychain Access
    keyno|keynot|Keynote
    linea|linear|Linear
    messa|messag|Messages
    microsofte|microsoft ex|Microsoft Excel
    microsofto|microsoft out|Microsoft Outlook
    microsoftt|microsoft te|Microsoft Teams
    microsoftw|microsoft wo|Microsoft Word
    migra|migration as|Migration Assistant
    notio|notion|Notion
    numbe|number|Numbers
    obsid|obsidi|Obsidian
    passw|passwo|Passwords
    photob|photo bo|Photo Booth
    podc|podcas|Podcasts
    postm|postma|Postman
    previ|previe|Preview
    quickt|quick time|QuickTime Player
    remin|remind|Reminders
    screenc|screensho|Screenshot
    scrip|script ed|Script Editor
    shortc|shortcu|Shortcuts
    simul|simula|Simulator
    stick|sticki|Stickies
    sysinfo|system inf|System Information
    tails|tailsc|Tailscale
    teleg|telegr|Telegram
    texte|text ed|TextEdit
    timem|time ma|Time Machine
    visualst|visual stu|Visual Studio Code
    voicem|voice mem|Voice Memos
    voiceov|voice over|VoiceOver Utility
    weath|weathe|Weather
    whats|whatsa|WhatsApp
    """

    @Test func meanReciprocalRankAndTopOne() {
        let index = fixtureIndex()
        var top = 0, total = 0, reciprocal = 0.0
        for row in corpus.split(separator: "\n") {
            let fields = row.split(separator: "|")
            for query in fields.prefix(2) {
                let results = Ranker.rank(String(query), in: index, usage: Usage())
                if let rank = results.firstIndex(where: { $0.name == fields[2] }) {
                    reciprocal += 1 / Double(rank + 1)
                    if rank == 0 { top += 1 }
                }
                total += 1
            }
        }
        print("ranking corpus: \(top)/\(total) first, MRR \(reciprocal / Double(total))")
        #expect(total >= 100)
        #expect(Double(top) / Double(total) >= 0.97)
        #expect(reciprocal / Double(total) >= 0.98)
    }

    @Test func recoversLayoutAndShortTypos() {
        let index = fixtureIndex(), usage = Usage()
        let layout = KeyboardLayout(mapping: ["е":"t", "у":"e", "к":"r", "ь":"m"])
        #expect(Ranker.rank("еукь", in: index, usage: usage, keyboardLayout: layout).first?.name == "Terminal")
        #expect(KeyboardLayout.qwerty.keyDistance(101, 114) < 0.5)
        #expect(KeyboardLayout.qwerty.keyDistance(97, 112) == 1)
        let qwertz = KeyboardLayout(mapping: ["z": "y", "y": "z"])
        #expect(qwertz.keyDistance(122, 117) < 0.5) // Z next to U on QWERTZ
        #expect(qwertz.keyDistance(121, 117) == 1)
        #expect(KeyboardLayout(mapping: ["a": "a", "z": "z"]).latin.isEmpty)
        #expect(Matcher.match(Query("丁文"), SearchKey("中文输入")) == nil)
        #expect(Matcher.match(Query("中文"), SearchKey("中文输入"))?.tier == .prefix)
        // One character shares UTF-8 bytes with two others; it is not in them.
        #expect(Matcher.match(Query("设"), SearchKey("访达")) == nil)
        #expect(Matcher.match(Query("访"), SearchKey("访达"))?.tier == .prefix)
        #expect(Matcher.match(Query("访达"), SearchKey("访问 达人"))?.tier == .wordChunks)
        #expect(Matcher.match(Query("中入"), SearchKey("中文输入"))?.tier == .subsequence)
        #expect(Matcher.match(Query("文入"), SearchKey("中文输入")) == nil)
        #expect(Matcher.match(Query("cafe"), SearchKey("Café Ünïcode"))?.tier == .prefix)
        #expect(Matcher.match(Query("vslc"), SearchKey("Calc"))?.tier == .typo)
        #expect(Matcher.match(Query("csl"), SearchKey("Calculator"))?.tier == .typo)
        #expect(Matcher.match(Query("lac"), SearchKey("Lca"))?.tier == .typo)
        #expect(Matcher.match(Query("cpl"), SearchKey("Calculator")) == nil)
        #expect(Matcher.match(Query("terj"), SearchKey("Terminal"))?.tier == .typo)
    }

    @Test func termsContextAndCorrectiveFeedback() throws {
        let a = Launchable(id: "a", name: "Notes", kind: .app, url: URL(filePath: "/Notes.app"))
        let b = Launchable(id: "b", name: "Notion", kind: .app, url: URL(filePath: "/Notion.app"))
        let pane = Launchable(id: "p", name: "Displays", searchTerms: ["Night Shift"], kind: .settingsPane, url: URL(filePath: "/Displays"))
        let index = SearchIndex([a,b,pane])
        var usage = Usage()
        #expect(Ranker.rank("night sh", in: index, usage: usage).first?.id == "p")
        usage.record("b", query: "notion", frontmostBundleID: "editor")
        #expect(Ranker.rank("not", in: index, usage: usage, frontmostBundleID: "editor").first?.id == "b")
        for _ in 0..<10 { usage.record("b", query: "no") }
        usage.record("a", query: "no", skippedTopID: "b")
        #expect(Ranker.rank("no", in: index, usage: usage).first?.id == "a")
    }
}
