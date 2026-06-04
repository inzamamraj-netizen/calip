import SwiftUI

struct AppearanceSettings: View {
    @State private var mode: Theme.Mode = OverlayState.shared.theme.mode

    var body: some View {
        Form {
            Section("Theme") {
                Picker("Mode", selection: $mode) {
                    ForEach(Theme.Mode.allCases) { m in
                        Text(m.label).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: mode) { _, v in OverlayState.shared.theme.mode = v }
            }
        }
        .formStyle(.grouped)
    }
}
