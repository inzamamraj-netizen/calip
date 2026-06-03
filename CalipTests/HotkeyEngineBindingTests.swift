import XCTest
@testable import Calip

final class HotkeyEngineBindingTests: XCTestCase {
    func testBindingEquality() {
        let a = HotkeyEngine.Binding(scope: .local, keyCode: 1, modifiers: [.command])
        let b = HotkeyEngine.Binding(scope: .local, keyCode: 1, modifiers: [.command])
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.hashValue, b.hashValue)
    }

    func testBindingInequality() {
        let a = HotkeyEngine.Binding(scope: .local, keyCode: 1, modifiers: [.command])
        let b = HotkeyEngine.Binding(scope: .local, keyCode: 2, modifiers: [.command])
        XCTAssertNotEqual(a, b)
    }

    func testDictionaryKey() {
        var d: [HotkeyEngine.Binding: String] = [:]
        d[.ruler] = "Ruler"
        XCTAssertEqual(d[.ruler], "Ruler")
    }
}
