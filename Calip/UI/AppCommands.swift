import SwiftUI
import AppKit

@MainActor
struct AppCommands: Commands {
    private let state = OverlayState.shared
    private let history = HistoryStore.shared

    var body: some Commands {
        CommandGroup(replacing: .newItem) { }

        CommandGroup(replacing: .saveItem) {
            Menu("Export") {
                ForEach(Exporter.Format.allCases) { format in
                    Button("Export as \(format.label)…") {
                        do {
                            _ = try Exporter.export(format, measurements: history.items)
                        } catch {
                            NSAlert(error: error).runModal()
                        }
                    }
                    .keyboardShortcut(shortcut(for: format), modifiers: [.command, .shift])
                }
            }
        }

        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { history.undo() }
                .keyboardShortcut("z", modifiers: [.command])
                .disabled(!history.canUndo)
            Button("Redo") { history.redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!history.canRedo)
        }

        CommandMenu("Measure") {
            ForEach(ToolKind.allCases) { kind in
                Button(kind.label) { ToolRegistry.shared.activate(kind) }
                    .keyboardShortcut(KeyEquivalent(kind.shortcut), modifiers: [.command, .option])
            }
            Divider()
            Button(state.snapEnabled ? "Disable Snap" : "Enable Snap") {
                state.snapEnabled.toggle()
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])
        }

        CommandMenu("View") {
            Button("Activate Ruler") {
                ToolRegistry.shared.activate(.ruler)
            }
            .keyboardShortcut("r", modifiers: [.command, .control, .option])

            Button("Toggle Pill") {
                NotificationCenter.default.post(name: .pmpTogglePill, object: nil)
            }
            .keyboardShortcut("p", modifiers: [.command, .control, .option])

            Button(state.isOverlayVisible ? "Hide Overlay" : "Show Overlay") {
                NotificationCenter.default.post(name: .pmpToggleOverlay, object: nil)
            }
            .keyboardShortcut("t", modifiers: [.command, .control, .option])
        }
    }

    private func shortcut(for format: Exporter.Format) -> KeyEquivalent {
        switch format {
        case .png:  return "p"
        case .pdf:  return "d"
        case .svg:  return "s"
        case .json: return "j"
        case .csv:  return "c"
        }
    }
}
