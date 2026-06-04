import SwiftUI

struct SettingsRootView: View {
    @State private var selection: SettingsTab = .general

    var body: some View {
        TabView(selection: $selection) {
            Tab("General", systemImage: "gear", value: .general) {
                GeneralSettings()
            }
            Tab("Hotkeys", systemImage: "keyboard", value: .hotkeys) {
                HotkeySettings()
            }
            Tab("Appearance", systemImage: "paintbrush", value: .appearance) {
                AppearanceSettings()
            }
            Tab("About", systemImage: "info.circle", value: .about) {
                AboutSettings()
            }
        }
        .frame(minWidth: 520, minHeight: 360)
        .padding(20)
    }
}

enum SettingsTab: Hashable { case general, hotkeys, appearance, about }
