import Foundation

enum CSVExporter {
    static func export(_ measurements: [Measurement]) -> String {
        var lines: [String] = ["id,kind,label,createdAt,pointCount,points"]
        let iso = ISO8601DateFormatter()
        for m in measurements {
            let pts = m.points.map { String(format: "%.2f,%.2f", $0.x, $0.y) }.joined(separator: ";")
            let row = [
                m.id.uuidString,
                m.kind.rawValue,
                escape(m.label),
                iso.string(from: m.createdAt),
                String(m.points.count),
                pts
            ].joined(separator: ",")
            lines.append(row)
        }
        return lines.joined(separator: "\n")
    }

    private static func escape(_ s: String) -> String {
        if s.contains(",") || s.contains("\"") || s.contains("\n") {
            return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return s
    }
}
