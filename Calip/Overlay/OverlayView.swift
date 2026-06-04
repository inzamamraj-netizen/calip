import SwiftUI
import AppKit

struct OverlayView: View {
    @Environment(OverlayState.self) private var state
    @State private var controller = ToolControllerForState.shared

    /// The screen this overlay panel hosts. Injected by
    /// `OverlayCoordinator` so render layers can cull themselves to the
    /// screen the cursor is actually on (multi-monitor correctness).
    var hostScreen: NSScreen? = nil

    var body: some View {
        ZStack {
            // The overlay panel is always click-through (XScope-style).
            // Clicks pass through to apps underneath. Measurement input
            // comes from the ControlPill's drag handle, not this panel.

            // Live geometry (ruler lines, rectangle, circle, etc.).
            // ToolsCanvas is purely visual; it never receives input.
            ToolsCanvas(controller: controller.controller,
                        activeTool: state.selectedTool,
                        hostScreen: hostScreen)

            // Always-on cursor crosshair while measure mode is on.
            // Drawn above the tool geometry so the user always sees
            // where the cursor is, even before any click.
            CursorCrosshair()

            // Full-screen edge rulers. H/V lines following the
            // cursor with tick marks and numeric labels every
            // 50pt. Visible while measure mode is on and
            // `showEdgeRulers` is true. Click-through.
            EdgeRulersView()

            // Magnifier HUD — a small floating glass that follows the cursor.
            if state.selectedTool == .magnifier {
                MagnifierHUD(tool: ToolRegistry.shared.magnifier, hostScreen: hostScreen)
            }
        }
        .background(WindowAccessor())
    }
}

private struct WindowAccessor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = .clear
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
