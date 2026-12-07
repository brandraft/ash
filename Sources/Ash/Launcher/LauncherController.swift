import AppKit
import AshCore

@MainActor
final class LauncherController: NSObject, NSTextFieldDelegate, NSWindowDelegate {
    let panel = LauncherPanel()
    let store = LauncherStore()
    private let searchBar = SearchBarView()
    var field: SearchField { searchBar.field }
    /// The field, the separator and the rows.
    private let content = FlippedView(frame: NSRect(x: 0, y: 0, width: Metrics.width, height: Metrics.fieldHeight))
    /// Glass, or a solid fill, holding the content. Only its height changes
    /// as results come and go.
    private var background = NSView()
    private(set) var look = LauncherLook()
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
    var onReveal: ((URL) -> Void)?
    var backgroundView: NSView { background }
    var resultList: ResultListView { list }
    #endif

    override init() {
        super.init()
        content.autoresizingMask = [.width, .height]
        field.delegate = self
        separator.boxType = .separator
        separator.frame = NSRect(x: 0, y: Metrics.fieldHeight, width: Metrics.width, height: 1)
        content.addSubview(searchBar)
        content.addSubview(separator)
        list.onHover = { [weak self] in self?.select($0) }
        list.onClick = { [weak self] in self?.select($0); self?.perform() }
        list.onPress = { [weak self] in self?.select($0); self?.perform() }
        content.addSubview(list)
        // The window is always tall enough for every row and transparent
        // below the background. Only the background changes height as
        // results come and go: resizing a window is a window server round
        // trip per keystroke.
        let size = NSSize(width: Metrics.width, height: Metrics.height(rows: Results.maxRows))
        panel.setContentSize(size)
        panel.contentView = FlippedView(frame: NSRect(origin: .zero, size: size))
        apply(.saved())
        panel.delegate = self
        panel.onCommandReturn = { [weak self] in self?.searchWeb() }
        panel.onReturn = { [weak self] in self?.perform() }
        panel.onReveal = { [weak self] in self?.revealInFinder() }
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

    // MARK: Look

    /// The appearance applies at once. A new style swaps the view behind the
    /// content and is put on screen invisibly, so the next open costs the same.
    func apply(_ look: LauncherLook) {
        panel.appearance = look.theme.appearance
        let isNew = background.superview == nil
        guard isNew || look.style != self.look.style else {
            self.look = look
            return
        }
        self.look = look
        let frame = isNew ? NSRect(x: 0, y: 0, width: Metrics.width, height: Metrics.height(rows: store.results.count)) : background.frame
        background.removeFromSuperview()
        switch look.style {
        case .glass:
            let glass = NSGlassEffectView(frame: frame)
            glass.cornerRadius = Metrics.cornerRadius
            // A light wash of the window color keeps text legible over busy wallpapers.
            glass.tintColor = NSColor.windowBackgroundColor.withAlphaComponent(0.35)
            glass.contentView = content
            background = glass
        case .solid:
            let solid = SolidBackgroundView(frame: frame)
            // The glass lays its content out with constraints; here it follows the frame.
            content.translatesAutoresizingMaskIntoConstraints = true
            content.frame = solid.bounds
            solid.addSubview(content)
            background = solid
        }
        panel.contentView?.addSubview(background)
        shadowDirty = true
        if !isNew { prewarm() }
    }

    // MARK: Showing

    var isShown: Bool { panel.isVisible }

    func toggle() { isShown ? hide() : show() }

    func show() {
        if NSApp.keyWindow !== panel { keysWereInAsh = NSApp.keyWindow != nil }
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
        // If something hid Ash, its windows stay off screen until it unhides.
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

    /// Whether another Ash window had keys when the launcher took them.
    private var keysWereInAsh = false

    func hide() {
        // Keys go back where they were. Left alone, macOS hands them to an
        // Ash panel that is open but behind the app the person was in, even
        // with Ash inactive, or when the person clicked away to another app.
        // Restored rather than cleared: ordering out resigns key, which calls
        // hide() again before macOS picks a window.
        let held = AshPanel.keyHeld
        AshPanel.keyHeld = held || !keysWereInAsh || !panel.isKeyWindow
        panel.orderOut(nil)
        AshPanel.keyHeld = held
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

    func perform() {
        guard store.results.indices.contains(store.selected) else { return }
        open(store.results[store.selected])
    }

    /// ⌘R, as in Spotlight and Finder: the selected app or folder, selected
    /// in a Finder window. Any other row beeps and Ash stays open.
    func revealInFinder() {
        guard store.results.indices.contains(store.selected), let url = Self.fileURL(store.results[store.selected]) else {
            return NSSound.beep()
        }
        store.recordUsage(for: store.results[store.selected])
        hide()
        #if ASH_DEV
        if let onReveal {
            onReveal(url)
            return
        }
        #endif
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// The file behind a row: the bundle of an app, or the folder itself.
    /// Apps are kept by their real path, so one linked into Applications,
    /// like Safari, is shown by its link there.
    static func fileURL(_ item: ResultItem) -> URL? {
        guard case .open(let launchable) = item else { return nil }
        switch launchable.kind {
        case .app:
            let link = "/Applications/" + launchable.url.lastPathComponent
            let resolved = { (path: String) in (path as NSString).resolvingSymlinksInPath }
            return resolved(link) == resolved(launchable.url.path) ? URL(filePath: link) : launchable.url
        case .folder: return launchable.url
        case .settingsPane, .command: return nil
        }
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
        if background.frame.height != height {
            background.frame = NSRect(x: 0, y: 0, width: Metrics.width, height: height)
            if panel.isVisible && panel.alphaValue > 0 {
                shadowDirty = false
                panel.invalidateShadow()
            } else {
                shadowDirty = true
            }
        }
    }
}
