import AshCore
import SwiftUI

/// Labels in one column on the left, controls and their notes on the right.
struct SettingsView: View {
    let model: SettingsModel

    var body: some View {
        Form {
            LabeledContent("Open Ash with") {
                ShortcutPicker(settings: model, alignment: .leading, showsLabel: false)
            }
            // How the launcher looks. Settings keeps the system's appearance.
            Picker("Style", selection: binding(\.style)) {
                ForEach(LauncherLook.Style.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .padding(.top, 12)
            Picker("Appearance", selection: binding(\.theme)) {
                ForEach(LauncherLook.Theme.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .fixedSize()
            LoginToggle(settings: model)
                .padding(.top, 12)
        }
        .formStyle(.columns)
        .padding(24)
        .frame(width: 460, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func binding<Value>(_ path: WritableKeyPath<LauncherLook, Value>) -> Binding<Value> {
        Binding(get: { model.look[keyPath: path] }, set: {
            var look = model.look
            look[keyPath: path] = $0
            model.setLook(look)
        })
    }
}
