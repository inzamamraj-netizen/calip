import AppKit
import CoreGraphics
import ApplicationServices
import IOKit.hid
import ScreenCaptureKit
import Observation
import os.log

@MainActor
@Observable
final class PermissionManager {
    static let shared = PermissionManager()

    enum Status: String, Sendable { case unknown, granted, denied, notDetermined }

    private let logger = Logger(subsystem: "com.calip.app", category: "Permission")
    private var pollTask: Task<Void, Never>?

    private(set) var screenRecording: Status = .unknown
    private(set) var accessibility: Status = .unknown
    private(set) var inputMonitoring: Status = .unknown

    var allRequiredGranted: Bool {
        screenRecording == .granted && accessibility == .granted
    }

    private init() {
        refresh()
        startPolling()
    }

    func refresh() {
        accessibility = checkAccessibility()
        inputMonitoring = checkInputMonitoring()
        screenRecording = checkScreenRecording()
    }

    func requestScreenRecording() {
        // CGRequestScreenCaptureAccess shows the system prompt exactly once
        // (and only on this explicit user action — never on the poll).
        let granted = CGRequestScreenCaptureAccess()
        logger.info("Screen recording request returned \(granted ? "granted" : "denied", privacy: .public)")
        screenRecording = granted ? .granted : .notDetermined

        // Belt-and-suspenders: a ONE-SHOT capture attempt. On some macOS
        // versions `CGRequestScreenCaptureAccess` doesn't reliably add the app
        // to the Screen Recording list (so the user has nothing to toggle).
        // Actually touching ScreenCaptureKit registers it. This is a single
        // call gated on the explicit Request button — never on a poll, which
        // is what previously caused the repeated-prompt spam.
        Task { @MainActor in
            _ = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            self.screenRecording = self.checkScreenRecording()
        }
    }

    func requestAccessibility() {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        let opts: [String: Any] = [key as String: true]
        let trusted = AXIsProcessTrustedWithOptions(opts as CFDictionary)
        accessibility = trusted ? .granted : .notDetermined
        logger.info("Accessibility prompt issued; trusted=\(trusted)")
    }

    func requestInputMonitoring() {
        // Triggers the system Input Monitoring prompt AND registers the app in
        // the Input Monitoring list (so it becomes visible in System Settings
        // even before it's toggled on). This is the purpose-built request API —
        // merely installing an NSEvent global monitor does not reliably add the
        // app to the list.
        let granted = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        inputMonitoring = granted ? .granted : checkInputMonitoring()
        logger.info("Input Monitoring request returned \(granted ? "granted" : "denied", privacy: .public)")
    }

    /// A specific Privacy & Security pane that System Settings can deep-link to.
    enum PrivacyPane: String {
        case accessibility   = "Privacy_Accessibility"
        case screenRecording = "Privacy_ScreenCapture"
        case inputMonitoring = "Privacy_ListenEvent"
    }

    /// Opens System Settings → Privacy & Security, jumping straight to the
    /// given pane (e.g. Accessibility) so the user lands on the exact toggle.
    /// Passing nil opens the Privacy root.
    func openPrivacySettings(_ pane: PrivacyPane? = nil) {
        let base = "x-apple.systempreferences:com.apple.preference.security"
        let anchor = pane?.rawValue ?? "Privacy"
        if let url = URL(string: "\(base)?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Non-prompting Screen Recording query. We deliberately do NOT use
    /// `SCShareableContent` here: calling it while unauthorized re-triggers the
    /// system prompt, and on a 1.5 s poll that spams the prompt endlessly.
    /// `CGPreflightScreenCaptureAccess()` reads the grant state without ever
    /// prompting; the one-time prompt is reserved for `requestScreenRecording()`
    /// (the explicit "Request" button).
    private func checkScreenRecording() -> Status {
        CGPreflightScreenCaptureAccess() ? .granted : .notDetermined
    }

    private func checkAccessibility() -> Status {
        AXIsProcessTrusted() ? .granted : .notDetermined
    }

    private func checkInputMonitoring() -> Status {
        // Query the real Input Monitoring (HID listen-event) grant state.
        // This is side-effect free — unlike the previous implementation,
        // which registered and tore down a global key monitor on every
        // 1.5s poll (it could never report `.granted`, since the closure
        // only fires on a *future* keypress, and repeatedly installing a
        // global monitor is exactly the action Input Monitoring guards).
        switch IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) {
        case kIOHIDAccessTypeGranted: return .granted
        case kIOHIDAccessTypeDenied:  return .denied
        default:                      return .notDetermined
        }
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard let self else { return }
                await MainActor.run { self.refresh() }
            }
        }
    }
}
