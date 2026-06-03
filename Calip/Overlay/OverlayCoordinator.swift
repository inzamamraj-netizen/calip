import AppKit
import os.log
import Observation

/// Owns the per-screen `OverlayPanel`s and the `ControlPillWindow`.
/// Single source of truth for the panel lifecycle and click-through state.
/// `AppDelegate` bootstraps, every other module calls in.
@MainActor
@Observable
final class OverlayCoordinator {
    static let shared = OverlayCoordinator()

    private let logger = Logger(subsystem: "com.calip.app", category: "Overlay")
    private(set) var panels: [OverlayPanel] = []
    private(set) var installedScreens: [NSScreen] = []
    private(set) var pillInstalled: Bool = false

    private init() {}

    func install() {
        installPanels()
        installPill()
    }

    private func installPanels() {
        guard panels.isEmpty else { return }
        for screen in NSScreen.screens {
            let panel = OverlayPanel(for: screen)
            panel.contentView = OverlayContainerView(rootView: OverlayView(hostScreen: screen).environment(OverlayState.shared))
            panel.ignoresMouseEvents = true
            panel.orderFrontRegardless()
            panels.append(panel)
            installedScreens.append(screen)
            logger.info("Installed overlay panel screen=\(screen.localizedName, privacy: .public)")
        }
    }

    private func installPill() {
        guard !pillInstalled else { return }
        _ = ControlPillWindow.shared
        pillInstalled = true
        logger.info("Installed control pill window")
    }

    func reconcile() {
        let currentSignatures = NSScreen.screens.map { ObjectIdentifier($0) }
        let existingSignatures = panels.map { ObjectIdentifier($0.targetScreen) }
        if currentSignatures == existingSignatures { return }
        logger.info("Screen configuration changed; reconciling overlay panels")
        for panel in panels { panel.orderOut(nil) }
        panels.removeAll()
        installedScreens.removeAll()
        installPanels()
    }

    func setVisible(_ visible: Bool) {
        OverlayState.shared.isOverlayVisible = visible
        for panel in panels {
            visible ? panel.orderFrontRegardless() : panel.orderOut(nil)
        }
    }

    func setClickThrough(_ on: Bool) {
        // The main overlay panel is always click-through. The pill is the
        // only interactive element. Kept for API compatibility.
        OverlayState.shared.clickThrough = on
        for panel in panels { panel.ignoresMouseEvents = true }
    }
}
