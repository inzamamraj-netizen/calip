import Foundation
import AppKit
import Observation

@MainActor
@Observable
final class ToolRegistry {
    static let shared = ToolRegistry()

    let smart: SmartMeasureTool
    let ruler: RulerTool
    let rectangle: RectangleTool
    let circle: CircleTool
    let distance: DistanceTool
    let angle: AngleTool
    let magnifier: MagnifierTool
    let gap: GapTool
    let edgeToEdge: EdgeToEdgeTool
    let elementToElement: ElementToElementTool

    private init() {
        smart = SmartMeasureTool()
        ruler = RulerTool()
        rectangle = RectangleTool()
        circle = CircleTool()
        distance = DistanceTool()
        angle = AngleTool()
        magnifier = MagnifierTool()
        gap = GapTool()
        edgeToEdge = EdgeToEdgeTool()
        elementToElement = ElementToElementTool()
    }

    func tool(for kind: ToolKind) -> any Tool {
        switch kind {
        case .smart:              return smart
        case .ruler:              return ruler
        case .rectangle:          return rectangle
        case .circle:             return circle
        case .distance:           return distance
        case .angle:              return angle
        case .magnifier:          return magnifier
        case .gap:                return gap
        case .edgeToEdge:         return edgeToEdge
        case .elementToElement:   return elementToElement
        }
    }

    func activate(_ kind: ToolKind) {
        OverlayState.shared.selectedTool = kind
        ToolControllerForState.shared.controller.register(tool(for: kind))
    }
}

/// A globally-accessible, MainActor-isolated controller that the overlay
/// view binds to. We expose it via a singleton because the overlay view
/// is constructed inside the AppKit container and needs a stable reference
/// outside the SwiftUI environment.
@MainActor
@Observable
final class ToolControllerForState {
    static let shared = ToolControllerForState()
    let controller = ToolController()
    private init() {}
}
