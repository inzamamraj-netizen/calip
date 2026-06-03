import Foundation
import CoreGraphics

/// A unit of measurement, stored canonically in points.
struct Measurement: Identifiable, Hashable, Codable, Sendable {
    enum Kind: String, Codable, Sendable, CaseIterable {
        case ruler
        case smart
        case rectangle
        case circle
        case distance
        case angle
        case gap
        case edgeToEdge
        case elementToElement
    }

    let id: UUID
    let kind: Kind
    let createdAt: Date
    var label: String
    var points: [CGPoint]   // geometry-defining points (tool-specific)
    var extras: [String: Double]  // tool-specific extras (angle, rotation, etc.)

    init(id: UUID = UUID(), kind: Kind, label: String = "", points: [CGPoint] = [], extras: [String: Double] = [:], createdAt: Date = Date()) {
        self.id = id
        self.kind = kind
        self.label = label
        self.points = points
        self.extras = extras
        self.createdAt = createdAt
    }
}
