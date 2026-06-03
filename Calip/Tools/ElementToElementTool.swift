import Foundation
import AppKit
import CoreGraphics
import Observation

/// Smart distance: two clicks, each on a different UI element. The
/// measurement is between the nearest edge of element A to the click
/// and the nearest edge of element B to the click. This is the
/// "button-to-button spacing" / "icon-to-icon gap" mode — useful for
/// measuring the distance between two named controls in a UI mockup
/// or screenshot.
///
/// Difference from `EdgeToEdgeTool`: this tool only considers UI
/// elements (children of accessibility windows). It does **not** snap
/// to screen or window edges, so a click in empty space does not
/// produce a measurement. The live readout shows the element under
/// each click point as confirmation.
@MainActor
@Observable
final class ElementToElementTool: Tool {
    let kind: ToolKind = .elementToElement
    let displayName = "Element to Element"

    var state: ToolState = ToolState()
    private(set) var isActive: Bool = false

    private var pointA: CGPoint?
    private var elementA: AccessibilityEngine.ElementInfo?
    private var current: CGPoint?
    private var elementCurrent: AccessibilityEngine.ElementInfo?

    var livePoints: [CGPoint] {
        if let a = pointA, let c = current { return [a, c] }
        if let a = pointA { return [a] }
        return []
    }
    var snapGuides: [(rect: CGRect, kind: SnapEngine.SnapKind)] { [] }

    var liveReadout: ToolReadout {
        guard let a = pointA, let b = current ?? pointA, a != b else {
            return pointA == nil ? ToolReadout(summary: "Click first element") : ToolReadout(summary: "Click second element")
        }
        let d = Geometry.distance(a, b)
        var fields: [(String, String)] = [("Element→Element", "\(format(d)) pt")]
        if let la = displayName(elementA) { fields.append(("A", la)) }
        if let lb = displayName(elementCurrent) { fields.append(("B", lb)) }
        return ToolReadout(summary: "Element→Element \(format(d)) pt", fields: fields)
    }

    func activate() { isActive = true }
    func deactivate() { isActive = false; reset() }
    func reset() {
        pointA = nil; current = nil
        elementA = nil; elementCurrent = nil
        state = ToolState()
    }

    func mouseDown(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        // Find the element under the click AND the nearest edge of
        // that element to the click. If no element is under the
        // cursor (click in empty space), we refuse to commit so the
        // user gets clear feedback that this tool needs an element
        // hit.
        guard let (element, edgePoint) = findElementEdge(near: point) else { return }
        if pointA == nil {
            pointA = edgePoint
            elementA = element
            state.isDragging = true
        } else {
            current = edgePoint
            elementCurrent = element
            commit()
        }
    }

    func mouseDragged(to point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        guard pointA != nil else { return }
        if let (element, edgePoint) = findElementEdge(near: point) {
            current = edgePoint
            elementCurrent = element
        }
    }

    func mouseUp(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        if pointA != nil, current == nil {
            state.isDragging = false
        }
    }

    func mouseMoved(to point: CGPoint) {
        guard pointA != nil else { return }
        if let (element, edgePoint) = findElementEdge(near: point) {
            current = edgePoint
            elementCurrent = element
        }
    }

    func keyDown(_ key: KeyStroke) {
        if case .escape = key.key { reset() }
    }

    // MARK: - Helpers

    /// Resolve the click point to an element + the point on the
    /// element's edge nearest the click. Returns nil if no element
    /// is within `maxDistance` of the click (so the user can see the
    /// tool "rejects" empty-space clicks).
    private func findElementEdge(near globalPoint: CGPoint, maxDistance: CGFloat = 40) -> (AccessibilityEngine.ElementInfo, CGPoint)? {
        // Prefer an element the click is *inside* of (distance 0).
        // If none, fall back to the nearest element within
        // `maxDistance`.
        let inside = AccessibilityEngine.shared.element(at: globalPoint)
        if let inside {
            let edge = AccessibilityEngine.closestPoint(in: inside.frame, to: globalPoint)
            return (inside, edge)
        }
        let nearby = AccessibilityEngine.shared.nearestElements(to: globalPoint, count: 1, maxDistance: maxDistance)
        if let first = nearby.first {
            return (first.info, first.nearestPoint)
        }
        return nil
    }

    private func displayName(_ info: AccessibilityEngine.ElementInfo?) -> String? {
        guard let info else { return nil }
        if let t = info.title, !t.isEmpty { return t }
        if let l = info.label, !l.isEmpty { return l }
        if let id = info.identifier, !id.isEmpty { return id }
        if let r = info.role { return r }
        return nil
    }

    private func commit() {
        guard let a = pointA, let b = current else { return }
        let d = Geometry.distance(a, b)
        let summary: String
        let la = displayName(elementA)
        let lb = displayName(elementCurrent)
        if let la, let lb, la != lb {
            summary = String(format: "Element→Element %.0f pt  (%@ ↔ %@)", d, la, lb)
        } else {
            summary = String(format: "Element→Element %.0f pt", d)
        }
        let m = Measurement(kind: .elementToElement, label: summary, points: [a, b])
        state.lastCommitted = m
        HistoryStore.shared.commit(m)
        OverlayState.shared.measurements.append(m)
        reset()
    }

    private func format(_ v: CGFloat) -> String { String(format: "%.1f", Double(v)) }
}
