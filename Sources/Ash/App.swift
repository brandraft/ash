import AppKit
import AshCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let launcher = Launcher()
    private var statusItem: NSStatusItem?
    private let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Ash")
    private lazy var usageFile = UsageFile(url: support.appendingPathComponent("usage.json"))
    private lazy var rates = ExchangeRates(cache: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Ash/eurofxref-daily.xml"))
    /// The last scan as the apps name themselves, before clashing names are
    /// told apart, so a rescan can reuse it and a rename never sticks.
    private var scanned: [Launchable] = []
    private var panes: [Launchable] = []
    private var scanning = false
    private var fetchingRates = false
    private(set) lazy var settings = SettingsWindow(hotKeys: hotKeys, onTry: { [weak self] in self?.launcher.show() })
    private(set) lazy var hotKeys = HotKeys { [weak self] in self?.launcher.toggle() }
    /// The self-test and benchmark runs leave the installed Ash alone.
    #if ASH_DEV
    let automated = ["--bench", "--snapshot", "--keys", "--demo"].contains { CommandLine.arguments.contains($0) }
    #else
    let automated = false
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        if !automated { quitOtherCopies() }
        launcher.usage = usageFile.load()
        launcher.onUse = { [usageFile] in usageFile.save($0) }
        launcher.onShow = { [weak self] in self?.refreshInBackground() }
        if let custom = UserDefaults.standard.string(forKey: "SearchEngineURL"), custom.contains("%s") {
            launcher.engine = SearchEngine(name: UserDefaults.standard.string(forKey: "SearchEngineName") ?? "the web", template: custom)
        }

        let registered = hotKeys.slot.activate(HotKey.saved())

        NSApp.mainMenu = mainMenu()
        loadCatalog(includingPanes: true)
        loadCalculator()
        installStatusItem()
        if !automated {
            LoginItem.reconcile()
            let welcomed = "Welcomed"
            // Spotlight can take ⌘Space back, after a macOS update for example;
            // Settings says so rather than Ash silently not opening.
            let shadowed = hotKeys.slot.active?.isTakenBySpotlight(prefs: HotKey.systemPrefs()) ?? false
            if !UserDefaults.standard.bool(forKey: welcomed) {
                // Opened from the disk image, the welcome says to move Ash to
                // Applications, so the copy there still gets its own welcome.
                if LoginItem.isInstalled { UserDefaults.standard.set(true, forKey: welcomed) }
                settings.show(welcome: registered)
            } else if !registered || shadowed {
                settings.show(welcome: false)
            }
        }
        #if ASH_DEV
        Automation.runIfRequested(self)
        #endif
    }

    func applicationWillTerminate(_ notification: Notification) { usageFile.flushNow() }

    /// Opening Ash.app again, from Finder or Launchpad, shows Settings: the
    /// menu bar item can be hidden, for example behind a MacBook's notch.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    /// Two copies would both answer the shortcut and two panels would
    /// toggle. The newest copy is the one just opened, often an update, so
    /// it stays and the others quit.
    private func quitOtherCopies() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        for other in NSRunningApplication.runningApplications(withBundleIdentifier: id) where other != .current {
            other.terminate()
        }
    }


    // MARK: Background work, only ever started by the user opening Ash

    /// Re-reads the app folders each time Ash opens. Unchanged bundles are
    /// reused, so this is a directory listing plus a stat per app, and the
    /// result replaces the index only if something actually changed.
    func refreshInBackground() {
        loadCatalog(includingPanes: false)
        if rates.isStale() { fetchRates() }
    }

    func loadCatalog(includingPanes: Bool) {
        guard !scanning else { return }
        scanning = true
        let previous = scanned
        let knownPanes = panes
        DispatchQueue.global(qos: .userInitiated).async {
            let scanned = Catalog.scan(reusing: previous)
            let panes = includingPanes ? Catalog.settingsPanes() : knownPanes
            DispatchQueue.main.async {
                self.scanning = false
                self.scanned = scanned
                self.panes = panes
                let items = Catalog.disambiguated(scanned) + panes
                if items != self.launcher.index.items { self.launcher.index = SearchIndex(items) }
            }
        }
    }

    func loadCalculator() {
        let cached = rates.cached()
        DispatchQueue.global(qos: .userInitiated).async {
            let calculator = Calculator(ratesXML: cached)
            // Rates fetched meanwhile are newer than the cache: keep those.
            DispatchQueue.main.async { if self.launcher.calculator == nil { self.launcher.calculator = calculator } }
        }
        if cached == nil || rates.isStale() { fetchRates() }
    }

    func fetchRates() {
        guard !fetchingRates else { return }
        fetchingRates = true
        let rates = rates
        Task.detached(priority: .utility) {
            let xml = await rates.refresh()
            let calculator = xml.flatMap { Calculator(ratesXML: $0) }
            await MainActor.run {
                self.fetchingRates = false
                if let calculator { self.launcher.calculator = calculator }
            }
        }
    }

    // MARK: Menu bar

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = MenuBarIcon.image()
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let open = NSMenuItem(title: "Open Ash", action: #selector(openLauncher), keyEquivalent: "")
        if let key = hotKeys.slot.active {
            open.keyEquivalent = " "
            open.keyEquivalentModifierMask = key.menuModifiers
        }
        open.target = self
        menu.addItem(open)
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let about = NSMenuItem(title: "About Ash", action: #selector(openAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Ash", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    @objc private func openLauncher() { launcher.show() }

    @objc func openSettings() {
        launcher.hide()
        settings.show(welcome: false)
    }

    /// Version, build and the licenses of everything compiled in (Credits.rtf).
    @objc private func openAbout() {
        launcher.hide()
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    /// An accessory app never shows its menu bar, but key equivalents still
    /// go through it: without Edit, ⌘V, ⌘C, ⌘X, ⌘A and ⌘Z do nothing in the
    /// search field, and ⌘, opens Settings from the panel.
    private func mainMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        let items: [(String, Selector, String, NSEvent.ModifierFlags)] = [
            ("Undo", Selector(("undo:")), "z", .command),
            // A shifted key equivalent is written as the shifted character.
            ("Redo", Selector(("redo:")), "Z", .command),
            ("Cut", #selector(NSText.cut(_:)), "x", .command),
            ("Copy", #selector(NSText.copy(_:)), "c", .command),
            ("Paste", #selector(NSText.paste(_:)), "v", .command),
            ("Select All", #selector(NSText.selectAll(_:)), "a", .command),
        ]
        for (title, action, key, modifiers) in items {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            edit.addItem(item)
        }
        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        editItem.submenu = edit
        let app = NSMenu(title: "Ash")
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        app.addItem(settings)
        let appItem = NSMenuItem(title: "Ash", action: nil, keyEquivalent: "")
        appItem.submenu = app
        let main = NSMenu()
        main.addItem(appItem)
        main.addItem(editItem)
        return main
    }
}
