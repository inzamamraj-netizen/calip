import AppKit
import SwiftUI
import os.log

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let logger = Logger(subsystem: "com.calip.app", category: "AppDelegate")
    private var statusItem: NSStatusItem?
    private var screenObserver: NSObjectProtocol?
    private var cursorPoller: Timer?
    private var lastAccessibility: PermissionManager.Status = .unknown

    func applicationWillFinishLaunching(_ notification: Notification) {
        // MUST run before SwiftUI initializes — otherwise the @main App
        // with only a `Settings` scene can leave the process in agent
        // mode (no dock icon, no menu bar, windows not shown).
        NSApp.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        logger.info("Calip launching (build \(Bundle.main.shortVersion, privacy: .public))")
        // Re-assert after SwiftUI has initialized, in case it reset the policy.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        // Bootstrap engines
        _ = PermissionManager.shared
        _ = AccessibilityEngine.shared
        _ = VisionEngine.shared
        _ = SnapEngine.shared
        _ = HotkeyEngine.shared
        _ = HistoryStore.shared
        // Activate the default tool so the controller is wired up before
        // the first user interaction. Without this, `ToolController.current`
        // is nil and `ToolsCanvas` short-circuits on `guard let tool …`.
        ToolRegistry.shared.activate(OverlayState.shared.selectedTool)
        // Install the screen-wide CGEvent tap for "measure mode". This is
        // a no-op if Accessibility isn't granted — `MouseCapture.install`
        // logs a single error in that case and the user can grant
        // permission and relaunch.
        MouseCapture.shared.install()
        installStatusItem()
        observeScreenChanges()
        startCursorPolling()
        startAppNotifications()

        // First launch — or any launch still missing a required permission —
        // shows ONLY the setup guide. The measuring overlay and control pill
        // are not installed until setup completes, so a brand-new user is
        // greeted by the guide alone instead of a pill they can't use yet.
        let firstRun = !OverlayState.shared.didBoot
        OverlayState.shared.didBoot = true
        logger.info("Launch firstRun=\(firstRun) requiredGranted=\(PermissionManager.shared.allRequiredGranted)")
        if firstRun || !PermissionManager.shared.allRequiredGranted {
            onboardingActive = true
            OnboardingWindow.shared.present()
        } else {
            installRuntimeUI()
        }
    }

    /// Whether the overlay panels + control pill have been installed yet.
    private var runtimeUIInstalled = false
    /// Whether the setup guide is the active surface (first run / setup).
    private var onboardingActive = false

    /// Installs the measuring overlay panels and the control pill. Idempotent.
    /// Called once setup is complete — either because the required permissions
    /// were granted, or because the user dismissed / finished the setup guide.
    private func installRuntimeUI() {
        guard !runtimeUIInstalled else { return }
        runtimeUIInstalled = true
        onboardingActive = false
        OverlayCoordinator.shared.install()
        logger.info("Runtime UI installed (overlay + pill)")
    }

    /// Polled from the cursor timer: brings up the app's runtime UI the moment
    /// the required permissions are granted — and ONLY then. The app does not
    /// open (no overlay, no pill) until setup is complete; if the user closes
    /// the guide without granting, nothing is installed and they stay on the
    /// menu-bar item until they finish setup.
    private func maybeInstallRuntimeUI() {
        guard !runtimeUIInstalled else { return }
        guard PermissionManager.shared.allRequiredGranted else { return }
        if OnboardingWindow.shared.isVisible { OnboardingWindow.shared.orderOut(nil) }
        installRuntimeUI()
    }

    /// Finish setup from the guide's primary button. Only proceeds when the
    /// required permissions are granted; otherwise it keeps the guide up.
    @objc private func finishOnboarding() {
        guard PermissionManager.shared.allRequiredGranted else {
            OnboardingWindow.shared.present()
            return
        }
        if OnboardingWindow.shared.isVisible { OnboardingWindow.shared.orderOut(nil) }
        installRuntimeUI()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        cursorPoller?.invalidate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    @objc func toggleOverlay(_ sender: Any?) {
        let next = !OverlayState.shared.isOverlayVisible
        OverlayCoordinator.shared.setVisible(next)
        logger.info("Overlay \(next ? "shown" : "hidden", privacy: .public)")
    }

    /// Toggles screen-wide measure mode. Called from the pill button and
    /// the ⌃⌥⌘Space hotkey. Visual indication of "measure mode is on"
    /// is the pill's `●` status prefix and the highlighted Measure
    /// button — we deliberately do NOT push a custom cursor so the
    /// user always sees the system arrow (a custom cursor lingering on
    /// the stack after the user toggles the mode off is a worse UX
    /// than no cursor change at all).
    static func toggleMeasureMode() {
        OverlayState.shared.isMeasureMode.toggle()
        if OverlayState.shared.isMeasureMode {
            // Start ScreenCaptureKit streaming so the always-on color swatch
            // (and the magnifier, if previously active) can sample pixel data.
            // SCK captures the whole screen at 30Hz, which is heavy — we only
            // pay for it while measure mode is on, and stop on the off edge.
            Task { await CaptureEngine.shared.start() }
        } else {
            CaptureEngine.shared.stop()
        }
    }

    /// Retries `MouseCapture.install()` exactly once, on the tick where
    /// Accessibility transitions from not-granted to granted. Called from
    /// the cursor poller. Without this, the user has to quit and relaunch
    /// the app after granting permission — the CGEvent tap is created
    /// once at launch and never retried.
    private func maybeRetryMouseCapture() {
        let current = PermissionManager.shared.accessibility
        defer { lastAccessibility = current }
        guard current == .granted, lastAccessibility != .granted else { return }
        guard !MouseCapture.shared.isInstalled else { return }
        logger.info("Accessibility granted at runtime; installing CGEvent tap")
        MouseCapture.shared.install()
    }

    @objc func togglePill(_ sender: Any?) {
        ControlPillWindow.shared.toggle()
    }

    @objc func toggleCommandPalette(_ sender: Any?) {
        CommandPaletteWindow.shared.toggle()
    }

    @objc func showOnboarding(_ sender: Any?) {
        OnboardingWindow.shared.present()
    }

    @objc func openSettings(_ sender: Any?) {
        Self.openSettings()
    }

    /// Static form so the command palette (and other non-@objc callers)
    /// can open the Settings scene without needing an `Any?` sender.
    static func openSettings() {
        if #available(macOS 14, *) {
            NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        } else {
            NSApp.sendAction(#selector(NSApplicationDelegate.application(_:open:)), to: nil, from: nil)
        }
    }

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "ruler", accessibilityDescription: "Calip")
            button.image?.isTemplate = true
        }
        let menu = NSMenu()
        menu.addItem(withTitle: "Toggle Pill (⌃⌥⌘P)", action: #selector(togglePill(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Toggle Overlay (⌃⌥⌘T)", action: #selector(toggleOverlay(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Command Palette (⌃⌥⌘K)", action: #selector(toggleCommandPalette(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Show Onboarding (⇧⌃⌥⌘?)", action: #selector(showOnboarding(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Open Settings…", action: #selector(openSettings(_:)), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Calip", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    private func observeScreenChanges() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reconcileScreens()
            }
        }
    }

    private func reconcileScreens() {
        // Don't build overlay panels while the user is still in the setup
        // guide — runtime UI is installed only once setup completes.
        guard runtimeUIInstalled else { return }
        OverlayCoordinator.shared.reconcile()
    }

    /// Polls the cursor position at 30 Hz. Used by the control pill readout
    /// and the magnifier HUD. The overlay panel is always click-through,
    /// so we don't have an NSEvent local monitor to rely on for cursor
    /// updates.
    private func startCursorPolling() {
        cursorPoller?.invalidate()
        cursorPoller = Timer.scheduledTimer(withTimeInterval: 1.0/30.0, repeats: true) { _ in
            let global = NSEvent.mouseLocation
            Task { @MainActor in
                OverlayState.shared.cursorGlobal = global
                if let screen = CoordinateSpace.screen(at: global) {
                    OverlayState.shared.activeScreen = screen
                    OverlayState.shared.cursorPixels = CoordinateSpace.pixels(in: screen, from: global)
                }
                // Lazy-install the CGEvent tap as soon as the user grants
                // Accessibility. `MouseCapture.install()` is idempotent
                // and cheap once the tap exists, but it logs an error on
                // every failure — only retry when permission has just
                // transitioned to granted, not on every tick.
                self.maybeRetryMouseCapture()
                // Bring up the overlay + pill once setup is done (permissions
                // granted, or the user closed the setup guide).
                self.maybeInstallRuntimeUI()
            }
        }
        if let poller = cursorPoller {
            RunLoop.main.add(poller, forMode: .common)
        }
    }

    private func startAppNotifications() {
        NotificationCenter.default.addObserver(
            forName: .pmpToggleOverlay, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.toggleOverlay(nil) }
        }
        NotificationCenter.default.addObserver(
            forName: .pmpTogglePill, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.togglePill(nil) }
        }
        NotificationCenter.default.addObserver(
            forName: .pmpShowPill, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in
                if !ControlPillWindow.shared.isVisible {
                    ControlPillWindow.shared.orderFrontRegardless()
                }
            }
        }
        NotificationCenter.default.addObserver(
            forName: .calipFinishOnboarding, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.finishOnboarding() }
        }
    }
}
