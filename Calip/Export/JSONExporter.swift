import Foundation

/// JSON serialization of measurements.
enum JSONExporter {
    static func export(_ measurements: [Measurement]) throws -> Data {
        struct Export: Codable {
            let version: String = "0.1"
            let exportedAt: Date
            let measurements: [Measurement]
        }
        let payload = Export(exportedAt: Date(), measurements: measurements)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(payload)
    }

    static func encode(_ points: [CGPoint]) -> String {
        "[" + points.map { String(format: "{x:%.2f, y:%.2f}", $0.x, $0.y) }.joined(separator: ",") + "]"
    }
}
