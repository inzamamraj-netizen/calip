import SwiftUI
import AppKit
import Observation
import CoreGraphics

/// A measurement tool. Pure logic; the SwiftUI overlay routes mouse
/// events and reads the current `state` to render via `Canvas`.
@MainActor
protocol Tool: AnyObject, Observable {
    var kind: ToolKind { get }
    var displayName: String { get }
    var state: ToolState { get set }
    var isActive: Bool { get }
    var liveReadout: ToolReadout { get }
    var livePoints: [CGPoint] { get }   // for the Canvas to draw
    /// Visual snap indicators: the rect is the marker's bounds (drawn as
    /// a square by default, but the canvas colors/shapes by `kind` so
    /// child edges, window edges, and screen edges are visually
    /// distinguishable). Most tools have at most one guide at a time.
    var snapGuides: [(rect: CGRect, kind: SnapEngine.SnapKind)] { get }

    func activate()
    func deactivate()
    func reset()

    /// Mouse down in **screen-local** points (origin at the bottom-left of the
    /// panel's screen, Y-up).
    func mouseDown(at point: CGPoint, modifiers: NSEvent.ModifierFlags)
    func mouseDragged(to point: CGPoint, modifiers: NSEvent.ModifierFlags)
    func mouseUp(at point: CGPoint, modifiers: NSEvent.ModifierFlags)
    func mouseMoved(to point: CGPoint)

    func keyDown(_ key: KeyStroke)
}

/// Lightweight key stroke representation; avoids passing the NSEvent into tools.
struct KeyStroke: Hashable, Sendable {
    enum Key: Hashable, Sendable {
        case escape
        case enter
        case tab
        case delete
        case space
        case character(Character)
        case leftArrow, rightArrow, upArrow, downArrow
    }
    let key: Key
    let modifiers: NSEvent.ModifierFlags

    static func from(event: NSEvent) -> KeyStroke {
        let k: Key
        switch event.keyCode {
        case 53: k = .escape
        case 36, 76: k = .enter
        case 48: k = .tab
        case 51, 117: k = .delete
        case 49: k = .space
        case 123: k = .leftArrow
        case 124: k = .rightArrow
        case 125: k = .downArrow
        case 126: k = .upArrow
        default:
            if let s = event.charactersIgnoringModifiers, let c = s.first {
                k = .character(c)
            } else {
                k = .space
            }
        }
        return KeyStroke(key: k, modifiers: event.modifierFlags)
    }

    static func == (lhs: KeyStroke, rhs: KeyStroke) -> Bool {
        lhs.modifiers.rawValue == rhs.modifiers.rawValue && lhs.key == rhs.key
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(key)
        hasher.combine(modifiers.rawValue)
    }
}

/// State shared with rendering.
struct ToolState: Equatable, Sendable {
    var isDragging: Bool = false
    var lastCommitted: Measurement? = nil
}

/// Read-only view-model exposed to the inspector.
struct ToolReadout: Sendable {
    var summary: String = ""
    var fields: [(label: String, value: String)] = []
    var isEmpty: Bool { summary.isEmpty && fields.isEmpty }
}
