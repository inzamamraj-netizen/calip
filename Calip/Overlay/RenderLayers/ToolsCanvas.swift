import SwiftUI
import AppKit
import os.log

/// Renders the live geometry of the active tool. Pure function of the
/// controller's current state.
struct ToolsCanvas: View {
    private let logger = Logger(subsystem: "com.calip.app", category: "Canvas")
    @Bindable var controller: ToolController
    let activeTool: ToolKind
    /// The screen this canvas's panel hosts. Used to cull drawing to the
    /// screen the cursor is actually on, so a measurement doesn't get
    /// mirrored onto every monitor (each panel renders an identical
    /// `ToolsCanvas`). nil disables the cull (single-panel / preview).
    var hostScreen: NSScreen? = nil

    @Environment(OverlayState.self) private var state

    var body: some View {
        // Force observation of the active tool's mutable state in the view
        // body. SwiftUI's `Canvas` drawing closure runs during the render
        // pass, not the body evaluation, so reads of `@Observable` tool
        // properties inside the closure do not establish view-level
        // tracking. Reading them here in the body keeps the canvas
        // re-rendering when the tool's points / readout / snap guides
        // change.
        let tool = controller.current
        let points = tool?.livePoints ?? []
        let snapRects = tool?.snapGuides ?? []
        let readout = tool?.liveReadout ?? ToolReadout()
        // Observe the cursor so the cull re-evaluates as the user moves
        // between screens.
        let active = state.activeScreen ?? CoordinateSpace.screen(at: state.cursorGlobal)
        let onThisScreen = hostScreen == nil || active == nil || hostScreen == active
        let accent = activeTool.accentColor

        Canvas { ctx, size in
            guard onThisScreen, let tool else { return }
            drawTool(tool, points: points, accent: accent, in: ctx, size: size)
            drawSnapGuides(snapRects, in: ctx, size: size)
            drawReadout(points: points, readout: readout, accent: accent, in: ctx, size: size)
        }
        .allowsHitTesting(false)
    }

    private func drawTool(_ tool: any Tool, points: [CGPoint], accent: Color, in ctx: GraphicsContext, size: CGSize) {
        guard !points.isEmpty else { return }

        // The tool's `livePoints` are in **screen-local** points per the
        // `Tool` protocol contract (Y-up, origin at the bottom-left of the
        // panel's NSScreen). The Canvas inside `OverlayPanel` is in
        // standard SwiftUI coords (Y-down, origin at top-left). Flip Y.
        func flip(_ pt: CGPoint) -> CGPoint {
            CGPoint(x: pt.x, y: size.height - pt.y)
        }

        let flipped = points.map(flip)
        let stroke = GraphicsContext.Shading.color(accent.opacity(0.95))
        let fill = GraphicsContext.Shading.color(accent.opacity(0.16))

        switch activeTool {
        case .ruler:
            guard flipped.count == 2 else { return }
            let path = Path { p in
                p.move(to: flipped[0])
                p.addLine(to: flipped[1])
            }
            ctx.stroke(path, with: stroke, lineWidth: 1.5)
            drawEndCaps(flipped, accent: accent, in: ctx)
            let len = hypot(points[1].x - points[0].x, points[1].y - points[0].y)
            drawPill(String(format: "%.0f pt", len),
                     at: midpoint(flipped[0], flipped[1]),
                     accent: accent, in: ctx, size: size)
        case .rectangle:
            guard flipped.count == 2 else { return }
            let r = rect(flipped[0], flipped[1])
            ctx.fill(Path(r), with: fill)
            ctx.stroke(Path(r), with: stroke, lineWidth: 1.5)
            let w = abs(points[1].x - points[0].x)
            let h = abs(points[1].y - points[0].y)
            drawPill(String(format: "%.0f", w),
                     at: CGPoint(x: r.midX, y: r.minY - 12), accent: accent, in: ctx, size: size)
            drawPill(String(format: "%.0f", h),
                     at: CGPoint(x: r.minX - 16, y: r.midY), accent: accent, in: ctx, size: size)
        case .circle:
            guard flipped.count == 2 else { return }
            let r = rect(flipped[0], flipped[1])
            ctx.fill(Path(ellipseIn: r), with: fill)
            ctx.stroke(Path(ellipseIn: r), with: stroke, lineWidth: 1.5)
            ctx.stroke(Path(ellipseIn: CGRect(x: r.midX - 3, y: r.midY - 3, width: 6, height: 6)), with: stroke, lineWidth: 1)
        case .distance:
            drawEndCaps(flipped, accent: accent, in: ctx)
            if flipped.count == 2 {
                let path = Path { p in p.move(to: flipped[0]); p.addLine(to: flipped[1]) }
                ctx.stroke(path, with: stroke, lineWidth: 1.5)
                let d = hypot(points[1].x - points[0].x, points[1].y - points[0].y)
                drawPill(String(format: "%.0f pt", d), at: midpoint(flipped[0], flipped[1]),
                         accent: accent, in: ctx, size: size)
            }
        case .angle:
            drawEndCaps(flipped, accent: accent, in: ctx)
            if flipped.count >= 2 {
                let path = Path { p in p.move(to: flipped[0]); p.addLine(to: flipped[1]) }
                ctx.stroke(path, with: stroke, lineWidth: 1.5)
            }
            if flipped.count == 3 {
                let path = Path { p in p.move(to: flipped[1]); p.addLine(to: flipped[2]) }
                ctx.stroke(path, with: stroke, lineWidth: 1.5)
                let r: CGFloat = 28
                let a1 = atan2(flipped[0].y - flipped[1].y, flipped[0].x - flipped[1].x)
                let a2 = atan2(flipped[2].y - flipped[1].y, flipped[2].x - flipped[1].x)
                let path2 = Path { p in
                    p.move(to: flipped[1])
                    p.addArc(center: flipped[1], radius: r, startAngle: .radians(Double(a1)), endAngle: .radians(Double(a2)), clockwise: false)
                }
                ctx.stroke(path2, with: stroke, lineWidth: 1)
            }
        case .gap, .edgeToEdge, .elementToElement:
            // Smart distance tools — same geometry: a line between
            // the two endpoints with end caps.
            drawEndCaps(flipped, accent: accent, in: ctx)
            if flipped.count == 2 {
                let path = Path { p in p.move(to: flipped[0]); p.addLine(to: flipped[1]) }
                ctx.stroke(path, with: stroke, lineWidth: 1.5)
                let d = hypot(points[1].x - points[0].x, points[1].y - points[0].y)
                drawPill(String(format: "%.0f pt", d), at: midpoint(flipped[0], flipped[1]),
                         accent: accent, in: ctx, size: size)
            }
        case .smart:
            drawSmart(points: points, flipped: flipped, accent: accent, in: ctx, size: size)
        case .magnifier:
            // Magnifier is drawn in its own overlay layer; the canvas just
            // shows the crosshair.
            guard let pt = flipped.first else { return }
            let path = Path { p in
                p.move(to: CGPoint(x: pt.x - 12, y: pt.y))
                p.addLine(to: CGPoint(x: pt.x + 12, y: pt.y))
                p.move(to: CGPoint(x: pt.x, y: pt.y - 12))
                p.addLine(to: CGPoint(x: pt.x, y: pt.y + 12))
            }
            ctx.stroke(path, with: stroke, lineWidth: 1)
        }
    }

