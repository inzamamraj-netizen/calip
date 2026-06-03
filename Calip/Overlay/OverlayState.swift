import Foundation
import CoreGraphics
import AppKit
import Observation

@MainActor
@Observable
final class OverlayState {
    static let shared = OverlayState()

    // Cursor
    var cursorGlobal: CGPoint = .zero
    var cursorLocal: CGPoint = .zero
    var cursorPixels: CGPoint = .zero
    var cursorWindow: CGPoint = .zero
    var activeScreen: NSScreen?
    var isDragging: Bool = false

    // Visibility
    var isOverlayVisible: Bool = true
    var showStatusPill: Bool = true
    var showToolPalette: Bool = true
    var showCommandPalette: Bool = false
    /// PixelSnap-style floating H/V edge rulers. Visible while measure
    /// mode is on AND this flag is true. The flag lets the user
    /// suppress them when measuring a UI without wanting the rulers
    /// covering it.
    var showEdgeRulers: Bool = true

    /// When true, the CGEvent tap in `MouseCapture` intercepts mouse events
    /// and routes them to the active measurement tool. The user is
    /// "inside" measurement mode — clicks land on the tool, not on the
    /// apps underneath. Toggle via the pill's Measure button or the
    /// ⌃⌥⌘Space hotkey.
    var isMeasureMode: Bool = false

    // Tool selection
    var selectedTool: ToolKind = .ruler

    // The overlay panel is ALWAYS click-through (XScope-style). Clicks
    // pass through to apps underneath. The only clickable element of the
    // overlay is the ControlPill window, which is a small draggable
    // handle for switching tools and taking measurements.
    var clickThrough: Bool = true

    // Appearance
    var theme: Theme = Theme()
    var unitSystem: UnitSystem = .points
    var snapEnabled: Bool = true
    var opacity: Double = 1.0

    // History
    var measurements: [Measurement] = []
    var canUndo: Bool { false }
    var canRedo: Bool { false }

    // Booting. Persisted so the first-run onboarding window fires
    // exactly once per install — not on every launch, which would
    // happen if the user has to quit+relaunch to grant a TCC
    // permission (the OS requires this for the Accessibility grant).
    // `didSet` writes back to UserDefaults so the flag survives the
    // relaunch that follows the user clicking "Request" on a
    // permission card.
    var didBoot: Bool = UserDefaults.standard.bool(forKey: "pmp.didBoot") {
        didSet { UserDefaults.standard.set(didBoot, forKey: "pmp.didBoot") }
    }

    private init() {}
}
