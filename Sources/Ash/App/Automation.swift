import AppKit
import AshCore
import Carbon.HIToolbox
import QuartzCore

#if ASH_DEV
/// Development builds only (`ASH_DEV=1 scripts/bundle.sh`).
/// `Ash --bench <out.json>` measures what a person feels: how long from the
/// hotkey until the panel is drawn, and from a keystroke until its results
/// are drawn, then quits. `Ash --snapshot <dir>` saves pictures of the panel
/// for a few queries.
@MainActor
enum Automation {
    static func runIfRequested(_ app: AppDelegate) {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--bench"), i + 1 < args.count {
            whenReady(app) { bench(app, out: URL(fileURLWithPath: args[i + 1])) }
        } else if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            whenReady(app) { snapshot(app, dir: URL(fileURLWithPath: args[i + 1])) }
        } else if args.contains("--keys") {
            whenReady(app) { keys(app) }
        } else if args.contains("--demo") {
            whenReady(app) { demo(app) }
        }
    }

    /// `Ash --keys` types into the real panel through `NSApp.sendEvent`, the
    /// path hardware key events take inside the app, prints PASS or FAIL per
    /// check and exits with 1 if any failed.
    static func keys(_ app: AppDelegate) {
        let launcher = app.launcher
        var failures = 0
        func press(_ chars: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) async {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: launcher.panel.windowNumber, context: nil, characters: chars,
                                             charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) else { failures += 1; return }
                NSApp.sendEvent(event)
            }
            // One key per run loop turn, as typing is: undo groups close between them.
            try? await Task.sleep(for: .milliseconds(50))
        }
        func check(_ name: String, _ ok: Bool) {
            print("\(ok ? "PASS" : "FAIL") \(name)")
            if !ok { failures += 1 }
        }
        func type(_ text: String) async {
            launcher.field.stringValue = ""
            launcher.refresh()
            for c in text { await press(String(c), 0) }
        }
        Task { @MainActor in
            let board = NSPasteboard.general
            let saved = board.string(forType: .string)
            var announcements = 0
            launcher.onAnnouncement = { announcements += 1 }
            launcher.prewarm(query: "a")
            check("invisible prewarm is silent", announcements == 0)
            launcher.show()

            board.clearContents(); board.setString("github.com", forType: .string)
            await press("v", 9, .command)
            check("visible selection can be announced", announcements > 0)
            launcher.onAnnouncement = nil
            check("⌘V pastes", launcher.field.stringValue == "github.com")
            guard let expectedURL = URL(string: "https://github.com") else { exit(1) }
            check("pasted URL is the top result", launcher.store.results.first == .website(expectedURL))
            await press("a", 0, .command)
            check("⌘A selects all", launcher.field.currentEditor()?.selectedRange == NSRange(location: 0, length: 10))
            board.clearContents()
            await press("c", 8, .command)
            check("⌘C copies", board.string(forType: .string) == "github.com")
            let shadows = launcher.panel.shadowInvalidations
            await press("x", 7, .command)
            check("clearing the last row updates the visible shadow", launcher.panel.shadowInvalidations > shadows)
            let afterClear = launcher.panel.shadowInvalidations
            launcher.refresh()
            check("unchanged height keeps the shadow", launcher.panel.shadowInvalidations == afterClear)
            check("⌘X cuts", launcher.field.stringValue.isEmpty && board.string(forType: .string) == "github.com")
            await press("z", 6, .command)
            check("⌘Z undoes", launcher.field.stringValue == "github.com")
            await press("Z", 6, [.command, .shift])
            check("⌘⇧Z redoes", launcher.field.stringValue.isEmpty)

            launcher.field.stringValue = "2+2"
            launcher.refresh()
            var opened: ResultItem?
            launcher.onOpen = { opened = $0 }
            await press("\r", 36, .command)
            check("⌘↩ searches the web", opened == .webSearch("2+2", .google))
            check("⌘↩ closes the panel", !launcher.isShown)

            launcher.show()
            launcher.field.stringValue = "2+2"
            launcher.refresh()
            opened = nil
            await press("\r", 36)
            check("↩ takes the top result", opened == .calculation("4"))

            launcher.show()
            launcher.field.stringValue = "2+2"
            launcher.refresh()
            opened = nil
            await press("\u{3}", 76, [.command, .numericPad])
            check("⌘ keypad Enter searches the web", opened == .webSearch("2+2", .google))

            // Calculations typed key by key, the way people write them.
            launcher.show()
            for (typed, answer) in [("8*9", "72"), ("8x9", "72"), ("8X9", "72"), ("8 x 9", "72"), ("8*9=", "72"), ("8·9", "72"),
                                    ("8−9", "-1"), ("2(3+4)", "14"), ("1 000 * 3", "3000"), ("10 % 3", "1"), ("20% of 50", "10")] {
                await type(typed)
                check("typing \(typed) shows \(answer)", launcher.store.results.first == .calculation(answer))
            }
            await type("1 2")
            check("1 2 is no calculation", !launcher.store.results.contains { if case .calculation = $0 { true } else { false } })
            await type("8x9")
            opened = nil
            await press("\r", 36)
            check("↩ on 8x9 takes the answer", opened == .calculation("72"))
            check("↩ closes the panel", !launcher.isShown)
            launcher.show()

            // The calculator loads after launch; what was typed before it
            // arrived gets its answer when it does.
            let calculator = launcher.store.calculator
            launcher.store.calculator = nil
            await type("8*9")
            check("without a calculator 8*9 is only a search", launcher.store.results.first == .webSearch("8*9", .google))
            launcher.store.calculator = calculator
            check("8*9 is answered once the calculator arrives", launcher.store.results.first == .calculation("72"))

            // New rates arrive as a new calculator; a row the person picked stays picked.
            await type("c")
            await press("\u{F701}", 125) // ↓
            launcher.store.calculator = calculator
            check("a rates refresh keeps the selection", launcher.store.selected == 1)

            let store = launcher.store
            let index = store.index
            store.index = index
            check("a catalog refresh keeps the selection", store.selected == 1)

            // Use known entries and keep the test pick out of the user's history.
            let originalUsage = store.usage
            let persist = store.onUse
            store.onUse = nil
            store.usage = Usage()
            let apps = ["Sample One", "Sample Two"].map {
                Launchable(id: $0, name: $0, kind: .app, url: URL(filePath: "/\($0).app"))
            }
            store.index = SearchIndex(apps)
            store.frontmostBundleID = "org.example.editor"
            await type("sample")
            await press("\u{F701}", 125)
            guard case .open(let top) = store.results.first,
                  store.selected == 1, case .open(let pick) = store.results[1] else {
                print("FAIL could not select second sample app")
                exit(1)
            }
            var resigned = false
            let observer = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification,
                object: launcher.panel, queue: .main) { _ in MainActor.assumeIsolated { resigned = true } }
            launcher.onOpen = { item in
                check("workspace action runs after dismissal", item == .open(pick) && !launcher.isShown && store.query.isEmpty)
            }
            await press("\r", 36)
            NotificationCenter.default.removeObserver(observer)
            check("opening a result resigns the key panel", resigned)
            check("open records the query", store.usage.picked(pick.id, for: "sample") > 0)
            check("open records the skipped top result", store.usage.preference(top.id, key: "sample", decay: 1) < 0)
            check("open records the frontmost app", store.usage.transitionScore(from: "org.example.editor", to: pick.id) > 0)
            store.index = index
            store.usage = Usage()
            launcher.show()

            // Folders, commands, keywords and the actions on a result, with
            // the real catalog. Hooks stand in for Finder and the commands.
            @MainActor func topItem() -> Launchable? { if case .open(let item) = store.results.first { item } else { nil } }
            var acted: (action: ResultAction, item: ResultItem)?
            launcher.onAction = { acted = ($0, $1) }
            opened = nil
            launcher.onOpen = { opened = $0 }
            @MainActor func flags(_ flags: NSEvent.ModifierFlags) {
                if let event = NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: launcher.panel.windowNumber, context: nil, characters: "",
                                                charactersIgnoringModifiers: "", isARepeat: false, keyCode: 58) {
                    NSApp.sendEvent(event)
                } else { failures += 1 }
            }

            await type("applications")
            check("applications finds the Applications folder", topItem()?.id == "/Applications" && topItem()?.kind == .folder)
            flags(.option)
            check("holding ⌥ tells the list", launcher.resultList.modifiers == .option)
            check("the label says Show in Finder", ResultAction.label(for: store.results[0], flags: .option) == "Show in Finder  ⌥↩")
            flags([])
            check("letting go tells the list", launcher.resultList.modifiers.isEmpty)
            await press("\r", 36, .option)
            if case .open(let item) = acted?.item {
                check("⌥↩ shows the folder in Finder", acted?.action == .reveal && item.id == "/Applications" && !launcher.isShown)
            } else { check("⌥↩ shows the folder in Finder", false) }

            launcher.show()
            await type("applications")
            board.clearContents()
            acted = nil
            await press("c", 8, [.command, .option])
            check("⌥⌘C copies the path", board.string(forType: .string) == "/Applications" && acted?.action == .copyPath && !launcher.isShown)
            launcher.show()
            await type("applications")
            board.clearContents()
            await press("C", 8, [.command, .option, .capsLock])
            check("⌥⌘C works with Caps Lock on", board.string(forType: .string) == "/Applications")
            launcher.show()
            await type("applications")
            acted = nil
            let folderRow = launcher.resultList.convert(NSPoint(x: 40, y: Metrics.rowHeight / 2), to: nil)
            if let click = NSEvent.mouseEvent(with: .leftMouseDown, location: folderRow, modifierFlags: [.option, .shift],
                                              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: launcher.panel.windowNumber,
                                              context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                launcher.resultList.mouseDown(with: click)
            }
            check("⌥⇧-click does what ⌥⇧↩ does: nothing", acted == nil && launcher.isShown)

            launcher.show()
            await type("finder")
            acted = nil
            await press("\r", 36, .control)
            check("⌃↩ quits a running app", acted?.action == .quit && !launcher.isShown)
            if case .open(let item) = acted?.item { check("⌃↩ picks Finder", item.name == "Finder") } else { check("⌃↩ picks Finder", false) }
            launcher.show()
            await type("finder")
            acted = nil
            await press("\r", 36, [.control, .option])
            check("⌃⌥↩ force quits", acted?.action == .forceQuit)
            launcher.show()
            await type("chess")
            acted = nil
            let chessRunning = topItem().map { !ResultAction.running(.open($0)).isEmpty } ?? true
            await press("\r", 36, .control)
            check("⌃↩ on an app that is not running does nothing", chessRunning || (acted == nil && launcher.isShown))
            await press("\r", 36, [.shift, .option, .control])
            check("an unknown combination does nothing", acted == nil && launcher.isShown)

            for letter in "abcdefghijklmnopqrstuvwxyz" {
                await type(String(letter))
                if store.results.contains(where: { if case .open(let item) = $0 { item.isCommand } else { false } }) {
                    check("\(letter) offers no command", false)
                }
            }
            await type("lock")
            check("lock offers Lock Screen", topItem()?.kind == .command(.lockScreen))
            // A command has no ⌥, ⌃ or ⌃⌥ action, and must not run instead.
            for held: NSEvent.ModifierFlags in [.option, .control, [.control, .option]] {
                opened = nil
                acted = nil
                await press("\r", 36, held)
                check("a modified Return on a command does nothing", opened == nil && acted == nil && launcher.isShown)
            }
            // ⌃-click is the Mac's secondary click, not Quit.
            let rowCenter = launcher.resultList.convert(NSPoint(x: 40, y: Metrics.rowHeight / 2), to: nil)
            if let click = NSEvent.mouseEvent(with: .leftMouseDown, location: rowCenter, modifierFlags: .control,
                                              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: launcher.panel.windowNumber,
                                              context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                launcher.resultList.mouseDown(with: click)
            }
            check("⌃-click on a row does nothing", opened == nil && acted == nil && launcher.isShown)
            for held: NSEvent.ModifierFlags in [.command, [.option, .shift]] {
                if let click = NSEvent.mouseEvent(with: .leftMouseDown, location: rowCenter, modifierFlags: held,
                                                  timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: launcher.panel.windowNumber,
                                                  context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                    launcher.resultList.mouseDown(with: click)
                }
                check("a modified click without an action does nothing", opened == nil && acted == nil && launcher.isShown)
            }
            await press("\r", 36)
            check("↩ runs the command", opened == .open(SystemCommand.lockScreen.launchable) && !launcher.isShown)
            launcher.show()
            await type("gh ash")
            if case .webSearch(let query, let engine) = store.results.first {
                check("gh ash searches GitHub", query == "ash" && engine.name == "GitHub")
            } else { check("gh ash searches GitHub", false) }

            // Assistive apps see each row and can press it.
            await type("s")
            let rows = launcher.resultList.accessibilityChildren() ?? []
            check("each row is an accessibility element", rows.count == store.results.count && rows.count > 1)
            check("the selected row is reported", (launcher.resultList.accessibilitySelectedChildren()?.first as AnyObject?) === (rows.first as AnyObject?))
            let second = store.results[1]
            opened = nil
            _ = (rows[1] as? NSAccessibilityElement)?.accessibilityPerformPress()
            check("pressing a row opens it", opened == second && !launcher.isShown)
            launcher.show()
            await type("lock")
            opened = nil
            let stalePress = (rows[1] as? NSAccessibilityElement)?.accessibilityPerformPress()
            check("a row from earlier results presses nothing", stalePress == false && opened == nil && launcher.isShown)
            await type("")
            check("no results, no list element", !launcher.resultList.isAccessibilityElement())

            launcher.onAction = nil
            store.usage = originalUsage
            store.onUse = persist
            launcher.show()

            // Digits from other scripts used to crash the address check.
            await type("١.١.١.١")
            check("Arabic-Indic digits do not crash", launcher.isShown && launcher.store.results.last == .webSearch("١.١.١.١", .google))
            launcher.onOpen = nil

            // An alert hides Ash when it closes; the shortcut must still open it.
            launcher.hide()
            NSApp.activate()
            NSApp.hide(nil)
            try? await Task.sleep(for: .milliseconds(300))
            launcher.show()
            try? await Task.sleep(for: .milliseconds(300))
            check("Ash opens after it was hidden", !NSApp.isHidden && launcher.panel.isVisible && launcher.panel.isKeyWindow)
            launcher.hide()

            // "Open Ash" on the last first-run page closes it and opens Ash.
            app.onboarding.show(page: .setup)
            try? await Task.sleep(for: .milliseconds(500))
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: app.onboarding.window.windowNumber, context: nil, characters: "\r",
                                                charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) { NSApp.sendEvent(event) }
            }
            try? await Task.sleep(for: .milliseconds(300))
            check("Open Ash closes the first-run window and opens Ash",
                  !app.onboarding.window.isVisible && app.onboarding.window.contentViewController == nil && launcher.isShown)
            launcher.hide()

            // One shortcut at a time.
            let originalKey = HotKey.saved()
            app.settings.select(.commandSpace)
            check("choosing ⌘Space makes it the shortcut", app.hotKeys.slot.active == .commandSpace && HotKey.saved() == .commandSpace)
            check("⌥Space is released", carbonCanRegister(.optionSpace))
            check("⌘Space is held", !carbonCanRegister(.commandSpace))
            let menu = NSMenu()
            app.menuBar.menuNeedsUpdate(menu)
            check("the menu shows ⌘Space", menu.items.first?.keyEquivalent == " " && menu.items.first?.keyEquivalentModifierMask == .command)
            launcher.hide()
            HotKeys.simulatePress()
            check("the shortcut opens Ash", launcher.isShown)
            HotKeys.simulatePress()
            check("the shortcut closes Ash", !launcher.isShown)
            app.settings.select(.optionSpace)
            check("back to ⌥Space", app.hotKeys.slot.active == .optionSpace && carbonCanRegister(.commandSpace) && !carbonCanRegister(.optionSpace))
            app.settings.select(originalKey)
            app.settings.window.orderOut(nil)

            if let saved { board.clearContents(); board.setString(saved, forType: .string) }
            print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
            exit(failures == 0 ? 0 : 1)
        }
    }

    /// Whether this process could register `key` right now, which says
    /// whether Ash is holding it. Registers and releases at once.
    static func carbonCanRegister(_ key: HotKey) -> Bool {
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(key.keyCode, key.carbonModifiers, EventHotKeyID(signature: 0x5445_5354, id: 9),
                                         GetApplicationEventTarget(), 0, &ref)
        if let ref { UnregisterEventHotKey(ref) }
        return status == noErr
    }

    /// `Ash --demo`: the scripted part of the screen recording. Types at a
    /// readable pace into the real panel, then walks through Settings.
    static func demo(_ app: AppDelegate) {
        let launcher = app.launcher
        func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        func type(_ text: String) async {
            launcher.field.stringValue = ""
            launcher.refresh()
            for c in text {
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                     windowNumber: launcher.panel.windowNumber, context: nil, characters: String(c),
                                                     charactersIgnoringModifiers: String(c), isARepeat: false, keyCode: 0) { NSApp.sendEvent(event) }
                }
                await pause(0.12)
            }
            await pause(1.4)
        }
        Task { @MainActor in
            let originalKey = HotKey.saved()
            HotKeys.simulatePress()
            await pause(0.8)
            for q in ["8*9", "8x9", "8*9=", "2(3+4)", "1 000 * 3", "10 % 3", "72f to c", "saf"] { await type(q) }
            HotKeys.simulatePress()
            await pause(0.8)
            app.openSettings()
            await pause(2)
            app.settings.select(.commandSpace)
            await pause(3.5)
            app.settings.select(.optionSpace)
            await pause(2)
            app.settings.window.orderOut(nil)
            HotKeys.simulatePress()
            await type("1.1.1.½")
            await pause(1)
            launcher.hide()
            app.settings.select(originalKey)
            NSApp.terminate(nil)
        }
    }

    private static func whenReady(_ app: AppDelegate, _ body: @escaping @MainActor () -> Void) {
        if !app.launcher.store.index.items.isEmpty, app.launcher.store.calculator != nil {
            // Let the icon cache finish warming, as it would before a real first use.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { body() }
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { whenReady(app, body) }
        }
    }

    /// Time until the frame is handed to the window server.
    private static func drawn(_ launcher: LauncherController, _ body: () -> Void) -> Double {
        let start = CACurrentMediaTime()
        body()
        launcher.panel.displayIfNeeded()
        CATransaction.flush()
        return (CACurrentMediaTime() - start) * 1000
    }

    static let queries = ["safari", "terminal", "system settings", "vsc", "activity monitor", "100 usd to eur",
                          "5 km in miles", "github.com/brandraft", "how tall is everest", "wifi", "calc", "xcode"]

    /// Paced like a fast typist (60 ms apart, about 16 keys a second) so each
    /// keystroke is its own run loop turn, as real events are. A tight loop
    /// would measure Core Animation throttling, not Ash.
    static func bench(_ app: AppDelegate, out: URL) {
        let launcher = app.launcher
        Task { @MainActor in
            var show: [Double] = [], keys: [Double] = []
            let start = footprintMB()
            for _ in 0..<40 {
                show.append(drawn(launcher) { launcher.show() })
                try? await Task.sleep(for: .milliseconds(100))
                launcher.hide()
                try? await Task.sleep(for: .milliseconds(100))
            }
            launcher.show()
            for _ in 0..<3 {
                for q in queries {
                    for end in q.indices {
                        keys.append(drawn(launcher) {
                            launcher.field.stringValue = String(q[...end])
                            launcher.refresh()
                        })
                        try? await Task.sleep(for: .milliseconds(60))
                    }
                    launcher.field.stringValue = ""
                    launcher.refresh()
                }
            }
            launcher.hide()
            try? await Task.sleep(for: .seconds(1))
            func summary(_ xs: [Double]) -> [String: Double] {
                let s = xs.sorted()
                guard let max = s.last else { return [:] }
                return ["p50_ms": s[s.count / 2], "p95_ms": s[s.count * 95 / 100], "max_ms": max, "samples": Double(s.count)]
            }
            var report: [String: Any] = [
                "show": summary(show),
                "keystroke": summary(keys),
                "footprint_mb_before": start,
                "footprint_mb_after": footprintMB(),
                "items": launcher.store.index.items.count,
            ]
            report["catalog_restore_ms"] = app.catalogRestoreMS
            do {
                let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
                try data.write(to: out)
            } catch {
                print("Could not write benchmark: \(error)")
                exit(1)
            }
            NSApp.terminate(nil)
        }
    }

    /// Glass shows whatever is behind it, and a window capture has nothing
    /// behind it, so a colorful backdrop goes behind the glass inside the
    /// window first. Each query is captured in dark and light appearance.
    static func snapshot(_ app: AppDelegate, dir: URL) {
        let launcher = app.launcher
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var backdrop: NSView?
        if let root = launcher.panel.contentView {
            let view = NSView(frame: root.bounds)
            backdrop = view
            view.wantsLayer = true
            let gradient = CAGradientLayer()
            gradient.frame = root.bounds
            gradient.startPoint = CGPoint(x: 0, y: 0)
            gradient.endPoint = CGPoint(x: 1, y: 1)
            gradient.colors = [NSColor.systemIndigo, .systemPurple, .systemPink, .systemOrange].map(\.cgColor)
            view.layer?.addSublayer(gradient)
            root.addSubview(view, positioned: .below, relativeTo: nil)
        }
        let queries = [("empty", ""), ("apps", "s"), ("initials", "actmon"), ("calculation", "100 usd to eur"),
                       ("conversion", "72f to c"), ("url", "github.com"), ("settings", "blue"), ("search", "weather in lisbon"),
                       ("star", "8*9"), ("times-x", "8x9"), ("equals", "8*9="), ("thousands", "1 000 * 3"), ("implicit", "2(3+4)"),
                       ("modulo", "10 % 3"), ("arabic-ip", "١.١.١.١"), ("gcd-nan", "gcd(1, NaN)"),
                       ("folder", "applications"), ("reveal", "applications"), ("quit", "finder"), ("command", "lock"),
                       ("keyword", "gh ash"), ("shadow-list", "s"), ("shadow-reopen", "")]
        let held: [String: NSEvent.ModifierFlags] = ["reveal": .option, "quit": .control]
        var remaining = queries.flatMap { q in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)].map { (q.0, q.1, $0.0, $0.1) } }[...]
        func next() {
            guard let (name, query, theme, appearance) = remaining.popFirst() else { return windows() }
            launcher.panel.appearance = NSAppearance(named: appearance)
            // Without the backdrop the window is clear below the glass, so
            // the picture shows the shadow the window server draws.
            backdrop?.isHidden = name.hasPrefix("shadow")
            if name == "shadow-reopen" {
                // A tall list, closed, then opened empty: the shadow must fit the empty panel.
                launcher.show()
                launcher.field.stringValue = "s"
                launcher.refresh()
                launcher.hide()
            }
            launcher.show()
            launcher.field.stringValue = query
            launcher.refresh()
            launcher.resultList.modifiers = held[name] ?? []
            launcher.field.currentEditor()?.selectedRange = NSRange(location: query.utf16.count, length: 0)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                if let image = capture(launcher.panel), let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) {
                    try? png.write(to: dir.appendingPathComponent("\(name)-\(theme).png"))
                } else {
                    print("could not capture \(name)")
                }
                next()
            }
        }
        /// Each onboarding page, then Settings, then the menu bar glyph.
        func windows() {
            launcher.hide()
            let pages: [(String, OnboardingView.Page?)] = OnboardingView.Page.allCases.map { ("onboarding-\($0.rawValue + 1)", $0) }
                + [("preferences", nil)]
            var shots = pages.flatMap { w in
                [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)].map { (w.0, w.1, $0.0, $0.1) }
            }[...]
            func shoot() {
                guard let (name, page, theme, appearance) = shots.popFirst() else { return glyph() }
                let window = page == nil ? app.settings.window : app.onboarding.window
                window.appearance = NSAppearance(named: appearance)
                if let page { app.onboarding.show(page: page) } else { app.settings.show() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    if let image = capture(window), let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) {
                        try? png.write(to: dir.appendingPathComponent("\(name)-\(theme).png"))
                    }
                    window.orderOut(nil)
                    shoot()
                }
            }
            shoot()
        }
        /// The template glyph tinted as the menu bar draws it, at 1x and 2x.
        func glyph() {
            let glyph = MenuBarIcon.image()
            let bounds = NSRect(origin: .zero, size: glyph.size)
            for (theme, ink) in [("dark", NSColor.white), ("light", NSColor.black)] {
                for scale in [1, 2] {
                    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(bounds.width) * scale, pixelsHigh: Int(bounds.height) * scale,
                                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                               bytesPerRow: 0, bitsPerPixel: 0) else { continue }
                    rep.size = bounds.size
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
                    glyph.draw(in: bounds)
                    ink.set()
                    bounds.fill(using: .sourceIn)
                    NSGraphicsContext.restoreGraphicsState()
                    try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("menubar-\(theme)@\(scale)x.png"))
                }
            }
            NSApp.terminate(nil)
        }
        next()
    }

    /// `CGWindowListCreateImage` is gone from the SDK but still answers for a
    /// process's own windows, which need no Screen Recording permission.
    private static func capture(_ window: NSWindow) -> CGImage? {
        typealias Create = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let handle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW),
              let symbol = dlsym(handle, "CGWindowListCreateImage")
        else { return nil }
        defer { dlclose(handle) }
        let create = unsafeBitCast(symbol, to: Create.self)
        // Including just this window; best resolution.
        return create(.null, 1 << 3, UInt32(window.windowNumber), 1 << 3)?.takeRetainedValue()
    }

    static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
    }
}
#endif
