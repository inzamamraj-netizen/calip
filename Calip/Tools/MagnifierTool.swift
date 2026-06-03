import Foundation
import AppKit
import CoreGraphics
import Observation

@MainActor
@Observable
final class MagnifierTool: Tool {
    let kind: ToolKind = .magnifier
    let displayName = "Magnifier"
    var state: ToolState = ToolState()
    private(set) var isActive: Bool = false

    var zoom: CGFloat = 10
    private var current: CGPoint?
    private(set) var colorHex: String = "------"
    private(set) var rgba: (r: Int, g: Int, b: Int, a: Int) = (0, 0, 0, 255)
    private(set) var showGrid: Bool = true

    var livePoints: [CGPoint] {
        refreshFromCursor()
        return current.map { [$0] } ?? []
    }
    var snapGuides: [(rect: CGRect, kind: SnapEngine.SnapKind)] { [] }

    var liveReadout: ToolReadout {
        refreshFromCursor()
        guard current != nil else { return ToolReadout(summary: "Hover to sample") }
        let g = OverlayState.shared.cursorGlobal
        let fields: [(String, String)] = [
            ("Zoom", String(format: "%.0f×", Double(zoom))),
            ("Color", colorHex),
            ("X / Y", String(format: "%.0f / %.0f", g.x, g.y))
        ]
        return ToolReadout(summary: "Magnifier \(Int(zoom))×", fields: fields)
    }

    func activate() {
        isActive = true
        Task { await CaptureEngine.shared.start() }
    }

    func deactivate() {
        isActive = false
        Task { await MainActor.run { CaptureEngine.shared.stop() } }
    }

    func reset() { current = nil }

    func mouseDown(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {}
    func mouseDragged(to point: CGPoint, modifiers: NSEvent.ModifierFlags) { refreshFromCursor() }
    func mouseUp(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {}
    func mouseMoved(to point: CGPoint) { refreshFromCursor() }

    /// Drives the loupe from the live cursor poll (`OverlayState.cursorGlobal`)
    /// rather than the event tap. Two fixes in one:
    ///  • The loupe now follows the cursor on hover — no measure mode needed
    ///    (the tap only fired `mouseMoved` while measuring).
    ///  • Color is sampled at the **global** cursor point. The old path sampled
    ///    at screen-LOCAL coordinates, which is why the swatch was wrong/black;
    ///    it also now fills `rgba`, not just `colorHex`.
    private func refreshFromCursor() {
        let global = OverlayState.shared.cursorGlobal
        guard let screen = CoordinateSpace.screen(at: global) else { return }
        current = CoordinateSpace.local(in: screen, from: global)
        guard let s = CaptureEngine.shared.sampleColor(at: global) else { return }
        colorHex = s.rgbaHex
        let c = s.color.usingColorSpace(.sRGB) ?? s.color
        rgba = (Int((c.redComponent   * 255).rounded()),
                Int((c.greenComponent * 255).rounded()),
                Int((c.blueComponent  * 255).rounded()),
                255)
    }

    func keyDown(_ key: KeyStroke) {
        switch key.key {
        case .character("g"), .character("G"): showGrid.toggle()
        case .character("c"), .character("C"):
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(colorHex, forType: .string)
        default: break
        }
    }

    func adjustZoom(by delta: CGFloat) {
        zoom = max(10, min(1000, zoom + delta))
    }
}
