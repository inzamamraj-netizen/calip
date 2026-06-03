import SwiftUI
import AppKit
import Observation

/// Holds the currently-active tool and dispatches input to it. Owned by
/// `OverlayState`.
@MainActor
@Observable
final class ToolController {
    private(set) var current: (any Tool)?
    private(set) var lastReadout: ToolReadout = ToolReadout()

    func register(_ tool: any Tool) {
        current?.deactivate()
        current = tool
        tool.activate()
    }

    func dispatch(_ event: ToolInputEvent) {
        guard let current else { return }
        switch event {
        case .down(let p, let m):    current.mouseDown(at: p, modifiers: m)
        case .drag(let p, let m):    current.mouseDragged(to: p, modifiers: m)
        case .up(let p, let m):      current.mouseUp(at: p, modifiers: m)
        case .move(let p):           current.mouseMoved(to: p)
        case .key(let k):            current.keyDown(k)
        }
        lastReadout = current.liveReadout
    }
}

enum ToolInputEvent: Sendable {
    case down(CGPoint, NSEvent.ModifierFlags)
    case drag(CGPoint, NSEvent.ModifierFlags)
    case up(CGPoint, NSEvent.ModifierFlags)
    case move(CGPoint)
    case key(KeyStroke)
}
