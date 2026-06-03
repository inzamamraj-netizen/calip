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
    func reset() { anchor = nil; current = nil; state = ToolState(); snapResult = nil }

    func mouseDown(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        let a = snapped(point)
        #if DEBUG
        let logger = Logger(subsystem: "com.calip.app", category: "Ruler")
        logger.debug("down input=\(String(format: "(%.0f, %.0f)", point.x, point.y), privacy: .public) anchor=\(String(format: "(%.0f, %.0f)", a.x, a.y), privacy: .public) snapped=\(self.snapResult != nil ? "yes" : "no", privacy: .public)")
        #endif
        anchor = a
        current = anchor
        state.isDragging = true
    }

    func mouseDragged(to point: CGPoint, modifiers: NSEvent.ModifierFlags) {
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
        if let a = anchor, let b = current {
            let m = Measurement(
                kind: .ruler,
                label: String(format: "Ruler %.0f pt", Geometry.distance(a, b)),
                points: [a, b],
                extras: ["rotation": Double(rotation)]
            )
            state.lastCommitted = m
            HistoryStore.shared.commit(m)
            OverlayState.shared.measurements.append(m)
        }
        state.isDragging = false
        snapResult = nil
    }

    func mouseMoved(to point: CGPoint) {
        // Once an anchor is set (mouseDown fired), track the cursor so
        // the live ruler line follows the mouse even before a drag.
        // Without this, the second endpoint only updates while the
        // left button is held, which feels disconnected.
        if anchor != nil { current = snapped(point) }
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
