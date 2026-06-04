import SwiftUI

struct GeneralSettings: View {
    @State private var snapEnabled = OverlayState.shared.snapEnabled
    @State private var snapTolerance = Double(SnapEngine.shared.tolerance)
    @State private var opacity = OverlayState.shared.opacity
    @State private var units: UnitSystem = OverlayState.shared.unitSystem
    @State private var showEdgeRulers = OverlayState.shared.showEdgeRulers
    @State private var permissions = PermissionManager.shared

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
                PermissionStatusRow(
                    label: "Screen Recording",
                    required: true,
                    status: permissions.screenRecording,
                    pane: .screenRecording,
                    request: { permissions.requestScreenRecording() }
                )
                PermissionStatusRow(
                    label: "Accessibility",
                    required: true,
                    status: permissions.accessibility,
                    pane: .accessibility,
                    request: { permissions.requestAccessibility() }
                )
                PermissionStatusRow(
                    label: "Input Monitoring",
                    required: false,
                    status: permissions.inputMonitoring,
                    pane: .inputMonitoring,
                    request: { permissions.requestInputMonitoring() }
                )
                HStack {
                    Spacer()
                    Button("Re-check") { permissions.refresh() }
                        .controlSize(.small)
                }
            }
        }
        .formStyle(.grouped)
    }
}
