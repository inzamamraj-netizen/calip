import SwiftUI

struct SettingsRootView: View {
    @State private var selection: SettingsTab = .general

    var body: some View {
        TabView(selection: $selection) {
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gear") }
                .tag(SettingsTab.general)
            HotkeySettings()
                .tabItem { Label("Hotkeys", systemImage: "keyboard") }
                .tag(SettingsTab.hotkeys)
            AppearanceSettings()
                .tabItem { Label("Appearance", systemImage: "paintbrush") }
                .tag(SettingsTab.appearance)
            AboutSettings()
                .tabItem { Label("About", systemImage: "info.circle") }
                .tag(SettingsTab.about)
        }
        .frame(minWidth: 520, minHeight: 360)
        .padding(20)
    }
}

enum SettingsTab: Hashable { case general, hotkeys, appearance, about }

struct GeneralSettings: View {
    @State private var snapEnabled = OverlayState.shared.snapEnabled
    @State private var snapTolerance = Double(SnapEngine.shared.tolerance)
    @State private var opacity = OverlayState.shared.opacity
    @State private var units: UnitSystem = OverlayState.shared.unitSystem
    @State private var showEdgeRulers = OverlayState.shared.showEdgeRulers

    var body: some View {
        Form {
            Section("Interaction") {
                Text("The overlay is **always click-through** (XScope-style). Clicks pass through to apps underneath; the small floating **control pill** is the only interactive element. Toggle **measure mode** (⌃⌥⌘Space) to capture clicks, then drag to measure — or use the **Smart** tool to measure any element just by hovering.")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section("Measurements") {
                Picker("Units", selection: $units) {
                    ForEach(UnitSystem.allCases) { u in
                        Text(u.label).tag(u)
                    }
                }
                .onChange(of: units) { _, v in OverlayState.shared.unitSystem = v }

                Toggle("Snap to edges", isOn: $snapEnabled)
                    .onChange(of: snapEnabled) { _, v in OverlayState.shared.snapEnabled = v }

                LabeledContent("Snap tolerance") {
                    HStack {
                        Slider(value: $snapTolerance, in: 2...30)
                            .onChange(of: snapTolerance) { _, v in SnapEngine.shared.tolerance = CGFloat(v) }
                        Text("\(Int(snapTolerance)) pt")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                }
            }
            Section("Overlay") {
                Toggle("Edge rulers (while measuring)", isOn: $showEdgeRulers)
                    .onChange(of: showEdgeRulers) { _, v in OverlayState.shared.showEdgeRulers = v }
                LabeledContent("Overlay opacity") {
                    HStack {
                        Image(systemName: "circle").foregroundStyle(.secondary)
                        Slider(value: $opacity, in: 0.2...1.0)
                            .onChange(of: opacity) { _, v in OverlayState.shared.opacity = v }
                        Image(systemName: "circle.fill").foregroundStyle(.secondary)
                    }
                }
            }
            Section("Permissions") {
                PermissionStatusRow(label: "Screen Recording", required: true)
                PermissionStatusRow(label: "Accessibility", required: true)
                PermissionStatusRow(label: "Input Monitoring", required: false)
            }
        }
        .formStyle(.grouped)
    }
}

struct HotkeySettings: View {
    var body: some View {
        Form {
            Section("Window") {
                LabeledContent("Toggle Pill", value: "⌃⌥⌘P")
                LabeledContent("Show / Hide Overlay", value: "⌃⌥⌘T")
            }
            Section("Tools") {
                LabeledContent("Smart (hover auto-measure)", value: "S")
                LabeledContent("Activate Ruler", value: "⌃⌥⌘R")
                LabeledContent("Rectangle", value: "⌃⌥⌘2")
                LabeledContent("Circle", value: "⌃⌥⌘3")
                LabeledContent("Distance", value: "⌃⌥⌘4")
                LabeledContent("Angle", value: "⌃⌥⌘5")
                LabeledContent("Magnifier", value: "⌃⌥⌘M")
            }
            Section {
                Text("Custom rebinding arrives in v1.1.")
                    .foregroundStyle(.secondary)
                    .font(.footnote)
            }
        }
        .formStyle(.grouped)
    }
}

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

struct AboutSettings: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Calip").font(.title2.weight(.semibold))
            Text("Version \(Bundle.main.shortVersion) (\(Bundle.main.buildNumber))")
                .foregroundStyle(.secondary)
            Divider()
            Text("System-wide pixel-perfect measurement for macOS.")
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct PermissionStatusRow: View {
    let label: String
    let required: Bool
    var body: some View {
        HStack {
            Text(label)
            Spacer()
            Text(required ? "Required" : "Optional")
                .foregroundStyle(.secondary)
            Button("Open System Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy") {
                    NSWorkspace.shared.open(url)
                }
            }
            .controlSize(.small)
        }
    }
}

extension Bundle {
    var shortVersion: String { object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0" }
    var buildNumber: String { object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0" }
}
