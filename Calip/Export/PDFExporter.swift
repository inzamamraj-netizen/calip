import AppKit
import PDFKit
import CoreGraphics

enum PDFExporter {
    static func export(measurements: [Measurement], to url: URL) throws {
        let pageRect = CGRect(x: 0, y: 0, width: 612, height: 792)  // US Letter
        var mediaBox = pageRect
        guard let consumer = CGDataConsumer(url: url as CFURL),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw NSError(domain: "PDFExport", code: 1)
        }
        ctx.beginPDFPage(nil)

        let title = "Calip — \(measurements.count) measurements"
        let titleAttr: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 18, weight: .semibold)
        ]
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        (title as NSString).draw(at: CGPoint(x: 36, y: 36 + 18), withAttributes: titleAttr)

        let bodyAttr: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: NSColor.black
        ]
        var y: CGFloat = 80
        for m in measurements {
            let line = String(format: "%@  %@  pts=%d  %@",
                              m.label, m.kind.rawValue.uppercased(), m.points.count,
                              JSONExporter.encode(m.points))
            (line as NSString).draw(at: CGPoint(x: 36, y: y), withAttributes: bodyAttr)
            y += 16
            if y > 760 {
                ctx.endPDFPage()
                ctx.beginPDFPage(nil)
                y = 36
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        ctx.endPDFPage()
        ctx.closePDF()
    }
}
