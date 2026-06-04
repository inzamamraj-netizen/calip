import SwiftUI
import AppKit

/// Full-screen horizontal and vertical edge rulers that follow the
/// cursor. PixelSnap-style: a thin line spans the full panel at the
/// cursor's Y (horizontal) and X (vertical) coordinate, with tick
/// marks at regular intervals and numeric labels on the major ticks.
///
/// One view per `OverlayPanel` (i.e. per NSScreen); a per-panel bounds
/// check in body ensures only the panel whose screen actually contains
/// the cursor draws the rulers — same pattern as `CursorCrosshair`.
///
/// Visibility: only while measure mode is on AND the user hasn't
/// toggled the rulers off. The user can force-hide via the
/// `showEdgeRulers` flag in `OverlayState` (toggled by hotkey /
/// palette / status menu).
///
/// Click-through, never intercepts input.
struct EdgeRulersView: View {
    @Environment(OverlayState.self) private var state

    /// Spacing between minor (unlabeled) tick marks in points.
    private let tickStep: CGFloat = 10
    /// Spacing between major (labeled) tick marks in points.
    private let labelStep: CGFloat = 50

    var body: some View {
        if state.isMeasureMode, state.showEdgeRulers {
            Canvas { ctx, size in
                let global = state.cursorGlobal
                guard let screen = state.activeScreen ?? CoordinateSpace.screen(at: global) else { return }
                let local = CoordinateSpace.local(in: screen, from: global)
                let h = size.height
                let ptX = local.x
                let ptY = h - local.y
                guard ptX >= 0, ptX <= size.width,
                      ptY >= 0, ptY <= h else { return }

                let lineColor = Color.white.opacity(0.55)
                let tickColor = Color.white.opacity(0.40)
                let labelColor = Color.white.opacity(0.90)
                let labelBg = Color.black.opacity(0.55)

                let cross = Path { p in
                    p.move(to: CGPoint(x: ptX - 5, y: ptY))
                    p.addLine(to: CGPoint(x: ptX + 5, y: ptY))
                    p.move(to: CGPoint(x: ptX, y: ptY - 5))
                    p.addLine(to: CGPoint(x: ptX, y: ptY + 5))
                }
                ctx.stroke(cross, with: .color(.white.opacity(0.9)), lineWidth: 1)

                let hLine = Path { p in
                    p.move(to: CGPoint(x: 0, y: ptY))
                    p.addLine(to: CGPoint(x: size.width, y: ptY))
                }
                ctx.stroke(hLine, with: .color(lineColor), lineWidth: 0.75)

                let vLine = Path { p in
                    p.move(to: CGPoint(x: ptX, y: 0))
                    p.addLine(to: CGPoint(x: ptX, y: h))
                }
                ctx.stroke(vLine, with: .color(lineColor), lineWidth: 0.75)

                let screenOriginX = screen.frame.origin.x
                let screenOriginY = screen.frame.origin.y

                var tickPath = Path()
                var x: CGFloat = 0
                while x <= size.width + 0.5 {
                    let isMajor = isAlignedTo(x, step: labelStep)
                    let tickLen: CGFloat = isMajor ? 8 : 4
                    tickPath.move(to: CGPoint(x: x, y: ptY - tickLen))
                    tickPath.addLine(to: CGPoint(x: x, y: ptY))
                    if isMajor {
                        let labelValue = Int((screenOriginX + x).rounded())
                        drawLabel(
                            ctx: ctx,
                            text: String(labelValue),
                            anchor: CGPoint(x: x, y: ptY - 18),
                            color: labelColor,
                            bg: labelBg,
                            align: .center
                        )
                    }
                    x += tickStep
                }
                ctx.stroke(tickPath, with: .color(tickColor), lineWidth: 0.5)

                tickPath = Path()
                var screenLocalY: CGFloat = 0
                while screenLocalY <= h + 0.5 {
                    let drawY = h - screenLocalY
                    let isMajor = isAlignedTo(screenLocalY, step: labelStep)
                    let tickLen: CGFloat = isMajor ? 8 : 4
                    tickPath.move(to: CGPoint(x: ptX, y: drawY))
                    tickPath.addLine(to: CGPoint(x: ptX + tickLen, y: drawY))
                    if isMajor {
                        let labelValue = Int((screenOriginY + screenLocalY).rounded())
                        drawLabel(
                            ctx: ctx,
                            text: String(labelValue),
                            anchor: CGPoint(x: ptX + 12, y: drawY),
                            color: labelColor,
                            bg: labelBg,
                            align: .leading
                        )
                    }
                    screenLocalY += tickStep
                }
                ctx.stroke(tickPath, with: .color(tickColor), lineWidth: 0.5)
            }
            .allowsHitTesting(false)
        } else {
            Color.clear
        }
    }

    /// True if `x` is within 0.5 of a multiple of `step`. Used to
    /// decide whether a tick gets a label. The 0.5 tolerance
    /// absorbs floating-point drift from accumulating
    /// `tickStep` additions.
    private func isAlignedTo(_ x: CGFloat, step: CGFloat) -> Bool {
        let r = x.truncatingRemainder(dividingBy: step)
        return abs(r) < 0.5 || abs(r - step) < 0.5
    }

    /// Draws a small monospaced label with a dark background, anchored
    /// at `anchor`. `align` controls horizontal text alignment around
    /// the anchor's x coordinate (so the caller can pick the side of
    /// the ruler the label sits on).
    private func drawLabel(ctx: GraphicsContext, text: String, anchor: CGPoint, color: Color, bg: Color, align: TextAlignment) {
        let fontSize: CGFloat = 9
        let pad: CGFloat = 3
        let resolved = ctx.resolve(
            Text(text)
                .font(.system(size: fontSize, weight: .medium, design: .monospaced))
                .foregroundStyle(color)
        )
        let textSize = resolved.measure(in: CGSize(width: 200, height: 40))
        let bgRect: CGRect
        let textAnchor: UnitPoint
        switch align {
        case .center:
            bgRect = CGRect(
                x: anchor.x - textSize.width / 2 - pad,
                y: anchor.y - textSize.height / 2,
                width: textSize.width + 2 * pad,
                height: textSize.height
            )
            textAnchor = .center
        case .leading:
            bgRect = CGRect(
                x: anchor.x - pad,
                y: anchor.y - textSize.height / 2,
                width: textSize.width + 2 * pad,
                height: textSize.height
            )
            textAnchor = .leading
        case .trailing:
            bgRect = CGRect(
                x: anchor.x - textSize.width - pad,
                y: anchor.y - textSize.height / 2,
                width: textSize.width + 2 * pad,
                height: textSize.height
            )
            textAnchor = .trailing
        }
        let bgPath = Path(roundedRect: bgRect, cornerRadius: 2)
        ctx.fill(bgPath, with: .color(bg))
        ctx.draw(
            resolved,
            at: CGPoint(x: bgRect.midX, y: bgRect.midY),
            anchor: textAnchor
        )
    }
}
