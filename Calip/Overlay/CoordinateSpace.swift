import AppKit
import CoreGraphics

/// Helpers for converting between global points (Cocoa, Y-up, bottom-left origin
/// on the primary display), screen-local points, and per-screen pixel coords.
enum CoordinateSpace {
    /// Returns the NSScreen containing a global point (points, Y-up).
    static func screen(at point: CGPoint) -> NSScreen? {
        for screen in NSScreen.screens where screen.frame.contains(point) {
            return screen
        }
        return NSScreen.main
    }

    /// Convert a global point (Y-up, multi-screen) to a point local to the
    /// given screen's origin (Y-up).
    static func local(in screen: NSScreen, from global: CGPoint) -> CGPoint {
        CGPoint(x: global.x - screen.frame.origin.x,
                y: global.y - screen.frame.origin.y)
    }

    /// Convert a global point to pixel coordinates (Y-down) for the given screen.
    /// Useful for sampling captured CMSampleBuffers.
    static func pixels(in screen: NSScreen, from global: CGPoint) -> CGPoint {
        let l = local(in: screen, from: global)
        let scale = screen.backingScaleFactor
        let heightPoints = screen.frame.size.height
        return CGPoint(x: l.x * scale,
                       y: (heightPoints - l.y) * scale)
    }

    static func pointsToPixels(_ points: CGFloat, on screen: NSScreen) -> CGFloat {
        points * screen.backingScaleFactor
    }

    static func pixelsToPoints(_ pixels: CGFloat, on screen: NSScreen) -> CGFloat {
        guard screen.backingScaleFactor > 0 else { return pixels }
        return pixels / screen.backingScaleFactor
    }

    /// Enumerates all NSScreens. Convenience for iteration.
    static var allScreens: [NSScreen] { NSScreen.screens }
}
