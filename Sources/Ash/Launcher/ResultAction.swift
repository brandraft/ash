import AppKit
import AshCore

/// What Return does to the selected row, chosen by the modifier keys held.
/// ↩ opens, ⌥↩ shows in Finder, ⌃↩ quits a running app, ⌃⌥↩ force quits it.
/// ⌘↩ (search the web) and ⌥⌘C (copy path) are handled as key equivalents.
enum ResultAction: Equatable {
    case open, reveal, copyPath, quit, forceQuit

    init?(returnWith flags: NSEvent.ModifierFlags) {
        switch flags.intersection([.command, .option, .control, .shift]) {
        case []: self = .open
        case [.option]: self = .reveal
        case [.control]: self = .quit
        case [.control, .option]: self = .forceQuit
        default: return nil
        }
    }

    /// The file behind a row, for Show in Finder and Copy Path.
    static func fileURL(_ item: ResultItem) -> URL? {
        guard case .open(let launchable) = item else { return nil }
        switch launchable.kind {
        case .app, .folder: return launchable.url
        default: return nil
        }
    }

    /// Running copies of the app in a row. The copy launched from this
    /// bundle when there is one, otherwise any app with its bundle ID.
    static func running(_ item: ResultItem) -> [NSRunningApplication] {
        guard case .open(let launchable) = item, launchable.kind == .app, let id = launchable.bundleID else { return [] }
        let all = NSRunningApplication.runningApplications(withBundleIdentifier: id)
        let exact = all.filter { $0.bundleURL?.resolvingSymlinksInPath().path == launchable.id }
        return exact.isEmpty ? all : exact
    }

    /// What the selected row says it will do while these modifiers are held,
    /// or nil to keep its usual label.
    static func label(for item: ResultItem, flags: NSEvent.ModifierFlags) -> String? {
        guard let action = ResultAction(returnWith: flags), action != .open else { return nil }
        switch action {
        case .reveal:
            return fileURL(item) == nil ? nil : "Show in Finder  ⌥↩"
        case .quit, .forceQuit:
            guard case .open(let launchable) = item, launchable.kind == .app else { return nil }
            if running(item).isEmpty { return "Not Running" }
            return action == .quit ? "Quit  ⌃↩" : "Force Quit  ⌃⌥↩"
        default:
            return nil
        }
    }
}
