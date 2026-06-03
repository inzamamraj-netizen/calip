import AppKit
import CoreGraphics
import Observation

/// Unified snap target. Given a candidate point, returns the nearest
/// snap point within a tolerance. Sources:
/// 1. Accessibility windows + their child element edges (corners +
///    edge midpoints — was just the center, now full edge surface so
///    snap-to-element-edge is the headline UX)
/// 2. Vision-detected rectangles
/// 3. Screen edges
@MainActor
@Observable
final class SnapEngine {
    static let shared = SnapEngine()

    /// Maximum distance (in points) at which a candidate snaps to a target.
    var tolerance: CGFloat = 8

    private init() {}

    enum SnapKind: Sendable {
        case screenEdge
        case windowEdge(String)        // owner name
        case windowCenter(String)
        case childEdge(String)         // owner name (the element's parent window)
        case childCenter(String)
        case visionRect
    }

    struct SnapResult: Sendable {
        let point: CGPoint
        let kind: SnapKind
        /// If the snap target is an accessibility element (window or
        /// child), the most descriptive label for that element — the
        /// title, then label, then identifier, in that order. Used by
        /// the tool readout ("Snapped to: OK button"). Nil for screen
        /// edges and vision rects.
        let elementLabel: String?
    }

    /// Returns a snapped point if one is within tolerance, otherwise nil.
    /// `point` is in **screen-local** coords (Y-up, origin at the
    /// panel's screen bottom-left) — the same coord system the `Tool`
    /// protocol uses. The returned `SnapResult.point` is also in
    /// screen-local coords so the tool can use it directly without a
    /// second conversion.
    ///
    /// The targets collected from `AccessibilityEngine.windows` and the
    /// screen edges are in **global** coords (origin at the primary
    /// screen's bottom-left). We convert the input to global for the
    /// distance check, then convert the chosen target back to local
    /// before returning so the caller doesn't need to know which
    /// coord system the targets came from.
    ///
    /// When two snap targets are equidistant from the candidate, the
    /// smaller (more specific) element wins — a child-edge snap beats
    /// a window-edge snap, which beats a screen-edge snap. This makes
    /// "snap to the button" beat "snap to the window containing it"
    /// when both are within tolerance.
    func snap(_ point: CGPoint, in screen: NSScreen? = nil) -> SnapResult? {
        let screen = screen ?? CoordinateSpace.screen(at: point) ?? NSScreen.main!
        let origin = screen.frame.origin
        let globalPoint = CGPoint(x: point.x + origin.x, y: point.y + origin.y)
        let allTargets = collectTargets(in: screen)
        var best: (Target, distance: CGFloat)?
        for target in allTargets {
            let d = hypot(target.point.x - globalPoint.x, target.point.y - globalPoint.y)
            guard d <= tolerance else { continue }
            if best == nil {
                best = (target, d)
            } else {
                // Prefer the more specific (smaller = deeper) element at
                // the same distance; otherwise prefer the closer one.
                let preferByDistance = d < best!.distance - 0.001
                let preferBySpecificity = abs(d - best!.distance) < 0.001
                    && target.specificity > best!.0.specificity
                if preferByDistance || preferBySpecificity {
                    best = (target, d)
                }
            }
        }
        if let best {
            // Convert the winning target's GLOBAL point back to LOCAL
            // so the result is in the same coord system as the input.
            // Without this, on any non-primary screen, the tool would
            // treat a global point as a local point and the snapped
            // endpoint would land at a wildly wrong on-screen position.
            let local = CGPoint(x: best.0.point.x - origin.x,
                                y: best.0.point.y - origin.y)
            return SnapResult(
                point: local,
                kind: best.0.kind,
                elementLabel: best.0.label
            )
        }
        return nil
    }

    private struct Target {
        let point: CGPoint
        let kind: SnapKind
        let label: String?
        /// Higher = more specific. Used to break ties when two
        /// candidates are equidistant. 0 = screen, 1 = window edge,
        /// 2 = child edge / center.
        let specificity: Int
    }

