import AppKit
import SwiftUI

final class OverlayPanel: NSPanel {
    let targetScreen: NSScreen

    init(for screen: NSScreen) {
        self.targetScreen = screen
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel, .hudWindow, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        configure()
    }

    private func configure() {
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        ignoresMouseEvents = OverlayState.shared.clickThrough
        isMovable = false
        isMovableByWindowBackground = false
        setFrame(targetScreen.frame, display: true)
        title = "Calip Overlay"
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
