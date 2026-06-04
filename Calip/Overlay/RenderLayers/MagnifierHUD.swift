import SwiftUI
import AppKit

/// Floating magnifier panel that follows the cursor when the magnifier tool
/// is active. Renders a zoomed region of the latest captured frame.
struct MagnifierHUD: View {
    @Bindable var tool: MagnifierTool
    @Environment(OverlayState.self) private var state
    /// The screen this HUD's panel hosts. Used to render the loupe only on
    /// the screen the cursor is actually on (multi-monitor correctness).
    var hostScreen: NSScreen? = nil

    private let loupeSize: CGFloat = 220

    var body: some View {
        GeometryReader { proxy in
            // Read the live cursor *in the body* so SwiftUI re-renders — and
            // the loupe repositions — every time the 30 Hz poll updates
            // `cursorGlobal`. Driving the position off the tool's `livePoints`
            // getter (the old approach) mutated observable state during the
            // view update, so the HUD didn't reliably track the cursor.
            let global = state.cursorGlobal
            let h = proxy.size.height
            if let screen = state.activeScreen ?? CoordinateSpace.screen(at: global),
               hostScreen == nil || hostScreen == screen {
                // Screen-local, Y-up → SwiftUI Y-down. Place the loupe up and
                // to the right of the cursor so it doesn't sit under it.
                let local = CoordinateSpace.local(in: screen, from: global)
                card(global: global)
                    .position(x: local.x + 150, y: (h - local.y) - 150)
                    .allowsHitTesting(false)
            }
        }
        // Keep the color swatch / hex / rgba in sync as the cursor moves.
        // Done here (an event handler) rather than in a getter so we never
        // mutate tool state during the view update.
        .onChange(of: state.cursorGlobal) { _, _ in
            tool.refreshFromCursor()
        }
    }

    private func card(global: CGPoint) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            // The content canvas, clipped to a circle via mask.
            ContentCanvas(global: global,
                          zoom: tool.zoom,
                          showGrid: tool.showGrid,
                          viewport: loupeSize)
                .frame(width: loupeSize, height: loupeSize)
                .background(.black)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 2))
            info
        }
        .padding(8)
        .glassCard(cornerRadius: 16)
        .fixedSize()
    }

    private var info: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 3)
                .fill(swatchColor)
                .frame(width: 14, height: 14)
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.white.opacity(0.4), lineWidth: 0.5))
            VStack(alignment: .leading, spacing: 1) {
                Text(tool.colorHex)
                    .font(.caption.monospaced().weight(.semibold))
                Text("rgb \(tool.rgba.r), \(tool.rgba.g), \(tool.rgba.b)")
                    .font(.system(size: 9).monospaced())
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 1) {
                Text("\(tool.zoom, format: .number.precision(.fractionLength(0)))×")
                    .font(.caption.monospaced().weight(.semibold))
                Text("\(state.cursorGlobal.x, format: .number.precision(.fractionLength(0))), \(state.cursorGlobal.y, format: .number.precision(.fractionLength(0)))")
                    .font(.system(size: 9).monospaced())
                    .foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.primary)
        .frame(width: loupeSize - 8)
        .padding(.horizontal, 6)
    }

    private var swatchColor: Color {
        Color(.sRGB,
              red: Double(tool.rgba.r) / 255,
              green: Double(tool.rgba.g) / 255,
              blue: Double(tool.rgba.b) / 255,
              opacity: 1)
    }
}

private struct ContentCanvas: View {
    let global: CGPoint
    let zoom: CGFloat
    let showGrid: Bool
    let viewport: CGFloat

    var body: some View {
        Canvas { ctx, size in
            guard let crop = CaptureEngine.shared.magnifierCrop(
                around: global, zoom: zoom, viewportPoints: viewport
            ) else {
                // No frame yet (capture warming up) — show a neutral fill
                // plus the crosshair so the loupe never looks broken.
                drawCrosshair(ctx: ctx, size: size)
                return
            }

            // Scale the cropped source pixels up to fill the loupe with
            // nearest-neighbor interpolation so individual pixels stay
            // crisp and square at high zoom.
            let img = Image(decorative: crop.image, scale: 1, orientation: .up)
                .interpolation(.none)
                .antialiased(false)
            let resolved = ctx.resolve(img)
            ctx.draw(resolved, in: CGRect(origin: .zero, size: size))

            // Pixel size on screen, in viewport points.
            let pixelSize = size.width / CGFloat(crop.sidePixels)

            // Pixel grid — only legible once a source pixel is a few
            // points across, so gate on pixelSize rather than raw zoom.
            if showGrid, pixelSize >= 6 {
                var path = Path()
                var x: CGFloat = pixelSize
                while x < size.width {
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: size.height))
                    x += pixelSize
                }
                var y: CGFloat = pixelSize
                while y < size.height {
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y))
                    y += pixelSize
                }
                ctx.stroke(path, with: .color(.white.opacity(0.18)), lineWidth: 0.5)
            }

            // Highlight the exact pixel under the cursor.
            let cx = crop.centerInCrop.x * pixelSize
            let cy = crop.centerInCrop.y * pixelSize
            let cell = CGRect(x: cx.rounded() - pixelSize / 2,
                              y: cy.rounded() - pixelSize / 2,
                              width: pixelSize, height: pixelSize)
            ctx.stroke(Path(cell), with: .color(.white), lineWidth: 1)
            ctx.stroke(Path(cell.insetBy(dx: -1, dy: -1)), with: .color(.black.opacity(0.6)), lineWidth: 0.5)

            drawCrosshair(ctx: ctx, size: size)
        }
    }

    private func drawCrosshair(ctx: GraphicsContext, size: CGSize) {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let r = min(size.width, size.height) / 2
        let path = Path { p in
            p.move(to: CGPoint(x: c.x - r, y: c.y)); p.addLine(to: CGPoint(x: c.x + r, y: c.y))
            p.move(to: CGPoint(x: c.x, y: c.y - r)); p.addLine(to: CGPoint(x: c.x, y: c.y + r))
        }
        ctx.stroke(path, with: .color(.white.opacity(0.35)), lineWidth: 0.5)
    }
}
