import AshCore
import SwiftUI

struct SettingsView: View {
    let model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ShortcutPicker(settings: model, alignment: .leading)
            VStack(alignment: .leading, spacing: 10) {
                Text("Commands").font(.headline)
                PermissionRows(settings: model)
            }
            LoginToggle(settings: model)
        }
        .padding(24)
        .frame(width: 460, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}
