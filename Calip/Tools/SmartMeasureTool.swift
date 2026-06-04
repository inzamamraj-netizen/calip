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

    /// Manual region selection. When the user presses and drags, they draw a
    /// rectangle (in global Cocoa points) to constrain detection to an area —
    /// helping the tool lock onto an object/region that hover alone can't
    /// resolve. `regionStart`/`regionCurrent` track the live drag; the gesture
    /// only counts as a region selection once it exceeds `regionThreshold`, so
    /// a plain click still commits the hovered element.
    private var regionStart: CGPoint?
    private var regionCurrent: CGPoint?
    private var isSelectingRegion = false
    private let regionThreshold: CGFloat = 4

    /// The rectangle described by the in-flight drag, in global Cocoa points.
    private var selectionRect: CGRect? {
        guard let a = regionStart, let b = regionCurrent else { return nil }
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y),
                      width: abs(b.x - a.x), height: abs(b.y - a.y))
    }

    struct Gap: Sendable {
        let from: CGPoint
        let to: CGPoint
        var distance: CGFloat { hypot(to.x - from.x, to.y - from.y) }
    }

    var livePoints: [CGPoint] {
        // While drawing a region, show the rectangle the user is dragging
        // instead of the hover box.
        if isSelectingRegion, let r = selectionRect {
            return [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY)]
        }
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
        if isSelectingRegion, let r = selectionRect {
            return ToolReadout(
                summary: String(format: "%.0f × %.0f pt", r.width, r.height),
                fields: [
                    ("Region", String(format: "%.0f × %.0f pt", r.width, r.height)),
                    ("Hint", "Release to measure")
                ]
            )
        }
        recompute()
        guard let box = lastBox else {
            return ToolReadout(summary: "Hover an element, or drag to select a region")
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
        regionStart = nil; regionCurrent = nil; isSelectingRegion = false
        state = ToolState()
    }

    func mouseDown(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        // Begin a potential region drag. We commit on mouseUp: a plain click
        // commits the hovered element, a drag commits the selected region.
        regionStart = OverlayState.shared.cursorGlobal
        regionCurrent = regionStart
        isSelectingRegion = false
    }

    func mouseDragged(to point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        guard let start = regionStart else { return }
        let g = OverlayState.shared.cursorGlobal
        regionCurrent = g
        if hypot(g.x - start.x, g.y - start.y) > regionThreshold {
            isSelectingRegion = true
        }
    }

    func mouseUp(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        let global = OverlayState.shared.cursorGlobal
        defer { regionStart = nil; regionCurrent = nil; isSelectingRegion = false }

        if isSelectingRegion, let r = selectionRect, r.width > 6, r.height > 6 {
            // The user drew a region: snap to the best-matching detected object
            // inside it, or fall back to the drawn rectangle itself.
            let resolved = bestContentMatch(in: r, around: global)
            let box = resolved?.frame ?? r
            lastBox = box
            lastLabel = resolved?.label ?? "Region"
            lastGaps = computeGaps(for: box, excludingID: resolved?.id, around: global)
        } else {
            // Plain click: commit whatever is under the cursor.
            recompute()
        }
        commitCurrent()
    }

    func mouseMoved(to point: CGPoint) {}

    func keyDown(_ key: KeyStroke) {
        if case .escape = key.key { reset() }
    }

    /// Commits `lastBox` + its gap segments to history, using the packed
    /// `livePoints` layout so an export carries the full geometry.
    private func commitCurrent() {
        guard let box = lastBox else { return }
        var label = String(format: "Element %.0f × %.0f pt", box.width, box.height)
        if let l = lastLabel { label = "\(l) — \(label)" }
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

    /// Finds the detected element (Accessibility or Vision) that best fills the
    /// user-drawn `region`, scored by intersection-over-union. Returns nil when
    /// nothing overlaps the region well enough, so the caller falls back to the
    /// drawn rectangle.
    private func bestContentMatch(in region: CGRect, around global: CGPoint) -> Resolved? {
        guard let screen = CoordinateSpace.screen(at: global) else { return nil }
        let regionArea = region.width * region.height
        guard regionArea > 0 else { return nil }

        var best: (score: CGFloat, resolved: Resolved)?
        func consider(_ frame: CGRect, label: String?, id: String?) {
            guard frame.width > 4, frame.height > 4 else { return }
            let inter = region.intersection(frame)
            guard !inter.isNull else { return }
            let interArea = inter.width * inter.height
            let union = regionArea + frame.width * frame.height - interArea
            guard union > 0 else { return }
            let iou = interArea / union
            if best == nil || iou > best!.score {
                best = (iou, Resolved(frame: frame, label: label, id: id))
            }
        }

        // Accessibility elements near the region.
        let reach = max(region.width, region.height) + 200
        for el in AccessibilityEngine.shared.nearestElements(
            to: CGPoint(x: region.midX, y: region.midY), count: 60, maxDistance: reach) {
            let info = el.info
            let label = (info.title ?? info.label ?? info.identifier ?? info.role).map(strippingAX)
            consider(info.frame, label: label, id: info.id)
        }
        // Vision-detected rectangles (catches custom-drawn / web / image content).
        for obs in VisionEngine.shared.detected {
            consider(VisionEngine.shared.globalRect(for: obs, on: screen), label: "Detected element", id: nil)
        }

        // Require a reasonable overlap so we don't snap to something unrelated.
        if let b = best, b.score >= 0.35 { return b.resolved }
        return nil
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
