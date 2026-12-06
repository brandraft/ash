import AshCore
import SwiftUI

struct WelcomeView: View {
    let active: HotKey?
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                if let icon = NSApp.applicationIconImage {
                    Image(nsImage: icon).resizable().frame(width: 64, height: 64).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ash is ready").font(.headline)
                    if let active {
                        Text("Press \(active.title) anywhere to open Ash.")
                    } else {
                        Text("Choose a shortcut below to open Ash.")
                    }
                }
            }
            Button("Open Ash", action: open).keyboardShortcut(.defaultAction)
        }
    }
}

struct SettingsView: View {
    let model: SettingsModel
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if model.welcome { WelcomeView(active: model.active, open: open) }
            VStack(alignment: .leading, spacing: 6) {
                Picker("Open Ash with", selection: Binding(get: { model.active }, set: { if let key = $0 { model.select(key) } })) {
                    if model.active == nil { Text("Choose a shortcut").tag(nil as HotKey?) }
                    ForEach(HotKey.all) { key in Text(key.title).tag(Optional(key)) }
                }
                .fixedSize()
                if !model.shortcutNote.isEmpty { Text(model.shortcutNote).font(.callout).foregroundStyle(.secondary) }
                if model.spotlight { Button("Open Keyboard Shortcuts…", action: model.openKeyboardShortcuts).controlSize(.small) }
                if model.secureInput {
                    Text("Another app has Secure Keyboard Entry turned on, so shortcuts cannot open Ash right now.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Open Ash at login", isOn: Binding(get: { model.loginEnabled }, set: model.setLogin))
                    .disabled(!model.installed)
                if !model.installed {
                    Text("Move Ash to your Applications folder to open it at login.").font(.callout).foregroundStyle(.secondary)
                } else if model.needsApproval {
                    Text("Allow Ash in System Settings → General → Login Items.").font(.callout).foregroundStyle(.secondary)
                    Button("Open Login Items…", action: model.openLoginItems).controlSize(.small)
                }
            }
        }
        .padding(24)
        .frame(width: 440, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}
