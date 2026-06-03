import SwiftUI
import AppKit

/// Always-on cursor crosshair shown while measure mode is on. Tracks
/// `OverlayState.cursorGlobal` (polled at 30 Hz by `AppDelegate`), not
/// the tool's live points — so it appears the moment the user enters
/// measure mode, even before any click. One crosshair is drawn per
/// `OverlayPanel` (i.e. per NSScreen); the per-panel bounds check
/// ensures only the panel whose screen actually contains the cursor
/// draws the crosshair, so on multi-monitor setups the crosshair only
/// appears on the screen the user is hovering.
struct CursorCrosshair: View {
    @Environment(OverlayState.self) private var state

    var body: some View {
        if state.isMeasureMode {
            Canvas { ctx, size in
                let global = state.cursorGlobal
                guard let screen = state.activeScreen ?? CoordinateSpace.screen(at: global) else { return }
                let local = CoordinateSpace.local(in: screen, from: global)
                // Tool/screen coords are Y-up, Canvas is Y-down. Flip
                // around the panel height (== the host screen's height).
                let pt = CGPoint(x: local.x, y: size.height - local.y)
                // Per-panel cull. If the cursor is on a *different*
                // screen than the one this panel hosts, `local` (and
                // therefore `pt`) will fall outside `[0, size]`. The
                // canvas clips it to nothing — but the crosshair
                // strokes would still allocate / produce no output, so
                // we early-return to skip the work entirely.
                guard pt.x >= 0, pt.x <= size.width,
                      pt.y >= 0, pt.y <= size.height else { return }
                let r: CGFloat = 12
                let path = Path { p in
                    p.move(to: CGPoint(x: pt.x - r, y: pt.y))
                    p.addLine(to: CGPoint(x: pt.x + r, y: pt.y))
                    p.move(to: CGPoint(x: pt.x, y: pt.y - r))
                    p.addLine(to: CGPoint(x: pt.x, y: pt.y + r))
                }
                ctx.stroke(path, with: .color(.white.opacity(0.6)), lineWidth: 0.75)
                let dot = CGRect(x: pt.x - 1, y: pt.y - 1, width: 2, height: 2)
                ctx.fill(Path(ellipseIn: dot), with: .color(.white.opacity(0.6)))
            }
            .allowsHitTesting(false)
        }
    }
}
