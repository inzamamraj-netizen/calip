import SwiftUI
import AppKit
import os.log

/// Floating, always-on-top window that shows the required-TCC permission
/// cards. The view (`PermissionOnboardingView`) was previously defined
/// but never instantiated; this NSPanel wraps it and is the singleton
/// the first-run flow and the menu/hotkey entry points show.
///
/// Centered on the screen the cursor is on. Re-presenting after the
/// permissions are granted still works (the view flips to a green
/// "all granted" message and the user can dismiss) so it doubles as a
/// diagnostic.
@MainActor
final class OnboardingWindow: NSPanel {
    static let shared = OnboardingWindow()

    private let logger = Logger(subsystem: "com.calip.app", category: "Onboarding")
    private let content: NSHostingView<PermissionOnboardingView>

    private init() {
        self.content = NSHostingView(rootView: PermissionOnboardingView())
        let frame = NSRect(x: 0, y: 0, width: 720, height: 520)
        super.init(
            contentRect: frame,
            // A normal, opaque, titled window — standard macOS chrome with a
            // transparent titlebar so the branded sidebar reads edge-to-edge.
            // Deliberately NOT a floating HUD: regular window level, real
            // background, centered like a proper setup assistant.
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        self.level = .normal
        self.isMovableByWindowBackground = true
        self.title = "Set up Calip"
        self.titlebarAppearsTransparent = true
        self.titleVisibility = .hidden
        self.isReleasedWhenClosed = false
        self.hidesOnDeactivate = false
        self.collectionBehavior = [.fullScreenAuxiliary]
        self.minSize = NSSize(width: 720, height: 520)
        self.maxSize = NSSize(width: 720, height: 520)
        self.allowsToolTipsWhenApplicationIsInactive = true
        self.isOpaque = true
        self.backgroundColor = .windowBackgroundColor
        self.hasShadow = true
        self.contentView = content
        self.content.frame = NSRect(origin: .zero, size: frame.size)
        self.content.autoresizingMask = [.width, .height]
        logger.info("Onboarding window installed")
    }

    /// Show the window, centered on the cursor's screen. Safe to call
    /// from any context (used by the first-run trigger, the status-bar
    /// menu item, and the command-palette action).
    func present() {
        centerOnCursorScreen()
        makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        logger.info("Onboarding presented; allRequiredGranted=\(PermissionManager.shared.allRequiredGranted)")
    }

    /// Show only when at least one required permission is missing.
    /// First-run flow calls this so users who already granted all TCC
    /// permissions never see the window.
    func presentIfNotGranted() {
        guard !PermissionManager.shared.allRequiredGranted else { return }
        present()
    }

    private func centerOnCursorScreen() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let screen else { return }
        let vf = screen.visibleFrame
        let size = frame.size
        let origin = NSPoint(
            x: vf.midX - size.width / 2,
            y: vf.midY - size.height / 2
        )
        setFrameOrigin(origin)
    }
}
