import SwiftUI

struct PermissionStatusRow: View {
    let label: String
    let required: Bool
    let status: PermissionManager.Status
    let pane: PermissionManager.PrivacyPane
    let request: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
            statusBadge
            Spacer()
            Text(required ? "Required" : "Optional")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Request", action: request)
                .controlSize(.small)
                .disabled(status == .granted)
            Button("Open Setting") {
                PermissionManager.shared.openPrivacySettings(pane)
            }
            .controlSize(.small)
        }
    }

    @ViewBuilder private var statusBadge: some View {
        switch status {
        case .granted:
            Label("Granted", systemImage: "checkmark.circle.fill")
                .labelStyle(.titleAndIcon)
                .font(.caption)
                .foregroundStyle(.green)
        case .denied:
            Label("Denied", systemImage: "xmark.circle.fill")
                .labelStyle(.titleAndIcon)
                .font(.caption)
                .foregroundStyle(.red)
        case .notDetermined, .unknown:
            Label("Pending", systemImage: "questionmark.circle")
                .labelStyle(.titleAndIcon)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
