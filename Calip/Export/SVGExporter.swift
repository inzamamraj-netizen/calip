import Foundation

enum SVGExporter {
    static func export(_ measurements: [Measurement]) -> String {
        var svg = """
        <?xml version="1.0" encoding="UTF-8"?>
        <svg xmlns="http://www.w3.org/2000/svg" width="1920" height="1080" viewBox="0 0 1920 1080">
        <rect x="0" y="0" width="1920" height="1080" fill="black" fill-opacity="0"/>
        """
        for m in measurements {
            switch m.kind {
            case .ruler, .distance:
                guard m.points.count == 2 else { continue }
                svg += line(from: m.points[0], to: m.points[1], color: "#5AC8FA", width: 1.5, label: m.label) + "\n"
            case .rectangle, .smart:
                // .smart commits the bounding-box corners as points[0]/[1]
                // (followed by gap segments), so render it as a box too.
                guard m.points.count >= 2 else { continue }
                let r = CGRect(
                    x: min(m.points[0].x, m.points[1].x),
                    y: 1080 - max(m.points[0].y, m.points[1].y),
                    width: abs(m.points[1].x - m.points[0].x),
                    height: abs(m.points[1].y - m.points[0].y)
                )
                svg += "<rect x=\"\(r.minX)\" y=\"\(r.minY)\" width=\"\(r.width)\" height=\"\(r.height)\" fill=\"#5AC8FA22\" stroke=\"#5AC8FA\" stroke-width=\"1.5\"/>\n"
            case .circle:
                guard m.points.count == 2 else { continue }
                let r = CGRect(
                    x: min(m.points[0].x, m.points[1].x),
                    y: 1080 - max(m.points[0].y, m.points[1].y),
                    width: abs(m.points[1].x - m.points[0].x),
                    height: abs(m.points[1].y - m.points[0].y)
                )
                svg += "<ellipse cx=\"\(r.midX)\" cy=\"\(r.midY)\" rx=\"\(r.width/2)\" ry=\"\(r.height/2)\" fill=\"#5AC8FA22\" stroke=\"#5AC8FA\" stroke-width=\"1.5\"/>\n"
            case .angle:
                guard m.points.count == 3 else { continue }
                svg += line(from: m.points[0], to: m.points[1], color: "#FFCC00", width: 1, label: "") + "\n"
                svg += line(from: m.points[1], to: m.points[2], color: "#FFCC00", width: 1, label: "") + "\n"
            case .gap, .edgeToEdge, .elementToElement:
                guard m.points.count == 2 else { continue }
                svg += line(from: m.points[0], to: m.points[1], color: "#FF8800", width: 1.5, label: m.label) + "\n"
            }
        }
        svg += "\n</svg>\n"
        return svg
    }

    private static func line(from a: CGPoint, to b: CGPoint, color: String, width: CGFloat, label: String) -> String {
        let ay = 1080 - a.y
        let by = 1080 - b.y
        let mx = (a.x + b.x) / 2
        let my = (ay + by) / 2
        return """
        <line x1="\(a.x)" y1="\(ay)" x2="\(b.x)" y2="\(by)" stroke="\(color)" stroke-width="\(width)"/>
        <text x="\(mx + 4)" y="\(my - 4)" font-size="11" font-family="ui-monospace" fill="white" fill-opacity="0.85">\(escape(label))</text>
        """
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
         .replacingOccurrences(of: "<", with: "&lt;")
         .replacingOccurrences(of: ">", with: "&gt;")
         .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
