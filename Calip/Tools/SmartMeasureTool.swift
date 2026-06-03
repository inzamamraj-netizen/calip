import Foundation
import AppKit
import CoreGraphics
import Observation

/// PixelSnap-style **hover auto-measure**. With zero clicks, it resolves
/// the UI element under the cursor (via `AccessibilityEngine`, with a
/// Vision-rectangle fallback), reports its `W × H`, and measures the
/// gap from each of its four edges to the nearest neighboring element
/// edge (or the screen edge when nothing is closer).
///
/// Like `GapTool`, the live work happens in `livePoints` / `liveReadout`
/// — both run on every canvas redraw, which is driven by the 30 Hz
/// cursor poll feeding `OverlayState.cursorGlobal`. So the measurement
/// is always live, even when the cursor is momentarily still. A click
/// commits the current element's size + gaps to history.
///
/// ## livePoints encoding
/// The `Tool` protocol only exposes a flat `[CGPoint]`. To carry both
/// the element box and its gap segments through that single channel,
/// `SmartMeasureTool` packs them as:
///
/// - `[0]` = box bottom-left corner (minX, minY), global Cocoa points
/// - `[1]` = box top-right corner (maxX, maxY)
/// - `[2...]` = gap segments, two points each (from element edge → neighbor)
///
/// `ToolsCanvas`'s `.smart` case decodes this layout. An empty array
/// means "no element under the cursor".
@MainActor
@Observable
final class SmartMeasureTool: Tool {
    let kind: ToolKind = .smart
    let displayName = "Smart"

    var state: ToolState = ToolState()
    private(set) var isActive: Bool = false

    /// Cached result of the most recent live computation, so `mouseDown`
    /// commits exactly what the user currently sees.
    private var lastBox: CGRect?
    private var lastGaps: [Gap] = []
    private var lastLabel: String?

    struct Gap: Sendable {
        let from: CGPoint
        let to: CGPoint
        var distance: CGFloat { hypot(to.x - from.x, to.y - from.y) }
    }

    var livePoints: [CGPoint] {
        recompute()
        guard let box = lastBox else { return [] }
        var pts: [CGPoint] = [
            CGPoint(x: box.minX, y: box.minY),
            CGPoint(x: box.maxX, y: box.maxY)
        ]
        for g in lastGaps { pts.append(g.from); pts.append(g.to) }
        return pts
    }

    var snapGuides: [(rect: CGRect, kind: SnapEngine.SnapKind)] { [] }

    var liveReadout: ToolReadout {
        recompute()
        guard let box = lastBox else {
            return ToolReadout(summary: "Hover any element")
        }
        var fields: [(String, String)] = [
            ("Size", String(format: "%.0f × %.0f pt", box.width, box.height))
        ]
        if let l = lastLabel { fields.insert(("Element", l), at: 0) }
        for g in lastGaps {
            fields.append((edgeName(for: g, in: box), String(format: "%.0f pt", g.distance)))
        }
        return ToolReadout(
            summary: String(format: "%.0f × %.0f pt", box.width, box.height),
            fields: fields
        )
    }

    func activate() {
        isActive = true
        // The Vision fallback (and color sampling) need live frames, so make
        // sure ScreenCaptureKit is streaming even if the user hasn't toggled
        // measure mode.
        Task { await CaptureEngine.shared.start() }
    }
    func deactivate() {
        isActive = false
        reset()
        // Only stop capture if measure mode isn't also using it.
        if !OverlayState.shared.isMeasureMode { CaptureEngine.shared.stop() }
    }

    /// Throttle for kicking off Vision rectangle detection (≤ ~5 Hz).
    private var lastVisionKick = Date.distantPast

    func reset() {
        lastBox = nil; lastGaps = []; lastLabel = nil
        state = ToolState()
    }

