import Foundation

public enum LibraryScanner {
    /// Scans a list of files and/or directories, returning deduplicated, naturally sorted RAW file URLs.
    public static func scan(urls: [URL], recursive: Bool = false) -> [URL] {
        var found: [URL] = []
        var seen = Set<String>()
        let fm = FileManager.default

        for url in urls {
            let standardized = url.standardizedFileURL
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: standardized.path, isDirectory: &isDir) else { continue }

            if isDir.boolValue {
                let options: FileManager.DirectoryEnumerationOptions = recursive
                    ? [.skipsHiddenFiles]
                    : [.skipsHiddenFiles, .skipsSubdirectoryDescendants]

                if let enumerator = fm.enumerator(
                    at: standardized,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: options
                ) {
                    for case let fileURL as URL in enumerator {
                        let stdFile = fileURL.standardizedFileURL
                        if RAWLoader.isSupportedRAW(url: stdFile) {
                            let key = stdFile.path
                            if seen.insert(key).inserted {
                                found.append(stdFile)
                            }
                        }
                    }
                }
            } else {
                if RAWLoader.isSupportedRAW(url: standardized) {
                    let key = standardized.path
                    if seen.insert(key).inserted {
                        found.append(standardized)
                    }
                }
            }
        }

        return found.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
    }
}
