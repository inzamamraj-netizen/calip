import Foundation
import AppKit
import CoreGraphics
import Observation

@MainActor
@Observable
final class CircleTool: Tool {
    let kind: ToolKind = .circle
    let displayName = "Circle / Ellipse"
    var state: ToolState = ToolState()
    private(set) var isActive: Bool = false

    private var anchor: CGPoint?
    private var current: CGPoint?
    private var snapResult: SnapEngine.SnapResult?

    var livePoints: [CGPoint] { [anchor, current].compactMap { $0 } }
    var snapGuides: [(rect: CGRect, kind: SnapEngine.SnapKind)] {
        guard let snapResult else { return [] }
        let r = CGRect(x: snapResult.point.x - 4, y: snapResult.point.y - 4, width: 8, height: 8)
        return [(r, snapResult.kind)]
    }

    var liveReadout: ToolReadout {
        guard let a = anchor, let b = current else { return ToolReadout() }
        let r = Geometry.rect(from: a, to: b)
        let radius = Geometry.circleRadius(of: r)
        let isEllipse = r.width != r.height
        if isEllipse {
            return ToolReadout(
                summary: "⌀ \(format(Geometry.diameter(of: r))) pt",
                fields: [
                    ("Width", "\(format(r.width)) pt"),
                    ("Height", "\(format(r.height)) pt"),
                    ("Area", "\(format(Geometry.ellipseArea(of: r))) pt²"),
                    ("Circumference", "\(format(Geometry.ellipseCircumference(of: r))) pt"),
                    ("Aspect", String(format: "%.2f", Double(Geometry.aspectRatio(of: r)))),
                    ("Center", String(format: "(%.0f, %.0f)", r.midX, r.midY))
                ]
            )
        } else {
            return ToolReadout(
                summary: "⌀ \(format(2 * radius)) pt",
                fields: [
                    ("Radius", "\(format(radius)) pt"),
                    ("Diameter", "\(format(2 * radius)) pt"),
                    ("Circumference", "\(format(Geometry.circumference(of: r))) pt"),
                    ("Area", "\(format(Geometry.circleArea(of: r))) pt²"),
                    ("Center", String(format: "(%.0f, %.0f)", r.midX, r.midY))
                ]
            )
        }
    }

    func activate() { isActive = true }
    func deactivate() { isActive = false; reset() }
    func reset() { anchor = nil; current = nil; state = ToolState(); snapResult = nil }

    func mouseDown(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        anchor = snapped(point)
        current = anchor
        state.isDragging = true
    }

    func mouseDragged(to point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        var p = snapped(point)
        if modifiers.contains(.shift), let a = anchor {
            let dx = p.x - a.x, dy = p.y - a.y
            let s = max(abs(dx), abs(dy))
            p = CGPoint(x: a.x + s * (dx < 0 ? -1 : 1), y: a.y + s * (dy < 0 ? -1 : 1))
        }
        current = p
    }

    func mouseUp(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        if let a = anchor, let b = current {
            let m = Measurement(kind: .circle, label: "Circle", points: [a, b])
            state.lastCommitted = m
            HistoryStore.shared.commit(m)
            OverlayState.shared.measurements.append(m)
        }
        state.isDragging = false
        snapResult = nil
    }

    func mouseMoved(to point: CGPoint) {
        if anchor != nil { current = snapped(point) }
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
