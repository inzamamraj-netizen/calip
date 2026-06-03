import XCTest
@testable import Calip

final class UnitSystemTests: XCTestCase {
    func testPointsRoundTrip() {
        let unit = UnitSystem.points
        XCTAssertEqual(unit.fromPoints(72), 72)
        XCTAssertEqual(unit.toPoints(72), 72)
    }

    func testInchesConversion() {
        let unit = UnitSystem.inches
        XCTAssertEqual(unit.fromPoints(72), 1.0, accuracy: 1e-9)
        XCTAssertEqual(unit.toPoints(1.0), 72, accuracy: 1e-9)
    }

    func testMillimetersConversion() {
        let unit = UnitSystem.millimeters
        XCTAssertEqual(unit.fromPoints(72), 25.4, accuracy: 1e-9)
        XCTAssertEqual(unit.toPoints(25.4), 72, accuracy: 1e-9)
    }

    func testCentimetersConversion() {
        let unit = UnitSystem.centimeters
        XCTAssertEqual(unit.fromPoints(72), 2.54, accuracy: 1e-9)
        XCTAssertEqual(unit.toPoints(2.54), 72, accuracy: 1e-9)
    }

    func testPicasConversion() {
        let unit = UnitSystem.picas
        XCTAssertEqual(unit.fromPoints(72), 12, accuracy: 1e-9)
        XCTAssertEqual(unit.toPoints(12), 72, accuracy: 1e-9)
    }
}
