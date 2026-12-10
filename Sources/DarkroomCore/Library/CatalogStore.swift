import Foundation

public final class CatalogStore: @unchecked Sendable {
    public let storeURL: URL
    private var records: [String: PhotoRecord] = [:]
    private let lock = NSLock()

    public static var defaultStoreURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport
            .appendingPathComponent("darkroom", isDirectory: true)
            .appendingPathComponent("catalog.json")
    }

    public init(storeURL: URL = CatalogStore.defaultStoreURL) {
        self.storeURL = storeURL
        load()
    }

    private func key(for url: URL) -> String {
        url.standardizedFileURL.path
    }

    public func record(for url: URL) -> PhotoRecord {
        lock.lock()
        defer { lock.unlock() }
        let k = key(for: url)
        return records[k] ?? PhotoRecord(filePath: k)
    }

    public func update(
        url: URL,
        flag: PickFlag? = nil,
        rating: Int? = nil,
        edits: EditParameters? = nil,
        isPrinted: Bool? = nil
    ) {
        lock.lock()
        let k = key(for: url)
        var rec = records[k] ?? PhotoRecord(filePath: k)
        if let flag = flag { rec.flag = flag }
        if let rating = rating { rec.rating = max(0, min(5, rating)) }
        if let edits = edits {
            if edits != rec.edits && isPrinted == nil {
                rec.isPrinted = false
            }
            rec.edits = edits
        }
        if let isPrinted = isPrinted { rec.isPrinted = isPrinted }
        rec.lastModified = Date()
        records[k] = rec
        lock.unlock()
    }

    public func save() {
        lock.lock()
        let snapshot = records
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
            records = [:]
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([String: PhotoRecord].self, from: data) {
            records = decoded
        }
    }

    public func removeRecords(for urls: [URL]) {
        guard !urls.isEmpty else { return }
        lock.lock()
        for url in urls {
            records.removeValue(forKey: key(for: url))
        }
        lock.unlock()
        save()
    }

    public func clearCache() {
        lock.lock()
        records.removeAll()
        lock.unlock()
        try? FileManager.default.removeItem(at: storeURL)
    }
}
