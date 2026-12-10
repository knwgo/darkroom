import Foundation

public enum PickFlag: String, Codable, CaseIterable, Sendable {
    case unflagged
    case picked
    case rejected
}

public enum FlagFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case picked
    case unflagged
    case rejected

    public var id: String { rawValue }
}

public struct PhotoRecord: Codable, Equatable, Sendable {
    public var filePath: String
    public var flag: PickFlag
    public var rating: Int
    public var edits: EditParameters
    public var isPrinted: Bool
    public var lastModified: Date

    public init(
        filePath: String,
        flag: PickFlag = .unflagged,
        rating: Int = 0,
        edits: EditParameters = EditParameters(),
        isPrinted: Bool = false,
        lastModified: Date = Date()
    ) {
        self.filePath = filePath
        self.flag = flag
        self.rating = max(0, min(5, rating))
        self.edits = edits
        self.isPrinted = isPrinted
        self.lastModified = lastModified
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.filePath = try c.decode(String.self, forKey: .filePath)
        self.flag = try c.decodeIfPresent(PickFlag.self, forKey: .flag) ?? .unflagged
        self.rating = max(0, min(5, try c.decodeIfPresent(Int.self, forKey: .rating) ?? 0))
        self.edits = try c.decodeIfPresent(EditParameters.self, forKey: .edits) ?? EditParameters()
        self.isPrinted = try c.decodeIfPresent(Bool.self, forKey: .isPrinted) ?? false
        self.lastModified = try c.decodeIfPresent(Date.self, forKey: .lastModified) ?? Date()
    }

    public var hasEdits: Bool {
        edits != EditParameters()
    }
}

public struct LibraryFilter: Equatable, Sendable {
    public var flagFilter: FlagFilter
    public var minRating: Int
    public var searchText: String

    public init(
        flagFilter: FlagFilter = .all,
        minRating: Int = 0,
        searchText: String = ""
    ) {
        self.flagFilter = flagFilter
        self.minRating = minRating
        self.searchText = searchText
    }

    public func matches(_ item: FilmFrame) -> Bool {
        switch flagFilter {
        case .all: break
        case .picked: if item.flag != .picked { return false }
        case .unflagged: if item.flag != .unflagged { return false }
        case .rejected: if item.flag != .rejected { return false }
        }

        if minRating > 0 && item.rating < minRating {
            return false
        }

        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty && !item.fileName.localizedCaseInsensitiveContains(q) {
            return false
        }
        return true
    }
}

public struct FilmFrame: Identifiable, Sendable {
    public let id: URL
    public let url: URL
    public let fileName: String
    public let frameNumber: Int
    public var flag: PickFlag
    public var rating: Int
    public var hasEdits: Bool
    public var isPrinted: Bool
    public var metadata: RAWMetadata?

    public init(
        url: URL,
        frameNumber: Int,
        flag: PickFlag = .unflagged,
        rating: Int = 0,
        hasEdits: Bool = false,
        isPrinted: Bool = false,
        metadata: RAWMetadata? = nil
    ) {
        self.id = url
        self.url = url
        self.fileName = url.lastPathComponent
        self.frameNumber = frameNumber
        self.flag = flag
        self.rating = rating
        self.hasEdits = hasEdits
        self.isPrinted = isPrinted
        self.metadata = metadata
    }

    /// 35mm-style frame code, e.g. "01A", "12A"
    public var frameCode: String {
        String(format: "%02dA", frameNumber)
    }
}

public struct FilmRoll: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var folderPath: String
    public var addedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        folderPath: String,
        addedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.folderPath = folderPath
        self.addedAt = addedAt
    }

    public var folderURL: URL {
        URL(fileURLWithPath: folderPath).standardizedFileURL
    }

    public var isAvailable: Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: folderPath, isDirectory: &isDir) && isDir.boolValue
    }
}