    /// Decodes `SmartMeasureTool`'s packed `livePoints` layout
    /// (`[boxBL, boxTR, gapFrom, gapTo, …]`) and draws the highlighted
    /// element box with `W × H` pills plus dashed gap lines with distance
    /// labels. `points` are unflipped (Y-up) so dimensions read true;
    /// `flipped` are the canvas-space (Y-down) equivalents.
    private func drawSmart(points: [CGPoint], flipped: [CGPoint], accent: Color, in ctx: GraphicsContext, size: CGSize) {
        guard points.count >= 2 else { return }
        let r = rect(flipped[0], flipped[1])
        ctx.fill(Path(r), with: .color(accent.opacity(0.12)))
        ctx.stroke(Path(roundedRect: r, cornerRadius: 1), with: .color(accent.opacity(0.95)), lineWidth: 1.5)

        let w = abs(points[1].x - points[0].x)
        let h = abs(points[1].y - points[0].y)
        drawPill(String(format: "%.0f", w), at: CGPoint(x: r.midX, y: r.minY - 12),
                 accent: accent, in: ctx, size: size)
        drawPill(String(format: "%.0f", h), at: CGPoint(x: r.minX - 16, y: r.midY),
                 accent: accent, in: ctx, size: size)

        // Gap segments: pairs starting at index 2.
        var i = 2
        let gapStroke = GraphicsContext.Shading.color(.orange.opacity(0.95))
        let dashed = StrokeStyle(lineWidth: 1, dash: [4, 3])
        while i + 1 < points.count {
            let a = flipped[i], b = flipped[i + 1]
            let dist = hypot(points[i + 1].x - points[i].x, points[i + 1].y - points[i].y)
            let path = Path { p in p.move(to: a); p.addLine(to: b) }
            ctx.stroke(path, with: gapStroke, style: dashed)
            // small ticks at each end
            tick(at: a, along: b, in: ctx, color: .orange)
            tick(at: b, along: a, in: ctx, color: .orange)
            drawPill(String(format: "%.0f", dist), at: midpoint(a, b),
                     accent: .orange, in: ctx, size: size)
            i += 2
        }
    }

