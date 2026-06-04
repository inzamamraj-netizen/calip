import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Raster export. Captures the overlay (with all rendered geometry) into a
/// PNG. Uses `NSView`'s bitmap rendering to capture the panel contents.
enum PNGExporter {
    @MainActor
    static func exportOverlay(panel: OverlayPanel, to url: URL) throws {
        guard let cg = capture(panel: panel) else { throw ExportError.cannotCapture }
        let rep = NSBitmapImageRep(cgImage: cg)
        guard let data = rep.representation(using: .png, properties: [:]) else { throw ExportError.cannotEncode }
        try data.write(to: url, options: .atomic)
    }

    @MainActor
    static func capture(panel: OverlayPanel) -> CGImage? {
        guard let contentView = panel.contentView else { return nil }
        let size = contentView.bounds.size
        guard size.width > 0, size.height > 0 else { return nil }
        guard let layer = contentView.layer else { return nil }
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                   pixelsWide: Int(size.width),
                                   pixelsHigh: Int(size.height),
                                   bitsPerSample: 8,
                                   samplesPerPixel: 4,
                                   hasAlpha: true,
                                   isPlanar: false,
                                   colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0,
                                   bitsPerPixel: 0) else { return nil }
        rep.size = size
        let ctx = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        layer.render(in: ctx!.cgContext)
        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage
    }

    enum ExportError: Error, LocalizedError {
        case cannotCapture, cannotEncode
        var errorDescription: String? {
            switch self {
            case .cannotCapture: return "Could not capture overlay for export."
            case .cannotEncode:  return "Could not encode image data."
            }
        }
    }
}
