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
    private var pointB: CGPoint?
    private var snapResult: SnapEngine.SnapResult?

    var livePoints: [CGPoint] {
        // While the second endpoint is being placed, surface the
        // in-flight `current` as the second point so the live preview
        // follows the cursor. Once `pointB` is committed on mouseUp,
        // `current` is reset and the committed point takes its place.
        if pointA != nil, pointB == nil, let c = current { return [pointA!, c] }
        return [pointA, pointB].compactMap { $0 }
    }
    var snapGuides: [(rect: CGRect, kind: SnapEngine.SnapKind)] {
        guard let snapResult else { return [] }
        let r = CGRect(x: snapResult.point.x - 4, y: snapResult.point.y - 4, width: 8, height: 8)
        return [(r, snapResult.kind)]
    }

    var liveReadout: ToolReadout {
        guard let a = pointA, let b = pointB else { return ToolReadout() }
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
    func reset() { pointA = nil; pointB = nil; state = ToolState(); snapResult = nil }

    func mouseDown(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        let p = snapped(point)
        if pointA == nil { pointA = p }
        else if pointB == nil { pointB = p }
        else { pointA = p; pointB = nil }
    }

    func mouseDragged(to point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        guard pointA != nil, pointB == nil else { return }
        current = snapped(point)
    }

    func mouseUp(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        guard pointA != nil, pointB == nil else { return }
        pointB = snapped(point)
        snapResult = nil
        if let a = pointA, let b = pointB {
            let m = Measurement(
                kind: .distance,
                label: String(format: "Distance %.0f pt", Geometry.distance(a, b)),
                points: [a, b]
            )
            state.lastCommitted = m
            HistoryStore.shared.commit(m)
            OverlayState.shared.measurements.append(m)
        }
    }

    func mouseMoved(to point: CGPoint) {
        // Track the in-flight second point so the distance line follows
        // the cursor after pointA is placed and before pointB is committed.
        if pointA != nil, pointB == nil { current = snapped(point) }
        snapResult = OverlayState.shared.snapEnabled ? SnapEngine.shared.snap(point) : nil
    }

    func keyDown(_ key: KeyStroke) {
        if case .escape = key.key { reset() }
    }

    private var current: CGPoint?  // for the in-flight second point preview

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
