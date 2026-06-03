import Foundation
import AppKit
import CoreGraphics
import Observation

/// Smart measurement: the **gap** between the two UI elements nearest
/// to the cursor. No clicks required to *see* the gap — the tool
/// polls `OverlayState.cursorGlobal` and re-queries
/// `AccessibilityEngine` on every frame the canvas redraws. The
/// readout shows the live gap distance; the first click commits the
/// current pair to history, the second click commits another pair, etc.
///
/// The polling pattern is identical to `MagnifierTool` (which also
/// reads `state.cursorGlobal` in its `liveReadout` / `livePoints`):
/// the `Tool` doesn't observe the cursor itself, but the canvas does
/// (via `OverlayView`'s `OverlayState` environment), so the chain
/// `cursor → OverlayView re-render → ToolsCanvas → tool.livePoints`
/// runs on every cursor tick. We do the work in `livePoints` /
/// `liveReadout` rather than `mouseMoved` so the measurement is
/// always visible, even when the user is not actively moving the
/// mouse.
@MainActor
@Observable
final class GapTool: Tool {
    let kind: ToolKind = .gap
    let displayName = "Gap"

    var state: ToolState = ToolState()
    private(set) var isActive: Bool = false

    /// The two element edge points the live readout is measuring
    /// between. Stored so `mouseDown` can commit them, and so the
    /// canvas can render the same data via `livePoints`.
    private var liveA: CGPoint?
    private var liveB: CGPoint?
    private var liveLabelA: String?
    private var liveLabelB: String?

    var livePoints: [CGPoint] {
        let pts = computeLivePoints()
        return [pts.0, pts.1].compactMap { $0 }
    }
    var snapGuides: [(rect: CGRect, kind: SnapEngine.SnapKind)] { [] }

    var liveReadout: ToolReadout {
        let (a, b, la, lb) = computeLiveReadout()
        guard let a, let b else {
            return ToolReadout(summary: "Hover over a gap")
        }
        let d = Geometry.distance(a, b)
        return ToolReadout(
            summary: "Gap \(format(d)) pt",
            fields: [
                ("Gap", "\(format(d)) pt"),
                ("A", la ?? "—"),
                ("B", lb ?? "—")
            ]
        )
    }

    func activate() { isActive = true }
    func deactivate() { isActive = false; reset() }
    func reset() {
        liveA = nil; liveB = nil
        liveLabelA = nil; liveLabelB = nil
        state = ToolState()
    }

    func mouseDown(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        // Re-evaluate at the exact click point so the committed
        // measurement is precise even if the cursor moved between
        // frames. The element labels are baked into the label string
        // since `Measurement.extras` is `[String: Double]` (no
        // strings) — the distance is the most useful bit anyway.
        let (a, b, la, lb) = computeLiveReadout()
        guard let a, let b else { return }
        let d = Geometry.distance(a, b)
        let summary: String
        if let la, let lb, la != lb {
            summary = String(format: "Gap %.0f pt  (%@ ↔ %@)", d, la, lb)
        } else {
            summary = String(format: "Gap %.0f pt", d)
        }
        let m = Measurement(kind: .gap, label: summary, points: [a, b])
        state.lastCommitted = m
        HistoryStore.shared.commit(m)
        OverlayState.shared.measurements.append(m)
    }

    func mouseDragged(to point: CGPoint, modifiers: NSEvent.ModifierFlags) {}
    func mouseUp(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {}
    func mouseMoved(to point: CGPoint) {}

    func keyDown(_ key: KeyStroke) {
        if case .escape = key.key { reset() }
    }

    // MARK: - Live computation

    private func computeLivePoints() -> (CGPoint?, CGPoint?) {
        let (a, b, _, _) = computeLiveReadout()
        return (a, b)
    }

    private func computeLiveReadout() -> (CGPoint?, CGPoint?, String?, String?) {
        let global = OverlayState.shared.cursorGlobal

        // A gap is the empty space BETWEEN two elements that the cursor sits
        // between — not the two "nearest" elements (which, in any real UI, are
        // overlapping/nested containers that both contain the cursor and give a
        // gap of 0). So: drop every element whose frame contains the cursor,
        // then find the closest neighbor on each side whose perpendicular span
        // straddles the cursor, and measure between their facing edges. (Same
        // approach the Smart tool uses.)
        let elems = AccessibilityEngine.shared
            .nearestElements(to: global, count: 80, maxDistance: 2400)
            .map(\.info)
            .filter { !$0.frame.contains(global) }

        func vStraddle(_ f: CGRect) -> Bool { f.minY <= global.y && f.maxY >= global.y }
        func hStraddle(_ f: CGRect) -> Bool { f.minX <= global.x && f.maxX >= global.x }

        // Horizontal gap: nearest element to the left / right of the cursor
        // that shares its row (straddles the cursor vertically).
        let left  = elems.filter { $0.frame.maxX <= global.x && vStraddle($0.frame) }
                         .max { $0.frame.maxX < $1.frame.maxX }
        let right = elems.filter { $0.frame.minX >= global.x && vStraddle($0.frame) }
                         .min { $0.frame.minX < $1.frame.minX }

        // Vertical gap: nearest element below / above (Cocoa Y is up) that
        // shares its column (straddles the cursor horizontally).
        let below = elems.filter { $0.frame.maxY <= global.y && hStraddle($0.frame) }
                         .max { $0.frame.maxY < $1.frame.maxY }
        let above = elems.filter { $0.frame.minY >= global.y && hStraddle($0.frame) }
                         .min { $0.frame.minY < $1.frame.minY }

        typealias Span = (a: CGPoint, b: CGPoint, la: String?, lb: String?, gap: CGFloat)
        var hGap: Span?
        if let l = left, let r = right {
            hGap = (CGPoint(x: l.frame.maxX, y: global.y),
                    CGPoint(x: r.frame.minX, y: global.y),
                    displayName(for: l), displayName(for: r),
                    r.frame.minX - l.frame.maxX)
        }
        var vGap: Span?
        if let lo = below, let hi = above {
            vGap = (CGPoint(x: global.x, y: lo.frame.maxY),
                    CGPoint(x: global.x, y: hi.frame.minY),
                    displayName(for: lo), displayName(for: hi),
                    hi.frame.minY - lo.frame.maxY)
        }

        // Prefer the tighter gap — that's the one the cursor is "in".
        let chosen: Span?
        switch (hGap, vGap) {
        case let (h?, v?): chosen = h.gap <= v.gap ? h : v
        case let (h?, nil): chosen = h
        case let (nil, v?): chosen = v
        default:            chosen = nil
        }

        if let c = chosen {
            liveA = c.a; liveB = c.b; liveLabelA = c.la; liveLabelB = c.lb
            return (c.a, c.b, c.la, c.lb)
        }
        liveA = nil; liveB = nil; liveLabelA = nil; liveLabelB = nil
        return (nil, nil, nil, nil)
    }

    private func displayName(for info: AccessibilityEngine.ElementInfo) -> String {
        if let t = info.title, !t.isEmpty { return t }
        if let l = info.label, !l.isEmpty { return l }
        if let id = info.identifier, !id.isEmpty { return id }
        if let r = info.role { return r }
        return "element"
    }

    private func format(_ v: CGFloat) -> String { String(format: "%.1f", Double(v)) }
}
