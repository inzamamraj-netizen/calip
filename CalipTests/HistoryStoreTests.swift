import XCTest
@testable import Calip

@MainActor
final class HistoryStoreTests: XCTestCase {
    func testCommitUndoRedo() {
        let store = HistoryStore.shared
        let initialCount = store.items.count

        let m = Measurement(kind: .ruler, label: "test", points: [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0)])
        store.commit(m)
        XCTAssertEqual(store.items.count, initialCount + 1)
        XCTAssertTrue(store.canUndo)
        XCTAssertFalse(store.canRedo)

        store.undo()
        XCTAssertEqual(store.items.count, initialCount)
        XCTAssertFalse(store.canUndo)
        XCTAssertTrue(store.canRedo)

        store.redo()
        XCTAssertEqual(store.items.count, initialCount + 1)
        XCTAssertTrue(store.canUndo)
        XCTAssertFalse(store.canRedo)
    }

    func testCommitClearsRedoStack() {
        let store = HistoryStore.shared
        let initialCount = store.items.count

        let m1 = Measurement(kind: .rectangle, label: "r1", points: [])
        store.commit(m1)
        store.undo()
        XCTAssertTrue(store.canRedo)

        let m2 = Measurement(kind: .circle, label: "c1", points: [])
        store.commit(m2)
        XCTAssertFalse(store.canRedo)

        // Roll back to initial
        store.undo()
        if store.items.count != initialCount { store.undo() }
    }
}