    private func tick(at p: CGPoint, along other: CGPoint, in ctx: GraphicsContext, color: Color) {
        let dx = other.x - p.x, dy = other.y - p.y
        let len = max(hypot(dx, dy), 0.001)
        // perpendicular unit vector
        let nx = -dy / len, ny = dx / len
        let t: CGFloat = 4
        let path = Path { pth in
            pth.move(to: CGPoint(x: p.x - nx * t, y: p.y - ny * t))
            pth.addLine(to: CGPoint(x: p.x + nx * t, y: p.y + ny * t))
        }
        ctx.stroke(path, with: .color(color), lineWidth: 1)
    }

    private func drawEndCaps(_ pts: [CGPoint], accent: Color, in ctx: GraphicsContext) {
        for pt in pts {
            let r = CGRect(x: pt.x - 3, y: pt.y - 3, width: 6, height: 6)
            ctx.fill(Path(ellipseIn: r), with: .color(accent.opacity(0.2)))
            ctx.stroke(Path(ellipseIn: r), with: .color(accent.opacity(0.95)), lineWidth: 1)
        }
    }

    private func rect(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }
    private func midpoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }

    /// A small rounded label centered at `at`, clamped to stay fully on
    /// screen so it never clips at a panel edge.
    private func drawPill(_ text: String, at point: CGPoint, accent: Color, in ctx: GraphicsContext, size: CGSize) {
        let label = Text(text).font(.system(size: 10, weight: .semibold, design: .monospaced))
        let resolved = ctx.resolve(label)
        let ts = resolved.measure(in: CGSize(width: 200, height: 40))
        let padX: CGFloat = 5, padY: CGFloat = 2
        let w = ts.width + padX * 2, h = ts.height + padY * 2
        var cx = point.x, cy = point.y
        cx = min(max(cx, w / 2 + 2), size.width - w / 2 - 2)
        cy = min(max(cy, h / 2 + 2), size.height - h / 2 - 2)
        let bg = CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h)
        ctx.fill(Path(roundedRect: bg, cornerRadius: 4), with: .color(.black.opacity(0.7)))
        ctx.stroke(Path(roundedRect: bg, cornerRadius: 4), with: .color(accent.opacity(0.6)), lineWidth: 0.5)
        ctx.draw(resolved, at: CGPoint(x: cx, y: cy), anchor: .center)
    }

    private func drawSnapGuides(_ guides: [(rect: CGRect, kind: SnapEngine.SnapKind)], in ctx: GraphicsContext, size: CGSize) {
        for guide in guides {
            let r = guide.rect
            let pt = CGPoint(x: r.midX, y: size.height - r.midY)
            let color: Color
            switch guide.kind {
            case .screenEdge:    color = .yellow
            case .windowEdge, .windowCenter: color = .orange
            case .childEdge, .childCenter:   color = .cyan
            case .visionRect:    color = .green
            }
            let rect = CGRect(x: pt.x - r.width / 2, y: pt.y - r.height / 2, width: r.width, height: r.height)
            switch guide.kind {
            case .childEdge, .childCenter:
                let path = Path { p in
                    p.move(to: CGPoint(x: pt.x, y: pt.y - r.height / 2))
                    p.addLine(to: CGPoint(x: pt.x + r.width / 2, y: pt.y))
                    p.addLine(to: CGPoint(x: pt.x, y: pt.y + r.height / 2))
                    p.addLine(to: CGPoint(x: pt.x - r.width / 2, y: pt.y))
                    p.closeSubpath()
                }
                ctx.fill(path, with: .color(color.opacity(0.85)))
                ctx.stroke(path, with: .color(color), lineWidth: 1)
            default:
                ctx.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(color.opacity(0.85)))
                ctx.stroke(Path(roundedRect: rect, cornerRadius: 1), with: .color(color), lineWidth: 1)
            }
        }
    }

    private func drawReadout(points: [CGPoint], readout: ToolReadout, accent: Color, in ctx: GraphicsContext, size: CGSize) {
        guard !readout.isEmpty, let last = points.last else { return }
        let anchor = CGPoint(x: last.x + 16, y: size.height - last.y - 16)
        let text = Text(readout.summary).font(.system(size: 11, weight: .semibold, design: .monospaced))
        let resolved = ctx.resolve(text)
        let textSize = resolved.measure(in: CGSize(width: 400, height: 100))
        let w = textSize.width + 12, h = textSize.height + 8
        // Clamp so the readout never runs off the panel edge.
        var x = anchor.x
        var y = anchor.y - h
        x = min(max(x, 4), size.width - w - 4)
        y = min(max(y, 4), size.height - h - 4)
        let bgRect = CGRect(x: x, y: y, width: w, height: h)
        ctx.fill(Path(roundedRect: bgRect, cornerRadius: 5), with: .color(.black.opacity(0.62)))
        ctx.stroke(Path(roundedRect: bgRect, cornerRadius: 5), with: .color(accent.opacity(0.5)), lineWidth: 0.5)
        ctx.draw(resolved, at: CGPoint(x: bgRect.midX, y: bgRect.midY), anchor: .center)
    }
}
