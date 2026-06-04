import SwiftUI

struct InspectorPanelView: View {
    @Bindable var state: OverlayState
    let controller: ToolControllerForState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: state.selectedTool.symbolName)
                Text(state.selectedTool.label).font(.headline)
                Spacer()
                Text(unitLabel)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            Divider()
            readout
            Spacer(minLength: 0)
            history
        }
        .padding(12)
        .frame(width: 260)
        .glassCard()
        .allowsHitTesting(true) // allow its own drag handle in a future iteration
    }

    private var unitLabel: String { state.unitSystem.shortLabel }

    @ViewBuilder private var readout: some View {
        let r = controller.controller.lastReadout
        if r.isEmpty {
            Text("Hover or drag to measure.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            if !r.summary.isEmpty {
                Text(r.summary)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
            }
            ForEach(Array(r.fields.enumerated()), id: \.offset) { _, f in
                HStack {
                    Text(f.label)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(f.value)
                        .font(.body.monospacedDigit())
                }
                .font(.caption)
            }
        }
    }

    @ViewBuilder private var history: some View {
        if !state.measurements.isEmpty {
            Divider()
            Text("History (\(state.measurements.count))")
                .font(.caption.weight(.semibold))
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(state.measurements) { m in
                        Text(m.label)
                            .font(.caption2.monospaced())
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxHeight: 100)
        }
    }
}
