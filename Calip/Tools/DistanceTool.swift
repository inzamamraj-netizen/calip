import Foundation
import AppKit
import CoreGraphics
import Observation

@MainActor
@Observable
final class DistanceTool: Tool {
    let kind: ToolKind = .distance
    let displayName = "Distance"
    var state: ToolState = ToolState()
    private(set) var isActive: Bool = false

    private var pointA: CGPoint?
    private var pointB: CGPoint?   // frozen second point after the 2nd click
    private var current: CGPoint?  // in-flight second point preview
    private var snapResult: SnapEngine.SnapResult?
    /// True once the 2nd click finalizes a segment. The finished line stays
    /// drawn (and ignores cursor motion) until the next click starts a fresh
    /// measurement, which clears it.
    private var committed = false

    var livePoints: [CGPoint] {
        // A finished segment stays frozen at A→B until the next measure starts.
        if committed, let a = pointA, let b = pointB { return [a, b] }
        // Otherwise the line follows the cursor via `current`.
        if let a = pointA, let c = current { return [a, c] }
        return [pointA].compactMap { $0 }
    }
    var snapGuides: [(rect: CGRect, kind: SnapEngine.SnapKind)] {
        guard let snapResult else { return [] }
        let r = CGRect(x: snapResult.point.x - 4, y: snapResult.point.y - 4, width: 8, height: 8)
        return [(r, snapResult.kind)]
    }

    var liveReadout: ToolReadout {
        guard let a = pointA, let b = committed ? pointB : current else { return ToolReadout() }
        let dx = b.x - a.x, dy = b.y - a.y
        let length = Geometry.distance(a, b)
        let angle = Geometry.degrees(fromRadians: atan2(dy, dx))
        return ToolReadout(
            summary: "\(format(length)) pt",
            fields: [
                ("Distance", "\(format(length)) pt"),
                ("ΔX", "\(format(dx)) pt"),
                ("ΔY", "\(format(dy)) pt"),
                ("Angle", String(format: "%.1f°", angle))
            ]
        )
    }

    func activate() { isActive = true }
    func deactivate() { isActive = false; reset() }
    func reset() { clearGeometry(); state = ToolState() }

    func mouseDown(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        let p = snapped(point)
        if committed || pointA == nil {
            // Start a fresh measurement: clear the previous finished line, then
            // place the new start point. The line tracks the cursor from here.
            clearGeometry()
            pointA = p
            current = p
        } else {
            // Second click: finalize the segment and commit it. The finished
            // line stays frozen on screen until the next click clears it.
            current = p
            commit()
        }
    }

    func mouseDragged(to point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        guard pointA != nil, !committed else { return }
        current = snapped(point)
    }

    func mouseUp(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        // Two ways to finish a measurement:
        //  • Click, move, click — a plain release (no real drag) does NOT
        //    finalize; the line keeps following the cursor until the 2nd click.
        //  • Press-drag-release — if the user actually dragged a real distance
        //    while holding, release finalizes it as one complete gesture.
        // Either way, once finalized the line freezes and the NEXT click clears
        // it and starts a fresh measurement.
        guard !committed, let a = pointA, let c = current else { return }
        if Geometry.distance(a, c) > 3 { commit() }
    }

    /// Commits the current segment as a measurement and freezes it on screen.
    /// The frozen line is cleared when the next click starts a new measure.
    private func commit() {
        guard let a = pointA, let b = current else { return }
        let m = Measurement(
            kind: .distance,
            label: String(format: "Distance %.0f pt", Geometry.distance(a, b)),
            points: [a, b]
        )
        state.lastCommitted = m
        HistoryStore.shared.commit(m)
        OverlayState.shared.measurements.append(m)
        // Freeze the finished segment at A→B so it stays drawn.
        pointB = b
        current = nil
        committed = true
        snapResult = nil
    }

    /// Drops the current line so the tool is idle / ready for a new measure.
    private func clearGeometry() {
        pointA = nil
        pointB = nil
        current = nil
        committed = false
        snapResult = nil
    }

    func mouseMoved(to point: CGPoint) {
        // Track the in-flight second point so the distance line follows the
        // cursor after pointA is placed and before the second click commits.
        // A finished segment ignores cursor motion so it stays put.
        if pointA != nil, !committed { current = snapped(point) }
        snapResult = OverlayState.shared.snapEnabled ? SnapEngine.shared.snap(point) : nil
    }

    func keyDown(_ key: KeyStroke) {
        if case .escape = key.key { reset() }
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
