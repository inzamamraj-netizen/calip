import SwiftUI

/// First-run setup assistant. A proper two-pane macOS setup layout: a branded
/// sidebar (app identity + a vertical stepper) on the left, the permission
/// detail and actions on the right, and a bottom action bar with a primary
/// "continue" button. Each permission offers:
///   • **Request** — fires the in-app system prompt.
///   • **Open Setting** — deep-links to the exact Privacy & Security pane.
/// Cards live-update as permissions flip (manager polls at 1.5 Hz).
struct PermissionOnboardingView: View {
    @State private var manager = PermissionManager.shared

    private var steps: [PermissionInfo] {
        [
            PermissionInfo(
                index: 1, icon: "rectangle.dashed", title: "Screen Recording", required: true,
                description: "Powers the magnifier loupe, the color sampler, and on-screen edge detection.",
                status: manager.screenRecording,
                request: { manager.requestScreenRecording() },
                open: { manager.openPrivacySettings(.screenRecording) }
            ),
            PermissionInfo(
                index: 2, icon: "hand.raised", title: "Accessibility", required: true,
                description: "Reads window and UI-element bounds from other apps, and lets Calip capture clicks while in measure mode.",
                status: manager.accessibility,
                request: { manager.requestAccessibility() },
                open: { manager.openPrivacySettings(.accessibility) }
            ),
            PermissionInfo(
                index: 3, icon: "keyboard", title: "Input Monitoring", required: false,
                description: "Optional. Enables global shortcuts like ⌃⌥⌘Space to toggle measure mode from anywhere.",
                status: manager.inputMonitoring,
                request: { manager.requestInputMonitoring() },
                open: { manager.openPrivacySettings(.inputMonitoring) }
            ),
        ]
    }

    private var grantedRequired: Int {
        [manager.screenRecording, manager.accessibility].count(where: { $0 == .granted })
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 232)
            Divider()
            detail
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(LinearGradient(colors: [.accentColor, .accentColor.opacity(0.6)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 50, height: 50)
                        .shadow(color: .accentColor.opacity(0.35), radius: 5, y: 2)
                    Image(systemName: "ruler.fill")
                        .font(.system(size: 23, weight: .semibold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Calip").font(.title2.weight(.bold))
                    Text("Setup").font(.subheadline).foregroundStyle(.secondary)
                }
            }

            Text("Three quick permissions and you're measuring.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider().opacity(0.4)

            VStack(alignment: .leading, spacing: 4) {
                ForEach(steps) { step in
                    StepperRow(step: step)
                }
            }

            Spacer()

            Text("Version \(Bundle.main.shortVersion)")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 20)
        .padding(.top, 40)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            LinearGradient(
                colors: [Color.accentColor.opacity(0.10), Color.accentColor.opacity(0.02)],
                startPoint: .top, endPoint: .bottom
            )
        )
    }

    // MARK: Detail

    private var detail: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Permissions")
                            .font(.title2.weight(.bold))
                        Text("Grant these so Calip can see windows, sample pixels, and respond to shortcuts. **Open Setting** jumps straight to the exact toggle.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 6)

                    ForEach(steps) { step in
                        PermissionCard(step: step)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 34)
                .padding(.bottom, 20)
            }

            Divider()

            // Bottom action bar
            HStack(spacing: 12) {
                ProgressView(value: Double(grantedRequired), total: 2)
                    .frame(width: 110)
                    .tint(grantedRequired == 2 ? .green : .accentColor)
                Text(grantedRequired == 2 ? "All required granted" : "\(grantedRequired) of 2 required")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(grantedRequired == 2 ? .green : .secondary)

                Spacer()

                Button("Re-check") { manager.refresh() }
                Button {
                    NotificationCenter.default.post(name: .calipFinishOnboarding, object: nil)
                } label: {
                    Text("Start Measuring").frame(minWidth: 96)
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(.green)
                // The app opens only once the required permissions are granted.
                .disabled(!manager.allRequiredGranted)
                .help(manager.allRequiredGranted
                      ? "Open Calip"
                      : "Grant Screen Recording and Accessibility to continue")
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
            .background(.regularMaterial)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Model

private struct PermissionInfo: Identifiable {
    let index: Int
    let icon: String
    let title: String
    let required: Bool
    let description: String
    let status: PermissionManager.Status
    let request: () -> Void
    let open: () -> Void
    var id: Int { index }
}

// MARK: - Sidebar stepper row

private struct StepperRow: View {
    let step: PermissionInfo

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(step.status == .granted ? Color.green.opacity(0.18) : Color.accentColor.opacity(0.14))
                    .frame(width: 24, height: 24)
                if step.status == .granted {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.green)
                } else {
                    Text("\(step.index)").font(.caption.weight(.bold)).foregroundStyle(.tint)
                }
            }
            Text(step.title)
                .font(.callout)
                .foregroundStyle(step.status == .granted ? .secondary : .primary)
            Spacer(minLength: 0)
            if !step.required {
                Text("Optional").font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 3)
    }
}

// MARK: - Permission detail card

private struct PermissionCard: View {
    let step: PermissionInfo

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: step.icon)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(step.title).font(.subheadline.weight(.semibold))
                    if !step.required {
                        Text("Optional")
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(.secondary.opacity(0.15), in: Capsule())
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    statusBadge
                }
                Text(step.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button(action: step.request) { Text("Request") }
                        .controlSize(.small)
                        .buttonStyle(.borderedProminent)
                        .disabled(step.status == .granted)
                    Button("Open Setting", action: step.open)
                        .controlSize(.small)
                }
            }
        }
        .padding(13)
        .glassCard(cornerRadius: 12)
    }

    @ViewBuilder private var statusBadge: some View {
        switch step.status {
        case .granted:
            Label("Granted", systemImage: "checkmark.circle.fill")
                .labelStyle(.titleAndIcon).font(.caption).foregroundStyle(.green)
        case .denied:
            Label("Denied", systemImage: "xmark.circle.fill")
                .labelStyle(.titleAndIcon).font(.caption).foregroundStyle(.red)
        case .notDetermined, .unknown:
            Label("Pending", systemImage: "questionmark.circle")
                .labelStyle(.titleAndIcon).font(.caption).foregroundStyle(.secondary)
        }
    }
}
