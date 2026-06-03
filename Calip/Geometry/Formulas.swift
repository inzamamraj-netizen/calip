import Foundation
import CoreGraphics

/// Pure-Swift geometry math. All inputs and outputs are in points.
enum Geometry {
    static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(b.x - a.x, b.y - a.y)
    }

    static func rect(from a: CGPoint, to b: CGPoint) -> CGRect {
        CGRect(
            x: min(a.x, b.x),
            y: min(a.y, b.y),
            width: abs(b.x - a.x),
            height: abs(b.y - a.y)
        )
    }

    static func circleBoundingBox(from a: CGPoint, to b: CGPoint) -> CGRect {
        rect(from: a, to: b)
    }

    /// Returns the radius of a circle inscribed in `rect`.
    static func circleRadius(of rect: CGRect) -> CGFloat {
        min(rect.width, rect.height) / 2
    }

    static func diameter(of rect: CGRect) -> CGFloat {
        2 * circleRadius(of: rect)
    }

    static func circumference(of rect: CGRect) -> CGFloat {
        2 * .pi * circleRadius(of: rect)
    }

    static func circleArea(of rect: CGRect) -> CGFloat {
        let r = circleRadius(of: rect)
        return .pi * r * r
    }

    static func ellipseArea(of rect: CGRect) -> CGFloat {
        .pi * (rect.width / 2) * (rect.height / 2)
    }

    static func ellipseCircumference(of rect: CGRect) -> CGFloat {
        // Ramanujan's approximation; sufficient for UX-level precision.
        let a = rect.width / 2
        let b = rect.height / 2
        let h = ((a - b) / (a + b)) ** 2
        return .pi * (a + b) * (1 + (3 * h) / (10 + sqrt(4 - 3 * h)))
    }

    static func rectanglePerimeter(of rect: CGRect) -> CGFloat {
        2 * (rect.width + rect.height)
    }

    static func rectangleArea(of rect: CGRect) -> CGFloat {
        rect.width * rect.height
    }

    /// Aspect ratio as width / height (always ≥ 1). Returns 0 for zero-sized rects.
    static func aspectRatio(of rect: CGRect) -> CGFloat {
        guard rect.height > 0 else { return 0 }
        return max(rect.width, rect.height) / min(rect.width, rect.height)
    }

    /// Angle (radians) from a→b, measured from the positive X axis, counter-clockwise.
    static func angleRadians(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        atan2(b.y - a.y, b.x - a.x)
    }

    /// Interior angle at the vertex, given two legs vertex→arm1 and vertex→arm2.
    static func interiorAngle(vertex: CGPoint, arm1: CGPoint, arm2: CGPoint) -> CGFloat {
        let v1 = CGPoint(x: arm1.x - vertex.x, y: arm1.y - vertex.y)
        let v2 = CGPoint(x: arm2.x - vertex.x, y: arm2.y - vertex.y)
        let dot = v1.x * v2.x + v1.y * v2.y
        let m1 = hypot(v1.x, v1.y)
        let m2 = hypot(v2.x, v2.y)
        guard m1 > 0, m2 > 0 else { return 0 }
        let cosTheta = max(-1, min(1, dot / (m1 * m2)))
        return acos(cosTheta)
    }

    static func degrees(fromRadians r: CGFloat) -> CGFloat { r * 180 / .pi }
    static func radians(fromDegrees d: CGFloat) -> CGFloat { d * .pi / 180 }
}

infix operator ** : MultiplicationPrecedence
extension CGFloat {
    static func ** (lhs: CGFloat, rhs: CGFloat) -> CGFloat { pow(lhs, rhs) }
}
