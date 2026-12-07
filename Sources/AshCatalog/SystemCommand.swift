import Foundation

/// Things Ash does itself instead of opening something.
public enum SystemCommand: String, CaseIterable, Sendable {
    case lockScreen, sleep, restart, shutDown, logOut, emptyTrash, toggleDarkMode

    public var name: String {
        switch self {
        case .lockScreen: "Lock Screen"
        case .sleep: "Sleep"
        case .restart: "Restart"
        case .shutDown: "Shut Down"
        case .logOut: "Log Out"
        case .emptyTrash: "Empty Trash"
        case .toggleDarkMode: "Toggle Dark Mode"
        }
    }

    var aliases: [String] {
        switch self {
        case .lockScreen: ["Lock", "Screen Lock"]
        case .sleep: []
        case .restart: ["Reboot"]
        case .shutDown: ["Shutdown", "Power Off", "Turn Off"]
        case .logOut: ["Logout", "Sign Out"]
        case .emptyTrash: ["Empty Bin"]
        case .toggleDarkMode: ["Dark Mode", "Light Mode"]
        }
    }

    public var launchable: Launchable {
        // `ash:` is never handed to the system; the id is what usage remembers.
        Launchable(id: "command:" + rawValue, name: name, aliases: aliases, kind: .command(self),
                   url: URL(string: "ash:" + rawValue) ?? URL(fileURLWithPath: "/"))
    }
}
