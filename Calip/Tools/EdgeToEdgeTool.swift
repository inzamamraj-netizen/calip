import Foundation
import AppKit
import CoreGraphics
import Observation

/// Smart distance: two clicks, each snaps to the nearest edge of
/// **any** kind (screen edge, window edge, or UI-element edge). The
/// straight-line distance between the two snapped edges is the
/// measurement. This is the workhorse "caliper" mode in PixelSnap /
/// xScope — first click pins edge A, the second click pins edge B,
/// and the readout shows the distance.
///
/// Live preview: after the first click, the in-flight line follows
/// the cursor and snaps live so the user can see the distance before
/// committing with the second click.
@MainActor
@Observable
final class EdgeToEdgeTool: Tool {
    let kind: ToolKind = .edgeToEdge
    let displayName = "Edge to Edge"

    var state: ToolState = ToolState()
    private(set) var isActive: Bool = false

    private var pointA: CGPoint?
    private var snapA: SnapEngine.SnapResult?
    private var current: CGPoint?
    private var snapCurrent: SnapEngine.SnapResult?

    var livePoints: [CGPoint] {
        if let a = pointA, let c = current { return [a, c] }
        if let a = pointA { return [a] }
        return []
    }
    var snapGuides: [(rect: CGRect, kind: SnapEngine.SnapKind)] {
        var out: [(CGRect, SnapEngine.SnapKind)] = []
        if let s = snapA {
            let r = CGRect(x: s.point.x - 4, y: s.point.y - 4, width: 8, height: 8)
            out.append((r, s.kind))
        }
        if let s = snapCurrent {
            let r = CGRect(x: s.point.x - 4, y: s.point.y - 4, width: 8, height: 8)
            out.append((r, s.kind))
        }
        return out
    }

    var liveReadout: ToolReadout {
        guard let a = pointA, let b = current ?? pointA, a != b else {
            return pointA == nil ? ToolReadout(summary: "Click first edge") : ToolReadout(summary: "Click second edge")
        }
        let d = Geometry.distance(a, b)
        var fields: [(String, String)] = [("Edge→Edge", "\(format(d)) pt")]
        if let la = snapA?.elementLabel, !la.isEmpty { fields.append(("A", la)) }
        if let lb = snapCurrent?.elementLabel, !lb.isEmpty { fields.append(("B", lb)) }
        return ToolReadout(summary: "Edge→Edge \(format(d)) pt", fields: fields)
    }

    func activate() { isActive = true }
    func deactivate() { isActive = false; reset() }
    func reset() {
        pointA = nil; current = nil
        snapA = nil; snapCurrent = nil
        state = ToolState()
    }

    func mouseDown(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        let s = OverlayState.shared.snapEnabled ? SnapEngine.shared.snap(point) : nil
        let p = s?.point ?? point
        if pointA == nil {
            pointA = p
            snapA = s
            state.isDragging = true
        } else {
            // Second click commits. The snapped edge B is `p`/`s`.
            current = p
            snapCurrent = s
            commit()
        }
    }

    func mouseDragged(to point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        guard pointA != nil else { return }
        let s = OverlayState.shared.snapEnabled ? SnapEngine.shared.snap(point) : nil
        current = s?.point ?? point
        snapCurrent = s
    }

    func mouseUp(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        // mouseDown already handled the commit on the second click;
        // mouseUp is a no-op for the second click. For the first
        // click, drag has been tracking the in-flight line, so we
        // just clear the dragging flag.
        if pointA != nil, current == nil {
            state.isDragging = false
        }
    }

    func mouseMoved(to point: CGPoint) {
        guard pointA != nil else { return }
        let s = OverlayState.shared.snapEnabled ? SnapEngine.shared.snap(point) : nil
        current = s?.point ?? point
        snapCurrent = s
    }

    func keyDown(_ key: KeyStroke) {
        if case .escape = key.key { reset() }
    }

    private func commit() {
        guard let a = pointA, let b = current else { return }
        let d = Geometry.distance(a, b)
        let summary: String
        let la = snapA?.elementLabel
        let lb = snapCurrent?.elementLabel
        if let la, let lb, !la.isEmpty, !lb.isEmpty, la != lb {
            summary = String(format: "Edge→Edge %.0f pt  (%@ ↔ %@)", d, la, lb)
        } else {
            summary = String(format: "Edge→Edge %.0f pt", d)
        }
        let m = Measurement(kind: .edgeToEdge, label: summary, points: [a, b])
        state.lastCommitted = m
        HistoryStore.shared.commit(m)
        OverlayState.shared.measurements.append(m)
        // Reset for the next measurement, but keep the just-committed
        // geometry visible until the user moves the cursor away.
        reset()
    }

    private func format(_ v: CGFloat) -> String { String(format: "%.1f", Double(v)) }
}
