import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Raster export. Captures the overlay (with all rendered geometry) into a
/// PNG. The screen content itself is captured via `CGWindowListCreateImage`
/// filtered to the overlay window.
enum PNGExporter {
    static func exportOverlay(panel: OverlayPanel, to url: URL) throws {
        guard let cg = capture(panel: panel) else { throw ExportError.cannotCapture }
        let rep = NSBitmapImageRep(cgImage: cg)
        guard let data = rep.representation(using: .png, properties: [:]) else { throw ExportError.cannotEncode }
        try data.write(to: url, options: .atomic)
    }

    static func capture(panel: OverlayPanel) -> CGImage? {
        let region = panel.frame
        guard let img = CGWindowListCreateImage(
            region,
            .optionOnScreenBelowWindow,
            CGWindowID(panel.windowNumber),
            [.bestResolution]
        ) else { return nil }
        return img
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
