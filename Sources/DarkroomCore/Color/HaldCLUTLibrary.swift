import Foundation

public enum HaldCLUTCategory: String, CaseIterable, Identifiable, Sendable {
    case color = "Color"
    case blackAndWhite = "Black-and-White"
    case other = "Other"

    public var id: String { rawValue }
}

public struct HaldCLUTEntry: Identifiable, Hashable, Sendable {
    public let id: String          // Relative path under root, e.g. "Color/Kodak/Kodak Portra 400.png"
    public let presetKey: String   // "hald:<id>"
    public let name: String        // Filename without extension
    public let category: HaldCLUTCategory
    public let brand: String       // Subfolder name, e.g. "Kodak", "Fuji", "Ilford"
    public let url: URL

    public init(id: String, name: String, category: HaldCLUTCategory, brand: String, url: URL) {
        self.id = id
        self.presetKey = "hald:\(id)"
        self.name = name
        self.category = category
        self.brand = brand
        self.url = url
    }
}

public final class HaldCLUTLibrary: @unchecked Sendable {
    private let lock = NSLock()
    private var cache: [String: LUT3D] = [:]
    private var lruOrder: [String] = []
    private let maxCacheSize: Int

    public init(maxCacheSize: Int = 16) {
        self.maxCacheSize = max(1, maxCacheSize)
    }

    public static func discoverDefaultDirectory() -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []

        // 1. Current working directory
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        candidates.append(cwd.appendingPathComponent("HaldCLUT", isDirectory: true))

        // 2. Walk up from executable path (e.g. .build/arm64-apple-macosx/debug/darkroom)
        if let execURL = Bundle.main.executableURL {
            var dir = execURL.deletingLastPathComponent()
            for _ in 0..<5 {
                candidates.append(dir.appendingPathComponent("HaldCLUT", isDirectory: true))
                dir = dir.deletingLastPathComponent()
            }
        }

        // 3. App bundle Resources
        if let resURL = Bundle.main.resourceURL {
            candidates.append(resURL.appendingPathComponent("HaldCLUT", isDirectory: true))
        }

        for candidate in candidates {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: candidate.path, isDirectory: &isDir), isDir.boolValue {
                return candidate.standardizedFileURL
            }
        }
        return nil
    }

    public static func scan(directory: URL) -> [HaldCLUTEntry] {
        let fm = FileManager.default
        let root = directory.standardizedFileURL
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue else {
            return []
        }

        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let rootPath = root.path.hasSuffix("/") ? root.path : root.path + "/"
        var entries: [HaldCLUTEntry] = []

        for case let fileURL as URL in enumerator {
            let std = fileURL.standardizedFileURL
            guard std.pathExtension.lowercased() == "png" else { continue }

            let relPath = std.path.hasPrefix(rootPath)
                ? String(std.path.dropFirst(rootPath.count))
                : std.lastPathComponent

            let components = relPath.split(separator: "/").map(String.init)
            let category: HaldCLUTCategory
            let brand: String

            if components.count >= 3 {
                if components[0].caseInsensitiveCompare("Color") == .orderedSame {
                    category = .color
                } else if components[0].caseInsensitiveCompare("Black-and-White") == .orderedSame {
                    category = .blackAndWhite
                } else {
                    category = .other
                }
                brand = components[1]
            } else if components.count == 2 {
                if components[0].caseInsensitiveCompare("Color") == .orderedSame {
                    category = .color
                } else if components[0].caseInsensitiveCompare("Black-and-White") == .orderedSame {
                    category = .blackAndWhite
                } else {
                    category = .other
                }
                brand = "General"
            } else {
                category = .other
                brand = "General"
            }

            let name = std.deletingPathExtension().lastPathComponent
            entries.append(HaldCLUTEntry(
                id: relPath,
                name: name,
                category: category,
                brand: brand,
                url: std
            ))
        }

        return entries.sorted { lhs, rhs in
            if lhs.category != rhs.category {
                return lhs.category.rawValue < rhs.category.rawValue
            }
            if lhs.brand != rhs.brand {
                return lhs.brand.localizedStandardCompare(rhs.brand) == .orderedAscending
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    public func loadLUT(for entry: HaldCLUTEntry) throws -> LUT3D {
        lock.lock()
        if let cached = cache[entry.presetKey] {
            if let idx = lruOrder.firstIndex(of: entry.presetKey) {
                lruOrder.remove(at: idx)
                lruOrder.append(entry.presetKey)
            }
            lock.unlock()
            return cached
        }
        lock.unlock()

        let parsed = try LUTParser.parseHaldCLUT(url: entry.url, maxCubeSize: 48)

        lock.lock()
        cache[entry.presetKey] = parsed
        lruOrder.append(entry.presetKey)
        while lruOrder.count > maxCacheSize {
            let evicted = lruOrder.removeFirst()
            cache.removeValue(forKey: evicted)
        }
        lock.unlock()

        return parsed
    }
}
