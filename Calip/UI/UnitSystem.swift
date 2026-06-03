import Foundation
import CoreGraphics

/// Supported measurement units. Conversions use the screen's backing scale
/// factor for pixels; physical units assume a 72 dpi (Cocoa points) baseline
/// unless a custom `pointsPerInch` is provided.
enum UnitSystem: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case pixels
    case points
    case inches
    case millimeters
    case centimeters
    case picas

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pixels: return "Pixels (px)"
        case .points: return "Points (pt)"
        case .inches: return "Inches (in)"
        case .millimeters: return "Millimeters (mm)"
        case .centimeters: return "Centimeters (cm)"
        case .picas: return "Picas (pc)"
        }
    }

    var shortLabel: String {
        switch self {
        case .pixels: return "px"
        case .points: return "pt"
        case .inches: return "in"
        case .millimeters: return "mm"
        case .centimeters: return "cm"
        case .picas: return "pc"
        }
    }

    /// Convert a value expressed in points to this unit.
    /// `pointsPerInch` defaults to 72 (Cocoa standard).
    func fromPoints(_ points: CGFloat, pointsPerInch: CGFloat = 72) -> CGFloat {
        switch self {
        case .points: return points
        case .pixels: return points // caller multiplies by scale; kept as alias
        case .inches: return points / pointsPerInch
        case .millimeters: return points / pointsPerInch * 25.4
        case .centimeters: return points / pointsPerInch * 2.54
        case .picas: return points / pointsPerInch * 12
        }
    }

    func toPoints(_ value: CGFloat, pointsPerInch: CGFloat = 72) -> CGFloat {
        switch self {
        case .points: return value
        case .pixels: return value
        case .inches: return value * pointsPerInch
        case .millimeters: return value * pointsPerInch / 25.4
        case .centimeters: return value * pointsPerInch / 2.54
        case .picas: return value * pointsPerInch / 12
        }
    }
}
