import Foundation
import AppKit
import CoreGraphics
import Observation

@MainActor
@Observable
final class AngleTool: Tool {
    let kind: ToolKind = .angle
    let displayName = "Angle"
    var state: ToolState = ToolState()
    private(set) var isActive: Bool = false

    private var arm1: CGPoint?
    private var vertex: CGPoint?
    private var arm2: CGPoint?
    private var snapResult: SnapEngine.SnapResult?

    var livePoints: [CGPoint] { [arm1, vertex, arm2].compactMap { $0 } }
    var snapGuides: [(rect: CGRect, kind: SnapEngine.SnapKind)] {
        guard let snapResult else { return [] }
        let r = CGRect(x: snapResult.point.x - 4, y: snapResult.point.y - 4, width: 8, height: 8)
        return [(r, snapResult.kind)]
    }

    var liveReadout: ToolReadout {
        guard let a = arm1, let v = vertex, let b = arm2 else { return ToolReadout() }
        let rad = Geometry.interiorAngle(vertex: v, arm1: a, arm2: b)
        let deg = Geometry.degrees(fromRadians: rad)
        let sup = 180 - deg
        return ToolReadout(
            summary: String(format: "%.1f°", deg),
            fields: [
                ("Interior", String(format: "%.2f°", deg)),
                ("Exterior", String(format: "%.2f°", sup)),
                ("Radians", String(format: "%.4f", Double(rad)))
            ]
        )
    }

    func activate() { isActive = true }
    func deactivate() { isActive = false; reset() }
    func reset() { arm1 = nil; vertex = nil; arm2 = nil; state = ToolState(); snapResult = nil }

    func mouseDown(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        let p = snapped(point)
        if arm1 == nil { arm1 = p }
        else if vertex == nil { vertex = p }
        else if arm2 == nil { arm2 = p }
        else { arm1 = p; vertex = nil; arm2 = nil }
    }

    func mouseDragged(to point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        // No drag for the angle tool
    }

    func mouseUp(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        // Commit once we have all three points
        if let a = arm1, let v = vertex, let b = arm2 {
            let m = Measurement(
                kind: .angle,
                label: String(format: "Angle %.0f°", Geometry.degrees(fromRadians: Geometry.interiorAngle(vertex: v, arm1: a, arm2: b))),
                points: [a, v, b]
            )
            state.lastCommitted = m
            HistoryStore.shared.commit(m)
            OverlayState.shared.measurements.append(m)
            snapResult = nil
        }
    }

    func mouseMoved(to point: CGPoint) {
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
}
