import AppKit
import AshCore

// `Ash --list` prints every app and settings pane Ash can open: kind, name, path.
if CommandLine.arguments.contains("--list") {
    for item in Catalog.apps() + Catalog.settingsPanes() {
        print("\(item.kind == .app ? "app" : "pane")\t\(item.name)\t\(item.id)")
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
