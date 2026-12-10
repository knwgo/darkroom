import Foundation

public struct RollState: Codable, Equatable, Sendable {
    public var rolls: [FilmRoll]
    public var activeRollID: UUID?

    public init(rolls: [FilmRoll] = [], activeRollID: UUID? = nil) {
        self.rolls = rolls
        self.activeRollID = activeRollID
    }
}

public final class RollStore: @unchecked Sendable {
    public let storeURL: URL
    private var state = RollState()
    private let lock = NSLock()

    public static var defaultStoreURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport
            .appendingPathComponent("darkroom", isDirectory: true)
            .appendingPathComponent("rolls.json")
    }

    public init(storeURL: URL = RollStore.defaultStoreURL) {
        self.storeURL = storeURL
        load()
    }

    public var rolls: [FilmRoll] {
        lock.lock()
        defer { lock.unlock() }
        return state.rolls
    }

    public var activeRollID: UUID? {
        lock.lock()
        defer { lock.unlock() }
        return state.activeRollID
    }

    @discardableResult
    public func upsertRoll(folderURL: URL) -> FilmRoll {
        let stdPath = folderURL.standardizedFileURL.path
        lock.lock()
        if let idx = state.rolls.firstIndex(where: { $0.folderPath == stdPath }) {
            let existing = state.rolls[idx]
            state.activeRollID = existing.id
            lock.unlock()
            save()
            return existing
        }
        let title = folderURL.lastPathComponent.isEmpty ? stdPath : folderURL.lastPathComponent
        let roll = FilmRoll(title: title, folderPath: stdPath, addedAt: Date())
        state.rolls.insert(roll, at: 0)
        state.activeRollID = roll.id
        lock.unlock()
        save()
        return roll
    }

    public func renameRoll(id: UUID, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        lock.lock()
        if let idx = state.rolls.firstIndex(where: { $0.id == id }) {
            state.rolls[idx].title = trimmed
        }
        lock.unlock()
        save()
    }

    public func removeRoll(id: UUID) {
        lock.lock()
        state.rolls.removeAll { $0.id == id }
        if state.activeRollID == id {
            state.activeRollID = state.rolls.first?.id
        }
        lock.unlock()
        save()
    }

    public func setActiveRoll(_ id: UUID?) {
        lock.lock()
        state.activeRollID = id
        lock.unlock()
        save()
    }

    public func save() {
        lock.lock()
        let snapshot = state
        lock.unlock()

        do {
            let dir = storeURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(snapshot)
            try data.write(to: storeURL, options: .atomic)
        } catch {
            // Non-fatal persistence error
        }
    }

    public func load() {
        lock.lock()
        defer { lock.unlock() }
        guard FileManager.default.fileExists(atPath: storeURL.path),
              let data = try? Data(contentsOf: storeURL) else {
            state = RollState()
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(RollState.self, from: data) {
            state = decoded
        }
    }

    public func clearAll() {
        lock.lock()
        state = RollState()
        lock.unlock()
        try? FileManager.default.removeItem(at: storeURL)
    }
}
