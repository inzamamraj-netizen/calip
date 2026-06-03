import SwiftUI
import AppKit

/// Floating magnifier panel that follows the cursor when the magnifier tool
/// is active. Renders a zoomed region of the latest captured frame.
struct MagnifierHUD: View {
    @Bindable var tool: MagnifierTool
    @Environment(OverlayState.self) private var state

    private let loupeSize: CGFloat = 220

    var body: some View {
        if let pt = tool.livePoints.first {
            GeometryReader { proxy in
                // Tool points are screen-local Y-up (origin at bottom-left
                // of the host screen); SwiftUI `.position` is Y-down inside
                // the panel. Flip Y around the panel height so the HUD
                // tracks the cursor at its real on-screen position.
                let h = proxy.size.height
                // The live cursor in global Cocoa points — what the crop
                // helper needs to fetch the source pixels under the cursor.
                let global = state.cursorGlobal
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
                .position(x: pt.x + 150, y: (h - pt.y) - 150)
                .allowsHitTesting(false)
            }
        }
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
                Text(String(format: "rgb %d, %d, %d", tool.rgba.r, tool.rgba.g, tool.rgba.b))
                    .font(.system(size: 9).monospaced())
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 1) {
                Text(String(format: "%.0f×", Double(tool.zoom)))
                    .font(.caption.monospaced().weight(.semibold))
                Text(String(format: "%.0f, %.0f", state.cursorGlobal.x, state.cursorGlobal.y))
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
