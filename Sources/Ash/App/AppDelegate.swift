import AppKit
import AshCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let launcher = LauncherController()
    private let usageFile = UsageFile(url: URL.applicationSupportDirectory.appending(path: "Ash/usage.json"))
    private let rates = ExchangeRates(cache: URL.cachesDirectory.appending(path: "Ash/eurofxref-daily.xml"))
    private let cache = CatalogCache()
    private var rawCatalog: [Launchable] = []
    private var watcher: CatalogWatcher?
    private var scanning = false
    private var pendingRescan = false
    private var checkingRates = false
    private(set) lazy var settings = SettingsWindow(hotKeys: hotKeys) { [weak self] in self?.launcher.show() }
    private(set) lazy var hotKeys = HotKeys { [weak self] in self?.launcher.toggle() }
    private(set) lazy var menuBar = MenuBarController(
        hotKeys: hotKeys, showLauncher: { [weak self] in self?.launcher.show() },
        showSettings: { [weak self] in self?.openSettings() }, hideLauncher: { [weak self] in self?.launcher.hide() })

    #if ASH_DEV
    private(set) var catalogRestoreMS: Double?
    let automated = ["--bench", "--snapshot", "--keys", "--demo"].contains { CommandLine.arguments.contains($0) }
    #else
    let automated = false
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        if !automated { quitOtherCopies() }
        let registered = hotKeys.slot.activate(HotKey.saved())
        let store = launcher.store
        store.usage = usageFile.load()
        store.onUse = { [usageFile] in usageFile.save($0) }
        if let custom = UserDefaults.standard.string(forKey: "SearchEngineURL"), custom.contains("%s") {
            store.engine = SearchEngine(name: UserDefaults.standard.string(forKey: "SearchEngineName") ?? "the web", template: custom)
        }
        keyboardChanged()
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardChanged),
            name: NSTextInputContext.keyboardSelectionDidChangeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(didWake),
            name: NSWorkspace.didWakeNotification, object: nil)

        #if ASH_DEV
        let restoreStart = CACurrentMediaTime()
        #endif
        if let cached = cache.load() {
            rawCatalog = cached
            store.index = Self.index(cached)
            #if ASH_DEV
            catalogRestoreMS = (CACurrentMediaTime() - restoreStart) * 1000
            #endif
        }
        watcher = CatalogWatcher { [weak self] in self?.scanCatalog() }
        scanCatalog()
        checkRates(loadCached: true)
        launcher.onShow = { [weak self] in
            guard let self else { return }
            if self.watcher == nil { self.scanCatalog() }
            self.checkRates()
        }
        _ = menuBar
        if !automated {
            LoginItem.reconcile()
            let shadowed = hotKeys.slot.active?.isTakenBySpotlight(prefs: HotKey.systemPrefs()) ?? false
            if !UserDefaults.standard.bool(forKey: "Welcomed") {
                if LoginItem.isInstalled { UserDefaults.standard.set(true, forKey: "Welcomed") }
                settings.show(welcome: registered)
            } else if !registered || shadowed {
                openSettings()
            }
        }
        #if ASH_DEV
        Automation.runIfRequested(self)
        #endif
    }

    func applicationWillTerminate(_ notification: Notification) { usageFile.flushNow() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    func openSettings() {
        launcher.hide()
        settings.show(welcome: false)
    }

    private func quitOtherCopies() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { $0 != .current }
        for other in others { other.terminate() }
        let deadline = ContinuousClock.now + .milliseconds(500)
        while !others.allSatisfy(\.isTerminated), ContinuousClock.now < deadline {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.01))
        }
    }

    @objc private func keyboardChanged() { launcher.store.keyboardLayout = .current }

    @objc private func didWake() {
        scanCatalog()
        checkRates()
    }

    private nonisolated static func index(_ raw: [Launchable]) -> SearchIndex {
        SearchIndex(Catalog.disambiguated(raw.filter { $0.kind == .app }) + raw.filter { $0.kind == .settingsPane })
    }

    private func scanCatalog() {
        guard !scanning else { pendingRescan = true; return }
        scanning = true
        let previous = rawCatalog
        Task.detached(priority: .utility) { [cache] in
            let knownPanes = previous.filter { $0.kind == .settingsPane }
            let panes = knownPanes.isEmpty ? Catalog.settingsPanes() : knownPanes
            let raw = Catalog.scan(reusing: previous) + panes
            let index: SearchIndex?
            if raw != previous {
                try? cache.save(raw)
                index = Self.index(raw)
            } else {
                index = nil
            }
            await MainActor.run {
                if let index {
                    self.rawCatalog = raw
                    self.launcher.store.index = index
                }
                self.scanning = false
                if self.pendingRescan {
                    self.pendingRescan = false
                    self.scanCatalog()
                }
            }
        }
    }

    private func checkRates(loadCached: Bool = false) {
        guard !checkingRates else { return }
        checkingRates = true
        Task.detached(priority: .utility) { [rates] in
            if loadCached {
                let calculator = Calculator(ratesXML: rates.cached(), useFallbackRates: true)
                await MainActor.run { self.launcher.store.calculator = calculator }
            }
            if rates.isStale(), let xml = await rates.refresh() {
                let calculator = Calculator(ratesXML: xml, useFallbackRates: true)
                await MainActor.run { self.launcher.store.calculator = calculator }
            }
            await MainActor.run { self.checkingRates = false }
        }
    }
}
