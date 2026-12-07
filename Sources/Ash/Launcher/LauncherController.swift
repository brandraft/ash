import AppKit
import AshCore

@MainActor
final class LauncherController: NSObject, NSTextFieldDelegate, NSWindowDelegate {
    let panel = LauncherPanel()
    let store = LauncherStore()
    private let searchBar = SearchBarView()
    var field: SearchField { searchBar.field }
    private let glass = NSGlassEffectView()
    private let separator = NSBox()
    private let list = ResultListView(frame: NSRect(x: Metrics.listPadding, y: Metrics.fieldHeight + 1 + Metrics.listPadding,
                                                    width: Metrics.width - Metrics.listPadding * 2, height: CGFloat(Results.maxRows) * Metrics.rowHeight))
    private let icons = IconAtlas()
    private var iconStyleKey: String?
    private var warmedQuery = false
    private var shadowDirty = false
    var onShow: (() -> Void)?
    #if ASH_DEV
    var onAnnouncement: (() -> Void)?
    var onOpen: ((ResultItem) -> Void)?
    /// Show in Finder, Copy Path, Quit and Force Quit, after the panel hides.
    var onAction: ((ResultAction, ResultItem) -> Void)?
    var resultList: ResultListView { list }
    #endif

    override init() {
        super.init()
        let content = FlippedView(frame: NSRect(x: 0, y: 0, width: Metrics.width, height: Metrics.fieldHeight))
        field.delegate = self
        separator.boxType = .separator
        separator.frame = NSRect(x: 0, y: Metrics.fieldHeight, width: Metrics.width, height: 1)
        content.addSubview(searchBar)
        content.addSubview(separator)
        list.onHover = { [weak self] in self?.select($0) }
        // A click maps like Return: ⇧ alone opens as ⇧↩ does, and anything
        // without an action beeps rather than open (and maybe run) the row.
        list.onClick = { [weak self] index, flags in
            self?.select(index)
            let held = flags.intersection([.command, .option, .control, .shift])
            if let action = ResultAction(returnWith: held == .shift ? [] : held) { self?.perform(action) } else { NSSound.beep() }
        }
        list.onPress = { [weak self] in self?.select($0); self?.perform() }
        content.addSubview(list)
        glass.cornerRadius = Metrics.cornerRadius
        // A light wash of the window color keeps text legible over busy wallpapers.
        glass.tintColor = NSColor.windowBackgroundColor.withAlphaComponent(0.35)
        glass.contentView = content
        // The window is always tall enough for every row and transparent
        // below the glass. Only the glass changes height as results come and
        // go: resizing a window is a window server round trip per keystroke.
        let size = NSSize(width: Metrics.width, height: Metrics.height(rows: Results.maxRows))
        panel.setContentSize(size)
        let root = FlippedView(frame: NSRect(origin: .zero, size: size))
        root.addSubview(glass)
        panel.contentView = root
        panel.delegate = self
        panel.onCommandReturn = { [weak self] in self?.searchWeb() }
        panel.onReturn = { [weak self] in self?.perform($0) }
        panel.onCopyPath = { [weak self] in self?.copyPath() }
        panel.onModifiersChanged = { [weak self] in self?.list.modifiers = $0 }
        store.onIndexChanged = { [weak self] in self?.catalogChanged() }
        store.onResultsChanged = { [weak self] in
            self?.layoutRows()
            self?.announceSelection()
        }
        list.onAppearanceChanged = { [weak self] in self?.warmIcons() }
        layoutRows()
        prewarm()
    }

    private func catalogChanged() {
        list.clearTitleCache()
        warmIcons()
    }

    private func warmIcons(ifStyleChanged: Bool = false) {
        let styleKey = IconAtlas.styleKey()
        if ifStyleChanged && styleKey == iconStyleKey { return }
        iconStyleKey = styleKey
        icons.warm(store.index.items, appearance: list.effectiveAppearance, styleKey: styleKey) { [weak self] in
            guard let self else { return }
            self.list.needsDisplay = true
            if !self.warmedQuery && !self.store.index.items.isEmpty {
                self.warmedQuery = true
                self.prewarm(query: "a")
            }
        }
    }

    /// The first time the glass is put on screen costs tens of milliseconds
    /// (materials, shaders, backing stores). Pay that at launch, invisibly,
    /// instead of on the first ⌥Space.
    /// Runs again with a real query once the apps and their icons are loaded,
    /// so the first rows ever drawn are not drawn on the first keystroke.
    func prewarm(query: String = "") {
        guard !panel.isVisible else { return }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        field.stringValue = query
        refresh()
        panel.displayIfNeeded()
        CATransaction.flush()
        field.stringValue = ""
        refresh()
        panel.orderOut(nil)
        panel.alphaValue = 1
    }

    // MARK: Showing

    var isShown: Bool { panel.isVisible }

    func toggle() { isShown ? hide() : show() }

