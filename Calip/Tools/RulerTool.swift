import Foundation
import AppKit
import CoreGraphics
import Observation
import os.log

@MainActor
@Observable
final class RulerTool: Tool {
    let kind: ToolKind = .ruler
    let displayName = "Ruler"

    var state: ToolState = ToolState()
    private(set) var isActive: Bool = false

    private var anchor: CGPoint?
    private var current: CGPoint?
    private var rotation: CGFloat = 0      // degrees
    private var snapResult: SnapEngine.SnapResult?
    /// True once the 2nd click finalizes a segment. The finished line stays
    /// drawn (and ignores cursor motion) until the next click starts a fresh
    /// measurement, which clears it.
    private var committed = false

    var livePoints: [CGPoint] { [anchor, current].compactMap { $0 } }
    var snapGuides: [(rect: CGRect, kind: SnapEngine.SnapKind)] {
        guard let snapResult else { return [] }
        let r = CGRect(x: snapResult.point.x - 4, y: snapResult.point.y - 4, width: 8, height: 8)
        return [(r, snapResult.kind)]
    }

    var liveReadout: ToolReadout {
        guard let a = anchor, let b = current else { return ToolReadout() }
        let dx = b.x - a.x
        let dy = b.y - a.y
        let length = Geometry.distance(a, b)
        let angle = Geometry.degrees(fromRadians: atan2(dy, dx))
        return ToolReadout(
            summary: "\(format(length)) pt",
            fields: [
                ("Length", format(length) + " pt"),
                ("ΔX", format(dx) + " pt"),
                ("ΔY", format(dy) + " pt"),
                ("Angle", String(format: "%.1f°", angle)),
                ("Rotation", String(format: "%.0f°", rotation))
            ]
        )
    }

    func activate() { isActive = true }
    func deactivate() { isActive = false; reset() }
    func reset() { clearGeometry(); state = ToolState() }

    func mouseDown(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        let p = snapped(point)
        #if DEBUG
        let logger = Logger(subsystem: "com.calip.app", category: "Ruler")
        logger.debug("down input=\(String(format: "(%.0f, %.0f)", point.x, point.y), privacy: .public) point=\(String(format: "(%.0f, %.0f)", p.x, p.y), privacy: .public) snapped=\(self.snapResult != nil ? "yes" : "no", privacy: .public)")
        #endif
        if committed || anchor == nil {
            // Start a fresh measurement: clear the previous finished line, then
            // place the new anchor. The line tracks the cursor from here.
            clearGeometry()
            anchor = p
            current = p
            state.isDragging = true
        } else {
            // Second click: finalize the segment and commit it. The finished
            // line stays frozen on screen until the next click clears it.
            current = p
            commit()
        }
    }

    func mouseDragged(to point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        guard anchor != nil, !committed else { return }
        var p = snapped(point)
        if modifiers.contains(.shift) {
            // Constrain to nearest 15° increment
            let a = anchor ?? point
            let dx = p.x - a.x, dy = p.y - a.y
            let r = hypot(dx, dy)
            let angle = atan2(dy, dx)
            let step = CGFloat.pi / 12  // 15°
            let snapped = (angle / step).rounded() * step
            p = CGPoint(x: a.x + r * cos(snapped), y: a.y + r * sin(snapped))
        }
        current = p
    }

    func mouseUp(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        // Two ways to finish a measurement:
        //  • Click, move, click — a plain release (no real drag) does NOT
        //    finalize; the line keeps following the cursor until the 2nd click.
        //  • Press-drag-release — if the user actually dragged a real distance
        //    while holding, release finalizes it as one complete gesture.
        // Either way, once finalized the line freezes and the NEXT click clears
        // it and starts a fresh measurement.
        guard !committed, state.isDragging, let a = anchor, let b = current else { return }
        if Geometry.distance(a, b) > 3 { commit() }
    }

    /// Commits the current segment as a measurement and freezes it on screen.
    /// The frozen line is cleared when the next click starts a new measure.
    private func commit() {
        guard let a = anchor, let b = current else { return }
        let m = Measurement(
            kind: .ruler,
            label: String(format: "Ruler %.0f pt", Geometry.distance(a, b)),
            points: [a, b],
            extras: ["rotation": Double(rotation)]
        )
        state.lastCommitted = m
        HistoryStore.shared.commit(m)
        OverlayState.shared.measurements.append(m)
        // Freeze the finished segment (anchor → current stays drawn).
        committed = true
        state.isDragging = false
        snapResult = nil
    }

    /// Drops the current line so the tool is idle / ready for a new measure.
    private func clearGeometry() {
        anchor = nil
        current = nil
        committed = false
        state.isDragging = false
        snapResult = nil
    }

    func mouseMoved(to point: CGPoint) {
        // Once an anchor is set (mouseDown fired), track the cursor so
        // the live ruler line follows the mouse even before a drag.
        // Without this, the second endpoint only updates while the
        // left button is held, which feels disconnected. A finished
        // segment ignores cursor motion so it stays put.
        if anchor != nil, !committed { current = snapped(point) }
        snapResult = OverlayState.shared.snapEnabled ? SnapEngine.shared.snap(point) : nil
    }

    func keyDown(_ key: KeyStroke) {
        switch key.key {
        case .character("r"): rotation += 15
        case .character("R"): rotation -= 15
        case .escape: reset()
        default: break
        }
    }

    private func snapped(_ p: CGPoint) -> CGPoint {
        if OverlayState.shared.snapEnabled, let s = SnapEngine.shared.snap(p) {
            snapResult = s
            return s.point
        }
        snapResult = nil
        return p
    }

    private func format(_ v: CGFloat) -> String { String(format: "%.1f", Double(v)) }
}
