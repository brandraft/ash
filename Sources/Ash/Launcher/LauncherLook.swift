import AppKit

/// How the launcher looks: glass like Spotlight or a solid fill, in the
/// system's appearance or always light or dark. Settings and the first run
/// keep the system's.
struct LauncherLook: Equatable {
    enum Style: String, CaseIterable, Identifiable {
        case glass, solid
        var id: Self { self }
        var title: String {
            switch self {
            case .glass: "Glass"
            case .solid: "Solid"
            }
        }
    }

    enum Theme: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: Self { self }
        var title: String {
            switch self {
            case .system: "System"
            case .light: "Light"
            case .dark: "Dark"
            }
        }
        /// nil follows the system.
        var appearance: NSAppearance? {
            switch self {
            case .system: nil
            case .light: NSAppearance(named: .aqua)
            case .dark: NSAppearance(named: .darkAqua)
            }
        }
    }

    var style = Style.glass
    var theme = Theme.system

    static func saved(_ defaults: UserDefaults = .standard) -> LauncherLook {
        LauncherLook(style: defaults.string(forKey: "LauncherStyle").flatMap(Style.init) ?? .glass,
                     theme: defaults.string(forKey: "LauncherAppearance").flatMap(Theme.init) ?? .system)
    }

    func save(_ defaults: UserDefaults = .standard) {
        defaults.set(style.rawValue, forKey: "LauncherStyle")
        defaults.set(theme.rawValue, forKey: "LauncherAppearance")
    }
}

/// The solid style: the window color, opaque, in the glass's shape.
final class SolidBackgroundView: FlippedView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = Metrics.cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 1
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    /// Called again when the appearance changes, with it current.
    override func updateLayer() {
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
    }
}
