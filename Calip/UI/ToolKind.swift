import SwiftUI

enum ToolKind: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case smart            // PixelSnap-style hover auto-measure (no clicks)
    case ruler
    case rectangle
    case circle
    case distance
    case angle
    case magnifier
    case gap              // auto-detected: gap between two nearest element edges
    case edgeToEdge       // two clicks, each snaps to nearest edge (any kind)
    case elementToElement // two clicks, each snaps to nearest UI-element edge

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .smart:              return "viewfinder"
        case .ruler:              return "ruler"
        case .rectangle:          return "rectangle"
        case .circle:             return "circle"
        case .distance:           return "arrow.left.and.right"
        case .angle:              return "angle"
        case .magnifier:          return "magnifyingglass"
        case .gap:                return "arrow.up.and.down.text.horizontal"
        case .edgeToEdge:         return "ruler.fill"
        case .elementToElement:   return "arrow.left.and.right.text.vertical"
        }
    }

    var label: String {
        switch self {
        case .smart:              return "Smart"
        case .ruler:              return "Ruler"
        case .rectangle:          return "Rectangle"
        case .circle:             return "Circle"
        case .distance:           return "Distance"
        case .angle:              return "Angle"
        case .magnifier:          return "Magnifier"
        case .gap:                return "Gap"
        case .edgeToEdge:         return "Edge to Edge"
        case .elementToElement:   return "Element to Element"
        }
    }

    var shortcut: Character {
        switch self {
        case .smart:              return "s"
        case .ruler:              return "r"
        case .rectangle:          return "b"
        case .circle:             return "c"
        case .distance:           return "d"
        case .angle:              return "a"
        case .magnifier:          return "m"
        case .gap:                return "g"
        case .edgeToEdge:         return "e"
        case .elementToElement:   return "l"
        }
    }
}
