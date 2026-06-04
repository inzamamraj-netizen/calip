import SwiftUI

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