    func show() {
        let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        store.frontmostBundleID = frontmost == Bundle.main.bundleIdentifier ? nil : frontmost
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let top = visible.maxY - visible.height * 0.22
            let height = Metrics.height(rows: Results.maxRows)
            let origin = NSPoint(x: visible.midX - Metrics.width / 2, y: top - height)
            if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
        }
        // An alert hides Ash afterwards to hand focus back; a hidden app's
        // windows stay off screen until it unhides.
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        panel.makeKeyAndOrderFront(nil)
        if shadowDirty {
            shadowDirty = false
            panel.invalidateShadow()
        }
        panel.makeFirstResponder(field)
        DispatchQueue.main.async { [weak self] in
            self?.warmIcons(ifStyleChanged: true)
            self?.onShow?()
        }
    }

    func hide() {
        panel.orderOut(nil)
        list.modifiers = []
        field.stringValue = ""
        store.reset()
        layoutRows()
    }

    func windowDidResignKey(_ notification: Notification) { hide() }

    // MARK: Typing

    func controlTextDidChange(_ obj: Notification) { refresh() }

    func refresh() { store.search(field.stringValue) }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.insertTab(_:)):
            select(store.selected + 1)
        case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.insertBacktab(_:)):
            select(store.selected - 1)
        case #selector(NSResponder.insertNewline(_:)):
            perform()
        case #selector(NSResponder.cancelOperation(_:)):
            if field.stringValue.isEmpty { hide() } else { field.stringValue = ""; refresh() }
        default:
            return false
        }
        return true
    }

    /// ⌘↩: search the web for exactly what was typed, whatever is selected.
    func searchWeb() {
        if let last = store.results.last { open(last) }
    }

    func select(_ i: Int) {
        let previous = store.selected
        store.select(i)
        guard store.selected != previous else { return }
        list.selected = store.selected
        announceSelection()
    }

    /// Rows are drawn, not views, so VoiceOver hears the selected one.
    private func announceSelection() {
        guard panel.isVisible && panel.alphaValue > 0, store.results.indices.contains(store.selected) else { return }
        #if ASH_DEV
        if let onAnnouncement { onAnnouncement(); return }
        #endif
        guard NSWorkspace.shared.isVoiceOverEnabled else { return }
        NSAccessibility.post(element: field, notification: .announcementRequested, userInfo: [
            .announcement: ResultListView.spoken(store.results[store.selected]), .priority: NSAccessibilityPriorityLevel.medium.rawValue,
        ])
    }

    // MARK: Acting

    func perform(_ action: ResultAction = .open) {
        guard store.results.indices.contains(store.selected) else { return }
        let item = store.results[store.selected]
        switch action {
        case .open:
            open(item)
        // An action a row does not have beeps: it never falls back to opening,
        // which would run a command.
        case .reveal:
            guard let url = ResultAction.fileURL(item) else { return NSSound.beep() }
            store.recordUsage(for: item)
            hide()
            if handledInDevelopment(action, item) { return }
            NSWorkspace.shared.activateFileViewerSelecting([url])
        case .quit, .forceQuit:
            guard case .open(let launchable) = item, launchable.kind == .app else { return NSSound.beep() }
            let running = ResultAction.running(item)
            guard !running.isEmpty else { return NSSound.beep() }
            hide()
            if handledInDevelopment(action, item) { return }
            for app in running { _ = action == .quit ? app.terminate() : app.forceTerminate() }
        case .copyPath:
            copyPath()
        }
    }

    /// ⌥⌘C, as in Finder: the path of an app or folder, or a website's address.
    func copyPath() {
        guard store.results.indices.contains(store.selected) else { return NSSound.beep() }
        let item = store.results[store.selected]
        let text: String
        if let url = ResultAction.fileURL(item) { text = url.path }
        else if case .website(let url) = item { text = url.absoluteString }
        else { return NSSound.beep() }
        hide()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        _ = handledInDevelopment(.copyPath, item)
    }

    private func handledInDevelopment(_ action: ResultAction, _ item: ResultItem) -> Bool {
        #if ASH_DEV
        if let onAction {
            onAction(action, item)
            return true
        }
        #endif
        return false
    }

    private func open(_ item: ResultItem) {
        store.recordUsage(for: item)
        hide()
        #if ASH_DEV
        if let onOpen {
            onOpen(item)
            return
        }
        #endif
        switch item {
        case .calculation(let answer):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(answer, forType: .string)
        case .open(let launchable):
            switch launchable.kind {
            case .app:
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                NSWorkspace.shared.openApplication(at: launchable.url, configuration: config)
            case .command(let command):
                SystemCommands.run(command)
            case .settingsPane, .folder:
                NSWorkspace.shared.open(launchable.url)
            }
        case .website(let url):
            NSWorkspace.shared.open(url)
        case .webSearch(let text, let engine):
            if let url = engine.url(for: text) { NSWorkspace.shared.open(url) }
        }
    }

    // MARK: Layout

    private func layoutRows() {
        list.show(store.results, selected: store.selected, icons: icons)
        separator.isHidden = store.results.isEmpty
        let height = Metrics.height(rows: store.results.count)
        if glass.frame.height != height {
            glass.frame = NSRect(x: 0, y: 0, width: Metrics.width, height: height)
            if panel.isVisible && panel.alphaValue > 0 {
                shadowDirty = false
                panel.invalidateShadow()
            } else {
                shadowDirty = true
            }
        }
    }
}