    private func collectTargets(in screen: NSScreen) -> [Target] {
        var out: [Target] = []
        // Screen edges
        let f = screen.frame
        let corners: [CGPoint] = [
            CGPoint(x: f.minX, y: f.minY), CGPoint(x: f.maxX, y: f.minY),
            CGPoint(x: f.minX, y: f.maxY), CGPoint(x: f.maxX, y: f.maxY)
        ]
        out.append(contentsOf: corners.map { Target(point: $0, kind: .screenEdge, label: nil, specificity: 0) })
        // Edge midpoints
        out.append(Target(point: CGPoint(x: f.midX, y: f.minY), kind: .screenEdge, label: nil, specificity: 0))
        out.append(Target(point: CGPoint(x: f.midX, y: f.maxY), kind: .screenEdge, label: nil, specificity: 0))
        out.append(Target(point: CGPoint(x: f.minX, y: f.midY), kind: .screenEdge, label: nil, specificity: 0))
        out.append(Target(point: CGPoint(x: f.maxX, y: f.midY), kind: .screenEdge, label: nil, specificity: 0))

        // Accessibility windows
        for win in AccessibilityEngine.shared.windows {
            let r = win.frame
            // Corners
            for c in [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                      CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY)] {
                out.append(Target(point: c, kind: .windowEdge(win.ownerName), label: win.ownerName, specificity: 1))
            }
            // Edge midpoints
            for m in [CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.midX, y: r.maxY),
                      CGPoint(x: r.minX, y: r.midY), CGPoint(x: r.maxX, y: r.midY)] {
                out.append(Target(point: m, kind: .windowEdge(win.ownerName), label: win.ownerName, specificity: 1))
            }
            // Center
            out.append(Target(point: CGPoint(x: r.midX, y: r.midY),
                               kind: .windowCenter(win.ownerName), label: win.ownerName, specificity: 1))
            // Child edges: 4 corners + 4 edge midpoints per child rect
            // (was just the center). The elementLabel passed to the
            // snap result is the child's display name, so the readout
            // can say "snapped to: OK" instead of "snapped to: Alert".
            for c in win.children {
                let displayName = c.title ?? c.label ?? c.identifier ?? c.role ?? "element"
                for p in [CGPoint(x: c.frame.minX, y: c.frame.minY),
                          CGPoint(x: c.frame.maxX, y: c.frame.minY),
                          CGPoint(x: c.frame.minX, y: c.frame.maxY),
                          CGPoint(x: c.frame.maxX, y: c.frame.maxY),
                          CGPoint(x: c.frame.midX, y: c.frame.minY),
                          CGPoint(x: c.frame.midX, y: c.frame.maxY),
                          CGPoint(x: c.frame.minX, y: c.frame.midY),
                          CGPoint(x: c.frame.maxX, y: c.frame.midY)] {
                    out.append(Target(point: p, kind: .childEdge(win.ownerName), label: displayName, specificity: 2))
                }
                // Child center (less specific than an edge — only
                // useful when nothing closer is in range).
                out.append(Target(point: CGPoint(x: c.frame.midX, y: c.frame.midY),
                                   kind: .childCenter(win.ownerName), label: displayName, specificity: 2))
            }
        }

        // Vision rectangles
        for d in VisionEngine.shared.detected {
            let g = VisionEngine.shared.globalRect(for: d, on: screen)
            for p in [CGPoint(x: g.minX, y: g.minY), CGPoint(x: g.maxX, y: g.minY),
                      CGPoint(x: g.minX, y: g.maxY), CGPoint(x: g.maxX, y: g.maxY),
                      CGPoint(x: g.midX, y: g.midY)] {
                out.append(Target(point: p, kind: .visionRect, label: nil, specificity: 1))
            }
        }
        return out
    }
}
