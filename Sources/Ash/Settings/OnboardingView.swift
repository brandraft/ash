import AshCore
import SwiftUI

/// The first-run window: the shortcut and login, then what to type.
struct OnboardingView: View {
    enum Page: Int, CaseIterable { case welcome, type }

    let settings: SettingsModel
    let finish: () -> Void
    @State private var page: Page
    @State private var forward = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(settings: SettingsModel, page: Page = .welcome, finish: @escaping () -> Void) {
        self.settings = settings
        self.finish = finish
        _page = State(initialValue: page)
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                // Scrolls only if notes make a page taller than the window.
                ScrollView {
                    content(page)
                        .padding(.horizontal, 44)
                        .padding(.top, 36)
                        .padding(.bottom, 8)
                }
                .scrollBounceBehavior(.basedOnSize)
                .id(page)
                .transition(transition)
            }
            .clipped()
            footer
        }
        .frame(width: 560, height: 470)
    }

    /// The new page slides in from the side it comes from. The old page only
    /// fades: a leaving view keeps the transition it last drew with, so a
    /// direction on it would be stale after Back.
    private var transition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity), removal: .opacity)
    }

    private func go(_ next: Page) {
        forward = next.rawValue > page.rawValue
        withAnimation(reduceMotion ? .default : .smooth(duration: 0.35)) { page = next }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            HStack(spacing: 7) {
                ForEach(Page.allCases, id: \.self) { p in
                    Circle()
                        .fill(p == page ? AnyShapeStyle(.primary) : AnyShapeStyle(.quaternary))
                        .frame(width: 7, height: 7)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Page \(page.rawValue + 1) of \(Page.allCases.count)")
            Spacer()
            if let previous = Page(rawValue: page.rawValue - 1) {
                Button("Back") { go(previous) }
            }
            if let next = Page(rawValue: page.rawValue + 1) {
                Button("Continue") { go(next) }
                    .keyboardShortcut(.defaultAction)
            } else {
                Button("Open Ash", action: finish)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .controlSize(.large)
        .padding(20)
    }

    @ViewBuilder private func content(_ page: Page) -> some View {
        switch page {
        case .welcome: WelcomePage(settings: settings)
        case .type: TypePage()
        }
    }
}

// MARK: Pages

private struct WelcomePage: View {
    let settings: SettingsModel

    var body: some View {
        VStack(spacing: 14) {
            if let icon = NSApp.applicationIconImage {
                Image(nsImage: icon).resizable().frame(width: 104, height: 104).accessibilityHidden(true)
            }
            Text("Welcome to Ash").font(.largeTitle.weight(.semibold))
            if let active = settings.active {
                HStack(spacing: 6) {
                    Text("Press")
                    KeyCaps(active.title)
                    Text("anywhere to open Ash.")
                }
                .font(.title3)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Press \(active.title) anywhere to open Ash.")
            } else {
                Text("Choose a shortcut to open Ash.").font(.title3)
            }
            ShortcutPicker(settings: settings)
                .padding(.top, 10)
            LoginToggle(settings: settings, alignment: .center)
                .padding(.top, 4)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
}

private struct TypePage: View {
    var body: some View {
        PageLayout(title: "Type what you want", subtitle: "A few letters are enough. Then press Return.") {
            FeatureRow(symbol: "square.grid.2x2", title: "Apps, folders and settings", examples: ["saf", "downloads", "wifi"])
            FeatureRow(symbol: "equal", title: "Math and conversions", examples: ["20% of 50", "5 km to mi", "100 usd to eur"])
            FeatureRow(symbol: "globe", title: "Websites and searches", examples: ["github.com", "gh ash", "yt lofi", "w lisbon"])
            FeatureRow(symbol: "command", title: "Commands", examples: ["lock", "sleep", "dark mode"])
            HStack(spacing: 6) {
                KeyCaps("⌘↩")
                Text("searches the web for what you typed.")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.top, 6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Command-Return searches the web for what you typed.")
        }
    }
}

// MARK: Pieces

private struct PageLayout<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.largeTitle.weight(.semibold))
                Text(subtitle).font(.title3).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 14) { content }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct FeatureRow: View {
    let symbol: String
    let title: String
    let examples: [String]

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                HStack(spacing: 6) {
                    ForEach(examples, id: \.self) { example in
                        Text(example)
                            .font(.callout.monospaced())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(.quinary, in: .rect(cornerRadius: 5))
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), for example \(examples.joined(separator: ", "))")
    }
}

/// "⌥Space" as two keys, "⌘↩" as two.
struct KeyCaps: View {
    let keys: [String]

    init(_ text: String) {
        var keys: [String] = []
        var rest = Substring(text)
        while let first = rest.first, "⌃⌥⇧⌘".contains(first) {
            keys.append(String(first))
            rest = rest.dropFirst()
        }
        if !rest.isEmpty { keys.append(String(rest)) }
        self.keys = keys
    }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(keys.indices, id: \.self) { i in
                Text(keys[i])
                    .font(.callout.weight(.medium))
                    .frame(minWidth: 16)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
            }
        }
    }
}

struct ShortcutPicker: View {
    let settings: SettingsModel
    var alignment = HorizontalAlignment.center

    var body: some View {
        VStack(alignment: alignment, spacing: 6) {
            Picker("Open Ash with", selection: Binding(get: { settings.active }, set: { if let key = $0 { settings.select(key) } })) {
                if settings.active == nil { Text("Choose a shortcut").tag(nil as HotKey?) }
                ForEach(HotKey.all) { key in Text(key.title).tag(Optional(key)) }
            }
            .fixedSize()
            if !settings.shortcutNote.isEmpty {
                Text(settings.shortcutNote).font(.callout).foregroundStyle(.secondary)
            }
            if settings.spotlight { Button("Open Keyboard Shortcuts…", action: settings.openKeyboardShortcuts).controlSize(.small) }
            if settings.secureInput {
                Text("Another app has Secure Keyboard Entry turned on, so shortcuts cannot open Ash right now.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

struct LoginToggle: View {
    let settings: SettingsModel
    var alignment = HorizontalAlignment.leading

    var body: some View {
        VStack(alignment: alignment, spacing: 6) {
            Toggle("Open Ash at login", isOn: Binding(get: { settings.loginEnabled }, set: settings.setLogin))
                .disabled(!settings.installed)
            if !settings.installed {
                Text("Move Ash to your Applications folder to open it at login.").font(.callout).foregroundStyle(.secondary)
            } else if settings.needsApproval {
                Text("Allow Ash in System Settings → General → Login Items.").font(.callout).foregroundStyle(.secondary)
                Button("Open Login Items…", action: settings.openLoginItems).controlSize(.small)
            }
        }
    }
}
