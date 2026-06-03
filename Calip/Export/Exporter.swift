import AppKit
import UniformTypeIdentifiers

/// Unified entry point for exporting measurement data.
@MainActor
enum Exporter {
    enum Format: String, CaseIterable, Identifiable, Sendable {
        case png, pdf, svg, json, csv
        var id: String { rawValue }
        var label: String {
            switch self {
            case .png:  return "PNG Image"
            case .pdf:  return "PDF Document"
            case .svg:  return "SVG Vector"
            case .json: return "JSON Data"
            case .csv:  return "CSV Spreadsheet"
            }
        }
        var fileExtension: String { rawValue }
        var contentType: UTType {
            switch self {
            case .png:  return .png
            case .pdf:  return .pdf
            case .svg:  return .svg
            case .json: return .json
            case .csv:  return .commaSeparatedText
            }
        }
    }

    static func export(_ format: Format, measurements: [Measurement], panel: OverlayPanel? = nil) throws -> URL {
        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [format.contentType]
        savePanel.nameFieldStringValue = "PrecisionMeasure.\(format.fileExtension)"
        guard savePanel.runModal() == .OK, let url = savePanel.url else {
            throw NSError(domain: "Exporter", code: 1, userInfo: [NSLocalizedDescriptionKey: "Save cancelled"])
        }
        switch format {
        case .png:
            guard let panel else { throw NSError(domain: "Exporter", code: 2) }
            try PNGExporter.exportOverlay(panel: panel, to: url)
        case .pdf:
            try PDFExporter.export(measurements: measurements, to: url)
        case .svg:
            let s = SVGExporter.export(measurements)
            try s.data(using: .utf8)?.write(to: url, options: .atomic)
        case .json:
            let data = try JSONExporter.export(measurements)
            try data.write(to: url, options: .atomic)
        case .csv:
            try CSVExporter.export(measurements).data(using: .utf8)?.write(to: url, options: .atomic)
        }
        return url
    }
}
