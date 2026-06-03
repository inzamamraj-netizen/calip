import SwiftUI

struct ToolPaletteView: View {
    @Bindable var state: OverlayState

    var body: some View {
        HStack(spacing: 6) {
            ForEach(ToolKind.allCases) { kind in
                ToolButton(kind: kind, isSelected: state.selectedTool == kind) {
                    ToolRegistry.shared.activate(kind)
                }
            }
            Divider().frame(height: 18)
            Button(action: { state.snapEnabled.toggle() }) {
                Image(systemName: state.snapEnabled ? "magnet.fill" : "magnet")
                    .imageScale(.medium)
                    .foregroundStyle(state.snapEnabled ? Color.accentColor : Color.secondary)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .help(state.snapEnabled ? "Snap to edges: ON" : "Snap to edges: OFF")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .glassPill()
    }
}

private struct ToolButton: View {
    let kind: ToolKind
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: kind.symbolName)
                .imageScale(.medium)
                .frame(width: 28, height: 28)
                .background(
                    Circle()
                        .fill(isSelected ? Color.accentColor.opacity(0.35) : .clear)
                )
                .overlay(
                    Circle()
                        .strokeBorder(isSelected ? Color.accentColor : Color.white.opacity(0.08), lineWidth: 0.5)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(kind.label)
    }
}
