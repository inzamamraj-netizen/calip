import Foundation
import Observation

/// In-memory measurement history with undo/redo. Persists to disk on commit.
@MainActor
@Observable
final class HistoryStore {
    static let shared = HistoryStore()

    private(set) var undoStack: [Measurement] = []
    private(set) var redoStack: [Measurement] = []
    private(set) var items: [Measurement] = []

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    private let storeURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Calip", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("history.json")
    }()

    private init() {
        load()
    }

    func commit(_ m: Measurement) {
        items.append(m)
        undoStack.append(m)
        redoStack.removeAll()
        save()
    }

    func undo() {
        guard let last = undoStack.popLast() else { return }
        items.removeAll { $0.id == last.id }
        redoStack.append(last)
        save()
    }

    func redo() {
        guard let m = redoStack.popLast() else { return }
        items.append(m)
        undoStack.append(m)
        save()
    }

    func clear() {
        undoStack.removeAll(); redoStack.removeAll(); items.removeAll()
        save()
    }

    private struct DiskModel: Codable { var items: [Measurement]; var undo: [Measurement]; var redo: [Measurement] }

    private func save() {
        let model = DiskModel(items: items, undo: undoStack, redo: redoStack)
        do {
            let data = try JSONEncoder().encode(model)
            try data.write(to: storeURL, options: .atomic)
        } catch {
            // Non-fatal; in-memory is still authoritative
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: storeURL) else { return }
        guard let model = try? JSONDecoder().decode(DiskModel.self, from: data) else { return }
        items = model.items
        undoStack = model.undo
        redoStack = model.redo
    }
}
