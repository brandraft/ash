import AppKit
import AshCore

// `Ash --list` prints every app, settings pane and folder Ash can open: kind, name, path.
if CommandLine.arguments.contains("--list") {
    for item in Catalog.apps() + Catalog.settingsPanes() + Catalog.places() {
        let kind = switch item.kind { case .app: "app"; case .settingsPane: "pane"; case .folder: "folder"; case .command: "command" }
        print("\(kind)\t\(item.name)\t\(item.id)")
    }
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