    func mouseDown(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        recompute()
        guard let box = lastBox else { return }
        var label = String(format: "Element %.0f × %.0f pt", box.width, box.height)
        if let l = lastLabel { label = "\(l) — \(label)" }
        // Commit the box corners + each gap segment so an export carries
        // the full geometry the user saw.
        var pts: [CGPoint] = [
            CGPoint(x: box.minX, y: box.minY),
            CGPoint(x: box.maxX, y: box.maxY)
        ]
        for g in lastGaps { pts.append(g.from); pts.append(g.to) }
        let m = Measurement(kind: .smart, label: label, points: pts)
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

    private func recompute() {
        let global = OverlayState.shared.cursorGlobal

        // Keep Vision rectangle detection fresh (throttled) so the fallback
        // has data for elements Accessibility can't see — desktop widgets,
        // custom-drawn or web UI, etc.
        let now = Date()
        if now.timeIntervalSince(lastVisionKick) > 0.2 {
            lastVisionKick = now
            Task { await VisionEngine.shared.detect(around: global) }
        }

        // Resolve the element under the cursor. Prefer Accessibility (it
        // has precise frames + labels); fall back to a Vision-detected
        // rectangle that contains the cursor.
        guard let resolved = resolveElement(at: global) else {
            lastBox = nil; lastGaps = []; lastLabel = nil
            return
        }
        let box = resolved.frame
        lastBox = box
        lastLabel = resolved.label
        lastGaps = computeGaps(for: box, excludingID: resolved.id, around: global)
    }

    private struct Resolved { let frame: CGRect; let label: String?; let id: String? }

    private func resolveElement(at global: CGPoint) -> Resolved? {
        guard let screen = CoordinateSpace.screen(at: global) else { return nil }

        // Reject near-fullscreen candidates. The Finder desktop, the wallpaper
        // window, and root container views all "contain" the cursor but aren't
        // what the user is pointing at — without this guard the Smart tool
        // snaps to a giant box covering the whole screen.
        let sf = screen.frame
        let screenArea = sf.width * sf.height
        func tooBig(_ r: CGRect) -> Bool {
            r.width  > sf.width  * 0.90 ||
            r.height > sf.height * 0.85 ||
            r.width * r.height > screenArea * 0.55
        }

        // 1) Accessibility — the smallest element containing the cursor, as
        //    long as it isn't an oversized container.
        if let info = AccessibilityEngine.shared.element(at: global), !tooBig(info.frame) {
            let label = info.title ?? info.label ?? info.identifier ?? info.role
            return Resolved(frame: info.frame, label: label.map(strippingAX), id: info.id)
        }

        // 2) Vision fallback — the smallest detected on-screen rectangle that
        //    contains the cursor and isn't oversized. Catches what AX can't
        //    see (desktop widgets, custom-drawn UI, web content).
        let containing = VisionEngine.shared.detected
            .map { VisionEngine.shared.globalRect(for: $0, on: screen) }
            .filter { $0.contains(global) && !tooBig($0) }
            .min(by: { $0.width * $0.height < $1.width * $1.height })
        if let r = containing {
            return Resolved(frame: r, label: "Detected element", id: nil)
        }
        return nil
    }

    /// For each of the four edges, the gap to the nearest neighboring
    /// element edge that overlaps on the perpendicular axis, falling
    /// back to the screen edge.
    private func computeGaps(for box: CGRect, excludingID: String?, around global: CGPoint) -> [Gap] {
        let neighbors = AccessibilityEngine.shared
            .nearestElements(to: CGPoint(x: box.midX, y: box.midY), count: 24, maxDistance: 1200)
            .filter { $0.info.id != excludingID && !$0.info.frame.contains(CGPoint(x: box.midX, y: box.midY)) }
            .map { $0.info.frame }

        let screenFrame = (CoordinateSpace.screen(at: global) ?? NSScreen.main)?.frame ?? .zero

        var gaps: [Gap] = []

        // RIGHT
        if let g = gap(
            origin: CGPoint(x: box.maxX, y: box.midY),
            candidates: neighbors.filter { $0.minX >= box.maxX - 0.5 && verticallyOverlaps($0, box) }.map { $0.minX },
            screenEdge: screenFrame.maxX,
            axis: .horizontal, sign: 1, box: box
        ) { gaps.append(g) }

        // LEFT
        if let g = gap(
            origin: CGPoint(x: box.minX, y: box.midY),
            candidates: neighbors.filter { $0.maxX <= box.minX + 0.5 && verticallyOverlaps($0, box) }.map { $0.maxX },
            screenEdge: screenFrame.minX,
            axis: .horizontal, sign: -1, box: box
        ) { gaps.append(g) }

        // UP (larger Y in Cocoa)
        if let g = gap(
            origin: CGPoint(x: box.midX, y: box.maxY),
            candidates: neighbors.filter { $0.minY >= box.maxY - 0.5 && horizontallyOverlaps($0, box) }.map { $0.minY },
            screenEdge: screenFrame.maxY,
            axis: .vertical, sign: 1, box: box
        ) { gaps.append(g) }

        // DOWN
        if let g = gap(
            origin: CGPoint(x: box.midX, y: box.minY),
            candidates: neighbors.filter { $0.maxY <= box.minY + 0.5 && horizontallyOverlaps($0, box) }.map { $0.maxY },
            screenEdge: screenFrame.minY,
            axis: .vertical, sign: -1, box: box
        ) { gaps.append(g) }

        return gaps
    }

    private enum Axis { case horizontal, vertical }

    /// Build a gap segment from `origin` outward along `axis` in the
    /// direction of `sign` to the nearest candidate coordinate, or to the
    /// screen edge if no candidate exists. Returns nil for zero/negative
    /// gaps (the neighbor touches or overlaps the box).
    private func gap(origin: CGPoint, candidates: [CGFloat], screenEdge: CGFloat, axis: Axis, sign: CGFloat, box: CGRect) -> Gap? {
        // Pick the nearest candidate in the outward direction; else the screen edge.
        let target: CGFloat
        if sign > 0 {
            target = candidates.filter { $0 >= (axis == .horizontal ? box.maxX : box.maxY) }.min() ?? screenEdge
        } else {
            target = candidates.filter { $0 <= (axis == .horizontal ? box.minX : box.minY) }.max() ?? screenEdge
        }
        let to: CGPoint
        switch axis {
        case .horizontal: to = CGPoint(x: target, y: origin.y)
        case .vertical:   to = CGPoint(x: origin.x, y: target)
        }
        let d = hypot(to.x - origin.x, to.y - origin.y)
        guard d > 1 else { return nil }
        return Gap(from: origin, to: to)
    }

    private func verticallyOverlaps(_ a: CGRect, _ b: CGRect) -> Bool {
        a.minY < b.maxY && a.maxY > b.minY
    }
    private func horizontallyOverlaps(_ a: CGRect, _ b: CGRect) -> Bool {
        a.minX < b.maxX && a.maxX > b.minX
    }

    private func edgeName(for g: Gap, in box: CGRect) -> String {
        if abs(g.from.x - box.maxX) < 0.5 { return "Right gap" }
        if abs(g.from.x - box.minX) < 0.5 { return "Left gap" }
        if abs(g.from.y - box.maxY) < 0.5 { return "Top gap" }
        return "Bottom gap"
    }

    private func strippingAX(_ s: String) -> String {
        s.hasPrefix("AX") ? String(s.dropFirst(2)) : s
    }
}
