import XCTest
@testable import Calip

final class GeometryTests: XCTestCase {
    func testDistance() {
        XCTAssertEqual(Geometry.distance(CGPoint(x: 0, y: 0), CGPoint(x: 3, y: 4)), 5.0, accuracy: 1e-9)
    }

    func testRectFromTwoPoints() {
        let r = Geometry.rect(from: CGPoint(x: 10, y: 20), to: CGPoint(x: 5, y: 50))
        XCTAssertEqual(r, CGRect(x: 5, y: 20, width: 5, height: 30))
    }

    func testCircleRadius() {
        let r = CGRect(x: 0, y: 0, width: 100, height: 100)
        XCTAssertEqual(Geometry.circleRadius(of: r), 50, accuracy: 1e-9)
    }

    func testCircleDiameterCircumferenceArea() {
        let r = CGRect(x: 0, y: 0, width: 100, height: 100)
        XCTAssertEqual(Geometry.diameter(of: r), 100, accuracy: 1e-9)
        XCTAssertEqual(Geometry.circumference(of: r), 100 * .pi, accuracy: 1e-9)
        XCTAssertEqual(Geometry.circleArea(of: r), 2500 * .pi, accuracy: 1e-9)
    }

    func testRectangleAreaAndPerimeter() {
        let r = CGRect(x: 0, y: 0, width: 4, height: 3)
        XCTAssertEqual(Geometry.rectangleArea(of: r), 12, accuracy: 1e-9)
        XCTAssertEqual(Geometry.rectanglePerimeter(of: r), 14, accuracy: 1e-9)
    }

    func testAspectRatio() {
        XCTAssertEqual(Geometry.aspectRatio(of: CGRect(x: 0, y: 0, width: 1920, height: 1080)), 1920.0/1080.0, accuracy: 1e-9)
        XCTAssertEqual(Geometry.aspectRatio(of: CGRect(x: 0, y: 0, width: 0, height: 10)), 0)
    }

    func testInteriorAngleRightAngle() {
        let v = CGPoint(x: 0, y: 0)
        let a = CGPoint(x: 1, y: 0)
        let b = CGPoint(x: 0, y: 1)
        let rad = Geometry.interiorAngle(vertex: v, arm1: a, arm2: b)
        XCTAssertEqual(Geometry.degrees(fromRadians: rad), 90, accuracy: 1e-9)
    }

    func testInteriorAngleStraight() {
        let v = CGPoint(x: 0, y: 0)
        let a = CGPoint(x: -1, y: 0)
        let b = CGPoint(x: 1, y: 0)
        let rad = Geometry.interiorAngle(vertex: v, arm1: a, arm2: b)
        XCTAssertEqual(Geometry.degrees(fromRadians: rad), 180, accuracy: 1e-9)
    }

    func testInteriorAngleAcute() {
        // 60° angle
        let v = CGPoint(x: 0, y: 0)
        let a = CGPoint(x: 1, y: 0)
        let b = CGPoint(x: cos(.pi/3), y: sin(.pi/3))
        let rad = Geometry.interiorAngle(vertex: v, arm1: a, arm2: b)
        XCTAssertEqual(Geometry.degrees(fromRadians: rad), 60, accuracy: 1e-6)
    }
}
