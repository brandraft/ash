import AppKit
import AshCore

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let hotKeys: HotKeys
    private let showLauncher: () -> Void
    private let showSettings: () -> Void
    private let hideLauncher: () -> Void

    init(hotKeys: HotKeys, showLauncher: @escaping () -> Void,
         showSettings: @escaping () -> Void, hideLauncher: @escaping () -> Void) {
        self.hotKeys = hotKeys
        self.showLauncher = showLauncher
        self.showSettings = showSettings
        self.hideLauncher = hideLauncher
        super.init()
        item.button?.image = MenuBarIcon.image()
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        NSApp.mainMenu = mainMenu()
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

    @objc private func openLauncher() { showLauncher() }

    @objc func openSettings() {
        showSettings()
    }

    @objc private func openAbout() {
        hideLauncher()
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    /// An accessory app never shows its menu bar, but key equivalents still
    /// go through it: without Edit, ⌘V, ⌘C, ⌘X, ⌘A and ⌘Z do nothing in the
    /// search field, ⌘, opens Settings from the panel, and ⌘W closes Settings.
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
        let file = NSMenu(title: "File")
        file.addItem(NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        let fileItem = NSMenuItem(title: "File", action: nil, keyEquivalent: "")
        fileItem.submenu = file
        let main = NSMenu()
        main.addItem(appItem)
        main.addItem(fileItem)
        main.addItem(editItem)
        return main
    }
}

/// The menu bar glyph: the app icon without its mat, a square plate with the
/// ash key cut out of it. A template image, so macOS tints it.
enum MenuBarIcon {
    static func image() -> NSImage {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: true) { _ in
            let plate = NSBezierPath(rect: NSRect(x: 2, y: 2, width: 12, height: 12))
            plate.append(key(centre: NSPoint(x: 8, y: 8), length: 9.24))
            plate.windingRule = .evenOdd
            NSColor.black.setFill()
            plate.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Ash"
        return image
    }

    /// The ash key, upright, as in icon/Ash.icon: pointed at the bottom, round
    /// at the top. Its half-width at t along it is t^0.75 (1 - t)^0.3, scaled
    /// so the widest point is 0.19 of its length.
    private static func key(centre: NSPoint, length: CGFloat) -> NSBezierPath {
        let a = 0.75, b = 0.3
        let peak = pow(a / (a + b), a) * pow(b / (a + b), b)
        let bottom = centre.y + length / 2
        let points = (0...48).map { i -> (CGFloat, CGFloat) in
            let t = Double(i) / 48
            return (bottom - length * t, length * 0.095 * pow(t, a) * pow(1 - t, b) / peak)
        }
        let path = NSBezierPath()
        path.move(to: NSPoint(x: centre.x, y: bottom))
        for (y, h) in points { path.line(to: NSPoint(x: centre.x + h, y: y)) }
        for (y, h) in points.reversed() { path.line(to: NSPoint(x: centre.x - h, y: y)) }
        path.close()
        return path
    }
}
