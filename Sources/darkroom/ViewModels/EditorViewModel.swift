import Foundation
import SwiftUI
import Metal
import CoreImage
import AppKit
import UniformTypeIdentifiers
import DarkroomCore

enum WorkspaceMode: String, CaseIterable {
    case contactSheet
    case darkroom
}

enum FilmShelfFilter: String, CaseIterable {
    case all, favorites, color, bw
}

enum LoupeMagnification: Int, CaseIterable, Identifiable {
    case x2 = 2
    case x4 = 4
    case x8 = 8

    var id: Int { rawValue }
    var label: String { "\(rawValue)×" }
    var factor: CGFloat { CGFloat(rawValue) }

    func stepped(up: Bool) -> LoupeMagnification {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return self }
        let next = up ? min(all.count - 1, idx + 1) : max(0, idx - 1)
        return all[next]
    }
}

@MainActor
final class EditorViewModel: ObservableObject {
    @Published var workspaceMode: WorkspaceMode = .contactSheet {
        didSet {
            if workspaceMode == .contactSheet && isLoupeMode, let url = selectedItemURL {
                loadLoupePreview(for: url)
            }
        }
    }

    // Active Darkroom photo parameters
    @Published var params = EditParameters() {
        didSet {
            if params != oldValue {
                reprocess()
                persistCurrentEdits()
            }
        }
    }

    @Published var metadata: RAWMetadata?
    @Published var isLoading = false
    @Published var isExporting = false
    @Published var exportProgress: Double = 0
    @Published var errorMessage: String?
    @Published var showBefore = false {
        didSet {
            if showBefore != oldValue && !isSuppressingPersist {
                reprocess()
            }
        }
    }
    @Published var isCropping = false {
        didSet {
            guard isCropping != oldValue else { return }
            if isCropping {
                isOpticalLoupeActive = false
                resetZoom()
                draftCrop = CGRect(
                    x: CGFloat(params.geometry.cropX),
                    y: CGFloat(params.geometry.cropY),
                    width: CGFloat(params.geometry.cropWidth),
                    height: CGFloat(params.geometry.cropHeight)
                )
                reprocess()
            } else {
                var next = params
                next.geometry.cropX = Float(draftCrop.origin.x)
                next.geometry.cropY = Float(draftCrop.origin.y)
                next.geometry.cropWidth = Float(draftCrop.width)
                next.geometry.cropHeight = Float(draftCrop.height)
                if next != params {
                    params = next
                } else {
                    reprocess()
                }
            }
        }
    }
    @Published var isStraightening = false
    @Published var draftCrop: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)
    @Published var zoomScale: CGFloat = 1.0 {
        didSet {
            if zoomScale > 1.01 && isOpticalLoupeActive {
                isOpticalLoupeActive = false
            }
        }
    }
    @Published var panOffset: CGSize = .zero
    @Published var isOpticalLoupeActive: Bool = false {
        didSet {
            if isOpticalLoupeActive && zoomScale > 1.01 {
                resetZoom()
            }
        }
    }
    @Published var loupeMagnification: LoupeMagnification = .x4
    @Published var isLightTableLit: Bool = true
    @Published var captureDates: [URL: String] = [:]
    @Published var navigationDirection: Int = 1
    @Published var frameTransitionToken: Int = 0
    @Published var showExportSheet = false
    @Published var showSettingsSheet = false
    @Published var histogram: HistogramData?
    @Published var isUpgradingFullRes = false
    @Published var isFullResReady = false
    @Published private(set) var renderVersion: Int = 0
    @Published var filmShelfFilter: FilmShelfFilter = .all

    // Library / Contact Sheet state
    @Published var libraryItems: [FilmFrame] = []
    @Published var selectedItemURL: URL?
    @Published var thumbnails: [URL: NSImage] = [:]
    @Published var loupeImage: NSImage?
    @Published var loupeImageURL: URL?
    @Published var developedLoupeImage: NSImage?
    @Published var developedLoupeImageURL: URL?
    @Published var isRenderingLoupeDeveloped: Bool = false
    @Published var isLightTableShowDeveloped: Bool = true {
        didSet {
            if isLoupeMode, let url = selectedItemURL {
                loadDevelopedLoupeIfNeeded(for: url)
            }
        }
    }
    @Published var filter = LibraryFilter() {
        didSet {
            let items = filteredItems
            let needsReselect = filter.flagFilter != oldValue.flagFilter
                || selectedItemURL == nil
                || !items.contains(where: { $0.url == selectedItemURL })
            if needsReselect {
                let firstURL = items.first?.url
                selectedItemURL = firstURL
                if isLoupeMode {
                    if let firstURL {
                        loadLoupePreview(for: firstURL)
                    } else {
                        loupeImage = nil
                        loupeImageURL = nil
                        developedLoupeImage = nil
                        developedLoupeImageURL = nil
                    }
                }
            }
        }
    }
    @Published var gridColumnSize: CGFloat = 210
    @Published var isLoupeMode = true

    // Active Rolls Workbench & Safe Reject Trash
    @Published var rolls: [FilmRoll] = []
    @Published var activeRollID: UUID?
    @Published var rollStats: [UUID: (total: Int, picked: Int, rejected: Int)] = [:]
    @Published var showRollsSidebar: Bool = true
    @Published var showRejectReviewSheet: Bool = false

    let settings: AppSettings
    let renderEngine: RenderEngine?
    private let rawLoader = RAWLoader()
    private let exporter = JPEGExporter()
    private let catalogStore = CatalogStore()
    private let rollStore = RollStore()
    private let filmCatalog = CuratedFilmCatalog()

    private(set) var proxyTexture: MTLTexture?
    private(set) var outputTexture: MTLTexture?
    private(set) var fullResTexture: MTLTexture?
    private(set) var fullResOutputTexture: MTLTexture?
    private var currentActiveURL: URL?
    private var thumbnailTask: Task<Void, Never>?
    private var loupePreviewTask: Task<Void, Never>?
    private var developedLoupeTask: Task<Void, Never>?
    private var developedLoupeCache: [URL: (edits: EditParameters, image: NSImage)] = [:]
    private var fullResDecodeTask: Task<Void, Never>?
    private var fullResRenderTask: Task<Void, Never>?
    private var saveDebounceTask: Task<Void, Never>?
    private var isSuppressingPersist = false
    private var isPreviewRendering = false
    private var hasPendingPreviewRender = false
    private var previewGeneration: Int = 0

    var filteredItems: [FilmFrame] {
        libraryItems.filter { filter.matches($0) }
    }

    var rejectedItems: [FilmFrame] {
        libraryItems.filter { $0.flag == .rejected }
    }

    var activeRoll: FilmRoll? {
        guard let id = activeRollID else { return nil }
        return rolls.first { $0.id == id }
    }

    var flagCounts: (all: Int, picked: Int, unflagged: Int, rejected: Int) {
        var p = 0, u = 0, r = 0
        for item in libraryItems {
            switch item.flag {
            case .picked: p += 1
            case .unflagged: u += 1
            case .rejected: r += 1
            }
        }
        return (libraryItems.count, p, u, r)
    }

    var selectedLibraryItem: FilmFrame? {
        guard let url = selectedItemURL else { return nil }
        return libraryItems.first { $0.url == url }
    }

    var activeLUT: LUT3D? {
        resolveLUT(for: params.filmLUT)
    }

    func resolveLUT(for filmSettings: FilmLUTSettings) -> LUT3D? {
        filmCatalog.loadLUT(for: filmSettings.selectedPresetID)
    }

    var displayTexture: MTLTexture? {
        fullResOutputTexture ?? outputTexture ?? proxyTexture
    }

    var isDisplayingLinearFallback: Bool {
        fullResOutputTexture == nil && outputTexture == nil
    }

    init(settings: AppSettings) {
        self.settings = settings
        do {
            self.renderEngine = try RenderEngine()
        } catch {
            self.renderEngine = nil
            self.errorMessage = error.localizedDescription
        }
    }

    // MARK: - Import & Scanning

    func openFolderDialog() {
        let panel = NSOpenPanel()
        panel.title = settings.t(.openFolder)
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        if panel.runModal() == .OK, let folderURL = panel.url {
            importURLs([folderURL], openFirstInDarkroom: false)
        }
    }

    func openRAWFilesDialog() {
        let panel = NSOpenPanel()
        panel.title = settings.t(.openRAW)
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [
            UTType(filenameExtension: "nef") ?? .rawImage,
            UTType(filenameExtension: "dng") ?? .rawImage,
            UTType(filenameExtension: "arw") ?? .rawImage,
            UTType(filenameExtension: "cr2") ?? .rawImage,
            UTType(filenameExtension: "cr3") ?? .rawImage,
            UTType(filenameExtension: "raf") ?? .rawImage,
            .rawImage
        ]
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            let singleFile = panel.urls.count == 1 ? panel.urls.first : nil
            importURLs(panel.urls, openFirstInDarkroom: singleFile != nil, preferredURL: singleFile)
        }
    }

    func handleDroppedURLs(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        if urls.count == 1 {
            var isDir: ObjCBool = false
            let url = urls[0]
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
                if isDir.boolValue {
                    importURLs([url], openFirstInDarkroom: false)
                } else if RAWLoader.isSupportedRAW(url: url) {
                    // Single RAW dropped: also scan sibling RAWs in its folder for the filmstrip
                    let parent = url.deletingLastPathComponent()
                    importURLs([parent], openFirstInDarkroom: true, preferredURL: url.standardizedFileURL)
                } else {
                    errorMessage = RAWLoaderError.unsupportedFormat(url.pathExtension).localizedDescription
                }
                return
            }
        }
        importURLs(urls, openFirstInDarkroom: false)
    }

    func handleCLIArgument(path: String) {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else {
            errorMessage = RAWLoaderError.fileNotFound(url).localizedDescription
            return
        }
        if isDir.boolValue {
            importURLs([url], openFirstInDarkroom: false)
        } else if RAWLoader.isSupportedRAW(url: url) {
            let parent = url.deletingLastPathComponent()
            importURLs([parent], openFirstInDarkroom: true, preferredURL: url)
        } else {
            errorMessage = RAWLoaderError.unsupportedFormat(url.pathExtension).localizedDescription
        }
    }

    func importURLs(_ urls: [URL], openFirstInDarkroom: Bool, preferredURL: URL? = nil) {
        let scanned = LibraryScanner.scan(urls: urls, recursive: false)
        guard !scanned.isEmpty else {
            errorMessage = settings.t(.noRAWsFoundInDrop)
            return
        }

        let newItems: [FilmFrame] = scanned.enumerated().map { idx, url in
            let rec = catalogStore.record(for: url)
            return FilmFrame(
                url: url,
                frameNumber: idx + 1,
                flag: rec.flag,
                rating: rec.rating,
                hasEdits: rec.hasEdits,
                isPrinted: rec.isPrinted,
                metadata: nil
            )
        }

        // Persist as an active roll when importing a directory or sibling folder
        let rollFolderURL: URL? = {
            if let first = urls.first {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: first.path, isDirectory: &isDir), isDir.boolValue {
                    return first.standardizedFileURL
                }
            }
            return scanned.first?.deletingLastPathComponent().standardizedFileURL
        }()

        if let folderURL = rollFolderURL {
            let roll = rollStore.upsertRoll(folderURL: folderURL)
            self.rolls = rollStore.rolls
            self.activeRollID = roll.id
            updateStats(for: roll.id, items: newItems)
        }

        self.libraryItems = newItems
        let targetURL = preferredURL ?? newItems.first?.url
        self.selectedItemURL = targetURL
        loadThumbnails(for: newItems)

        if openFirstInDarkroom, let target = targetURL {
            openInDarkroom(target)
        } else {
            workspaceMode = .contactSheet
            if let target = targetURL {
                loadLoupePreview(for: target)
            }
        }
    }

    // MARK: - Active Rolls Session Persistence

    func restoreLastSessionIfNeeded() {
        rolls = rollStore.rolls
        activeRollID = rollStore.activeRollID
        guard libraryItems.isEmpty, !rolls.isEmpty else { return }
        if let targetID = activeRollID, rolls.contains(where: { $0.id == targetID }) {
            selectRoll(targetID)
        } else if let first = rolls.first {
            selectRoll(first.id)
        }
    }

    func selectRoll(_ id: UUID) {
        guard let roll = rolls.first(where: { $0.id == id }) else { return }
        activeRollID = id
        rollStore.setActiveRoll(id)
        workspaceMode = .contactSheet
        loupeImage = nil

        guard roll.isAvailable else {
            libraryItems = []
            selectedItemURL = nil
            return
        }

        let scanned = LibraryScanner.scan(urls: [roll.folderURL], recursive: false)
        let items: [FilmFrame] = scanned.enumerated().map { idx, url in
            let rec = catalogStore.record(for: url)
            return FilmFrame(
                url: url,
                frameNumber: idx + 1,
                flag: rec.flag,
                rating: rec.rating,
                hasEdits: rec.hasEdits,
                isPrinted: rec.isPrinted,
                metadata: nil
            )
        }
        libraryItems = items
        selectedItemURL = items.first?.url
        updateStats(for: id, items: items)
        loadThumbnails(for: items)
        if isLoupeMode, let firstURL = selectedItemURL {
            loadLoupePreview(for: firstURL)
        }
    }

    func rescanRoll(_ id: UUID) {
        selectRoll(id)
    }

    func renameRoll(_ id: UUID, to newTitle: String) {
        rollStore.renameRoll(id: id, title: newTitle)
        rolls = rollStore.rolls
    }

    func closeRoll(_ id: UUID) {
        if activeRollID == id {
            let urls = libraryItems.map(\.url)
            catalogStore.removeRecords(for: urls)
            for u in urls { thumbnails.removeValue(forKey: u) }
        } else if let roll = rolls.first(where: { $0.id == id }), roll.isAvailable {
            let urls = LibraryScanner.scan(urls: [roll.folderURL], recursive: false)
            catalogStore.removeRecords(for: urls)
        }
        rollStats.removeValue(forKey: id)
        rollStore.removeRoll(id: id)
        rolls = rollStore.rolls
        activeRollID = rollStore.activeRollID

        if let nextID = activeRollID {
            selectRoll(nextID)
        } else {
            libraryItems = []
            selectedItemURL = nil
            loupeImage = nil
            currentActiveURL = nil
            metadata = nil
            previewGeneration &+= 1
            hasPendingPreviewRender = false
            proxyTexture = nil
            outputTexture = nil
            fullResTexture = nil
            fullResOutputTexture = nil
            workspaceMode = .contactSheet
        }
    }

    private func updateStats(for rollID: UUID?, items: [FilmFrame]) {
        guard let id = rollID else { return }
        var p = 0, r = 0
        for item in items {
            if item.flag == .picked { p += 1 }
            else if item.flag == .rejected { r += 1 }
        }
        rollStats[id] = (items.count, p, r)
    }

    // MARK: - Safe Reject Trash

    func rejectedTotalBytes() -> Int64 {
        var total: Int64 = 0
        for item in rejectedItems {
            if let attrs = try? FileManager.default.attributesOfItem(atPath: item.url.path),
               let size = attrs[.size] as? NSNumber {
                total += size.int64Value
            }
        }
        return total
    }

    func rescueFromRejected(_ url: URL) {
        setFlag(.unflagged, for: url)
    }

    @discardableResult
    func trashRejectedOriginals() -> (trashedCount: Int, freedBytes: Int64, failedCount: Int) {
        let targets = rejectedItems
        var trashedURLs: [URL] = []
        var freedBytes: Int64 = 0
        var failedCount = 0

        for item in targets {
            let fileSize = ((try? FileManager.default.attributesOfItem(atPath: item.url.path))?[.size] as? NSNumber)?.int64Value ?? 0
            do {
                try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                trashedURLs.append(item.url)
                freedBytes += fileSize
            } catch {
                failedCount += 1
            }
        }

        if !trashedURLs.isEmpty {
            let trashedSet = Set(trashedURLs)
            catalogStore.removeRecords(for: trashedURLs)
            libraryItems.removeAll { trashedSet.contains($0.url) }
            for u in trashedURLs {
                thumbnails.removeValue(forKey: u)
            }
            if let sel = selectedItemURL, trashedSet.contains(sel) {
                selectedItemURL = libraryItems.first?.url
                loupeImage = nil
                if isLoupeMode, let firstURL = selectedItemURL {
                    loadLoupePreview(for: firstURL)
                }
            }
            if let active = currentActiveURL, trashedSet.contains(active) {
                currentActiveURL = nil
                metadata = nil
                previewGeneration &+= 1
                hasPendingPreviewRender = false
                proxyTexture = nil
                outputTexture = nil
                fullResTexture = nil
                fullResOutputTexture = nil
                workspaceMode = .contactSheet
            }
            // Re-number remaining frames sequentially
            for i in libraryItems.indices {
                let old = libraryItems[i]
                libraryItems[i] = FilmFrame(
                    url: old.url,
                    frameNumber: i + 1,
                    flag: old.flag,
                    rating: old.rating,
                    hasEdits: old.hasEdits,
                    isPrinted: old.isPrinted,
                    metadata: old.metadata
                )
            }
            updateStats(for: activeRollID, items: libraryItems)
        }

        return (trashedURLs.count, freedBytes, failedCount)
    }

    // MARK: - Thumbnails & Loupe

    private func loadThumbnails(for items: [FilmFrame]) {
        thumbnailTask?.cancel()
        let loader = rawLoader
        thumbnailTask = Task.detached(priority: .utility) {
            for item in items {
                if Task.isCancelled { return }
                let url = item.url
                let alreadyCached = await MainActor.run { self.thumbnails[url] != nil }
                if alreadyCached { continue }

                if let cgImg = loader.loadThumbnail(from: url, maxPixelSize: 480) {
                    await MainActor.run {
                        let nsImg = NSImage(cgImage: cgImg, size: NSSize(width: cgImg.width, height: cgImg.height))
                        self.thumbnails[url] = nsImg
                    }
                }
            }
        }
    }

    func appliedFilmStock(for url: URL) -> CuratedFilmStock? {
        let presetID = catalogStore.record(for: url).edits.filmLUT.selectedPresetID
        return CuratedFilmCatalog.stock(for: presetID)
    }

    func loadLoupePreview(for url: URL) {
        loupePreviewTask?.cancel()
        if loupeImageURL != url {
            loupeImage = nil
            loupeImageURL = nil
        }

        let loader = rawLoader
        let needsCaptureDate = captureDates[url] == nil
        loupePreviewTask = Task.detached(priority: .userInitiated) {
            // Brief debounce so holding arrow keys skips intermediate 3200px decodes
            try? await Task.sleep(nanoseconds: 35_000_000)
            if Task.isCancelled { return }

            let cgImg = loader.loadThumbnail(from: url, maxPixelSize: 3200)
            if Task.isCancelled { return }
            let captureDate = needsCaptureDate ? loader.loadCaptureDateString(from: url) : nil
            if Task.isCancelled { return }

            await MainActor.run {
                if let captureDate {
                    self.captureDates[url] = captureDate
                }
                if self.selectedItemURL == url, let cgImg {
                    let nsImg = NSImage(cgImage: cgImg, size: NSSize(width: cgImg.width, height: cgImg.height))
                    self.loupeImage = nsImg
                    self.loupeImageURL = url
                }
            }
        }
        loadDevelopedLoupeIfNeeded(for: url)
    }

    func loadDevelopedLoupeIfNeeded(for url: URL) {
        developedLoupeTask?.cancel()
        guard isLightTableShowDeveloped else {
            developedLoupeImage = nil
            developedLoupeImageURL = nil
            isRenderingLoupeDeveloped = false
            return
        }

        let edits = catalogStore.record(for: url).edits
        guard edits != EditParameters() else {
            developedLoupeImage = nil
            developedLoupeImageURL = nil
            isRenderingLoupeDeveloped = false
            return
        }

        if let cached = developedLoupeCache[url], cached.edits == edits {
            developedLoupeImage = cached.image
            developedLoupeImageURL = url
            isRenderingLoupeDeveloped = false
            return
        }

        guard let engine = renderEngine else { return }
        let lut = resolveLUT(for: edits.filmLUT)
        let grainPhysics = settings.grainPhysics
        let loader = rawLoader

        developedLoupeImage = nil
        developedLoupeImageURL = nil
        isRenderingLoupeDeveloped = true

        developedLoupeTask = Task.detached(priority: .userInitiated) {
            do {
                try? await Task.sleep(nanoseconds: 35_000_000)
                if Task.isCancelled { return }

                let sourceTex = try loader.decodeToLinearTexture(
                    url: url,
                    maxLongEdge: 2048,
                    device: engine.device,
                    ciContext: engine.ciContext
                )
                if Task.isCancelled { return }

                let renderedTex = try engine.render(
                    source: sourceTex,
                    params: edits,
                    lut: lut,
                    targetMaxLongEdge: 2048,
                    grainPhysics: grainPhysics,
                    grainSeed: RenderEngine.grainSeed(for: url)
                )
                if Task.isCancelled { return }

                guard let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB),
                      let extSRGB = CGColorSpace(name: CGColorSpace.extendedSRGB),
                      var ciImage = CIImage(mtlTexture: renderedTex, options: [.colorSpace: extSRGB]) else {
                    await MainActor.run { self.isRenderingLoupeDeveloped = false }
                    return
                }
                let w = CGFloat(renderedTex.width)
                let h = CGFloat(renderedTex.height)
                ciImage = ciImage.transformed(by: CGAffineTransform(scaleX: 1, y: -1).translatedBy(x: 0, y: -h))

                guard let cgImage = engine.ciContext.createCGImage(
                    ciImage,
                    from: CGRect(x: 0, y: 0, width: w, height: h),
                    format: .RGBA8,
                    colorSpace: srgbSpace
                ) else {
                    await MainActor.run { self.isRenderingLoupeDeveloped = false }
                    return
                }
                if Task.isCancelled { return }

                let nsImgSize = NSSize(width: cgImage.width, height: cgImage.height)
                await MainActor.run {
                    let nsImg = NSImage(cgImage: cgImage, size: nsImgSize)
                    if self.developedLoupeCache.count >= 24, let firstKey = self.developedLoupeCache.keys.first {
                        self.developedLoupeCache.removeValue(forKey: firstKey)
                    }
                    self.developedLoupeCache[url] = (edits, nsImg)
                    if self.selectedItemURL == url && self.isLightTableShowDeveloped {
                        self.developedLoupeImage = nsImg
                        self.developedLoupeImageURL = url
                    }
                    self.isRenderingLoupeDeveloped = false
                }
            } catch {
                await MainActor.run {
                    self.isRenderingLoupeDeveloped = false
                }
            }
        }
    }

    // MARK: - Selection & Culling

    func selectItem(_ url: URL) {
        if let oldURL = selectedItemURL, oldURL != url {
            let list = filteredItems
            if let oldIdx = list.firstIndex(where: { $0.url == oldURL }),
               let newIdx = list.firstIndex(where: { $0.url == url }) {
                navigationDirection = newIdx >= oldIdx ? 1 : -1
                frameTransitionToken &+= 1
            }
        }
        selectedItemURL = url
        if isLoupeMode {
            loadLoupePreview(for: url)
        }
    }

    func selectNextPhoto() {
        let list = filteredItems
        guard !list.isEmpty else { return }
        guard let current = selectedItemURL,
              let idx = list.firstIndex(where: { $0.url == current }) else {
            let first = list[0].url
            selectItem(first)
            if workspaceMode == .darkroom { openInDarkroom(first) }
            return
        }
        let nextIdx = min(list.count - 1, idx + 1)
        let nextURL = list[nextIdx].url
        selectItem(nextURL)
        if workspaceMode == .darkroom && nextURL != current {
            openInDarkroom(nextURL)
        }
    }

    func selectPreviousPhoto() {
        let list = filteredItems
        guard !list.isEmpty else { return }
        guard let current = selectedItemURL,
              let idx = list.firstIndex(where: { $0.url == current }) else {
            let first = list[0].url
            selectItem(first)
            if workspaceMode == .darkroom { openInDarkroom(first) }
            return
        }
        let prevIdx = max(0, idx - 1)
        let prevURL = list[prevIdx].url
        selectItem(prevURL)
        if workspaceMode == .darkroom && prevURL != current {
            openInDarkroom(prevURL)
        }
    }

    func setFlag(_ flag: PickFlag, for url: URL? = nil) {
        guard let target = url ?? selectedItemURL else { return }
        catalogStore.update(url: target, flag: flag)
        catalogStore.save()
        if let idx = libraryItems.firstIndex(where: { $0.url == target }) {
            libraryItems[idx].flag = flag
        }
        updateStats(for: activeRollID, items: libraryItems)
    }

    func setRating(_ rating: Int, for url: URL? = nil) {
        guard let target = url ?? selectedItemURL else { return }
        let clamped = max(0, min(5, rating))
        catalogStore.update(url: target, rating: clamped)
        catalogStore.save()
        if let idx = libraryItems.firstIndex(where: { $0.url == target }) {
            libraryItems[idx].rating = clamped
        }
    }

    // MARK: - Darkroom Loading & Processing

    func openInLightTable(_ url: URL) {
        selectItem(url)
        isLoupeMode = true
        loadLoupePreview(for: url)
    }

    func openInDarkroom(_ url: URL) {
        if let oldURL = selectedItemURL, oldURL != url {
            let list = filteredItems
            if let oldIdx = list.firstIndex(where: { $0.url == oldURL }),
               let newIdx = list.firstIndex(where: { $0.url == url }) {
                navigationDirection = newIdx >= oldIdx ? 1 : -1
                frameTransitionToken &+= 1
            }
        }
        selectedItemURL = url
        workspaceMode = .darkroom
        loadRAWIntoDarkroom(url: url)
    }

    func loadRAWIntoDarkroom(url: URL) {
        guard let engine = renderEngine else {
            errorMessage = "Metal render engine is unavailable."
            return
        }
        guard RAWLoader.isSupportedRAW(url: url) else {
            errorMessage = RAWLoaderError.unsupportedFormat(url.pathExtension).localizedDescription
            return
        }

        // Persist edits of the previous photo before switching
        persistCurrentEdits()

        fullResDecodeTask?.cancel()
        fullResRenderTask?.cancel()
        fullResTexture = nil
        fullResOutputTexture = nil
        isFullResReady = false
        isUpgradingFullRes = true

        isLoading = true
        errorMessage = nil

        let savedEdits = catalogStore.record(for: url).edits

        Task.detached(priority: .userInitiated) { [rawLoader] in
            do {
                let meta = try rawLoader.loadMetadata(from: url)
                let tex = try rawLoader.decodeToLinearTexture(
                    url: url,
                    maxLongEdge: 2048,
                    device: engine.device,
                    ciContext: engine.ciContext
                )
                await MainActor.run {
                    self.isSuppressingPersist = true
                    self.currentActiveURL = url
                    self.metadata = meta
                    self.previewGeneration &+= 1
                    self.hasPendingPreviewRender = false
                    self.proxyTexture = tex
                    self.params = savedEdits
                    self.draftCrop = CGRect(
                        x: CGFloat(savedEdits.geometry.cropX),
                        y: CGFloat(savedEdits.geometry.cropY),
                        width: CGFloat(savedEdits.geometry.cropWidth),
                        height: CGFloat(savedEdits.geometry.cropHeight)
                    )
                    self.isCropping = false
                    self.isStraightening = false
                    self.zoomScale = 1.0
                    self.panOffset = .zero
                    self.showBefore = false
                    self.isLoading = false
                    self.isSuppressingPersist = false
                    self.reprocess()

                    if let idx = self.libraryItems.firstIndex(where: { $0.url == url }) {
                        self.libraryItems[idx].metadata = meta
                    }

                    self.startFullResDecode(for: url)
                }
            } catch {
                await MainActor.run {
                    self.isLoading = false
                    self.isUpgradingFullRes = false
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func startFullResDecode(for url: URL) {
        guard let engine = renderEngine else { return }
        fullResDecodeTask?.cancel()
        isUpgradingFullRes = true

        fullResDecodeTask = Task.detached(priority: .userInitiated) { [rawLoader] in
            do {
                let fullTex = try rawLoader.decodeToLinearTexture(
                    url: url,
                    maxLongEdge: nil,
                    device: engine.device,
                    ciContext: engine.ciContext
                )
                if Task.isCancelled { return }
                await MainActor.run {
                    guard self.currentActiveURL == url else { return }
                    self.fullResTexture = fullTex
                    self.isFullResReady = true
                    self.scheduleFullResRender(immediate: true)
                }
            } catch {
                await MainActor.run {
                    if self.currentActiveURL == url {
                        self.isUpgradingFullRes = false
                    }
                }
            }
        }
    }

    private func scheduleFullResRender(immediate: Bool) {
        fullResRenderTask?.cancel()
        guard let engine = renderEngine,
              let fullTex = fullResTexture,
              let url = currentActiveURL else {
            return
        }

        let snapshotParams = params
        let snapshotBefore = showBefore
        let renderParams = snapshotBefore ? EditParameters(geometry: snapshotParams.geometry) : snapshotParams
        let snapshotLUT: LUT3D? = snapshotBefore ? nil : activeLUT
        let snapshotPhysics = settings.grainPhysics
        if immediate && !isUpgradingFullRes {
            isUpgradingFullRes = true
        }

        fullResRenderTask = Task.detached(priority: .userInitiated) {
            if !immediate {
                try? await Task.sleep(nanoseconds: 260_000_000)
                if Task.isCancelled { return }
                await MainActor.run {
                    guard self.currentActiveURL == url, !Task.isCancelled else { return }
                    if !self.isUpgradingFullRes {
                        self.isUpgradingFullRes = true
                    }
                }
            }
            if Task.isCancelled { return }

            do {
                let rendered = try engine.render(
                    source: fullTex,
                    params: renderParams,
                    lut: snapshotLUT,
                    targetMaxLongEdge: nil,
                    storageMode: .private,
                    grainPhysics: snapshotPhysics,
                    generateMipmaps: true,
                    grainSeed: RenderEngine.grainSeed(for: url)
                )
                if Task.isCancelled { return }
                await MainActor.run {
                    guard self.currentActiveURL == url,
                          self.params == snapshotParams,
                          self.showBefore == snapshotBefore else {
                        return
                    }
                    self.fullResOutputTexture = rendered
                    self.isUpgradingFullRes = false
                    self.renderVersion &+= 1
                }
            } catch {
                await MainActor.run {
                    if self.currentActiveURL == url {
                        self.isUpgradingFullRes = false
                    }
                }
            }
        }
    }

    private func persistCurrentEdits() {
        guard !isSuppressingPersist, let url = currentActiveURL else { return }
        catalogStore.update(url: url, edits: params)
        let edited = params != EditParameters()
        if let idx = libraryItems.firstIndex(where: { $0.url == url }) {
            if libraryItems[idx].hasEdits != edited || libraryItems[idx].isPrinted {
                libraryItems[idx].hasEdits = edited
                libraryItems[idx].isPrinted = false
            }
        }
        saveDebounceTask?.cancel()
        saveDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            self?.catalogStore.save()
        }
    }

    func reprocess() {
        guard renderEngine != nil, proxyTexture != nil else { return }

        fullResRenderTask?.cancel()
        if !isCropping && fullResTexture != nil {
            scheduleFullResRender(immediate: false)
        }

        if isPreviewRendering {
            hasPendingPreviewRender = true
            return
        }
        startPreviewRender()
    }

    private func startPreviewRender() {
        guard let engine = renderEngine, let source = proxyTexture else { return }
        var effectiveParams = showBefore ? EditParameters(geometry: params.geometry) : params
        if isCropping {
            effectiveParams.geometry.cropX = 0
            effectiveParams.geometry.cropY = 0
            effectiveParams.geometry.cropWidth = 1
            effectiveParams.geometry.cropHeight = 1
        }

        isPreviewRendering = true
        hasPendingPreviewRender = false
        let generation = previewGeneration
        let lut: LUT3D? = showBefore ? nil : activeLUT
        let physics = settings.grainPhysics

        let grainSeed = currentActiveURL.map { RenderEngine.grainSeed(for: $0) } ?? 0

        engine.renderPreviewAsync(
            source: source,
            params: effectiveParams,
            lut: lut,
            grainPhysics: physics,
            grainSeed: grainSeed
        ) { result in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.isPreviewRendering = false
                if self.previewGeneration == generation {
                    switch result {
                    case .success(let (outTex, hist)):
                        self.outputTexture = outTex
                        self.fullResOutputTexture = nil
                        self.histogram = hist
                        self.renderVersion &+= 1
                    case .failure(let error):
                        self.errorMessage = error.localizedDescription
                    }
                }
                if self.hasPendingPreviewRender && self.proxyTexture != nil {
                    self.startPreviewRender()
                }
            }
        }
    }

    func resetAll() {
        params = EditParameters()
        draftCrop = CGRect(x: 0, y: 0, width: 1, height: 1)
        isCropping = false
        isStraightening = false
    }

    func applyAspectRatio(_ ratio: CropAspectRatio) {
        var next = params
        next.geometry.aspectRatio = ratio

        if let fixed = ratio.fixedRatio {
            let baseW = proxyTexture?.width ?? metadata?.width ?? 3
            let baseH = proxyTexture?.height ?? metadata?.height ?? 2
            let swapped = (next.geometry.rotationSteps90 % 2) != 0
            let rw = Double(swapped ? baseH : baseW)
            let rh = Double(swapped ? baseW : baseH)
            let rotatedAspect = max(0.01, rw / max(1.0, rh))
            let normalizedRatio = fixed / rotatedAspect

            let newW: CGFloat
            let newH: CGFloat
            if normalizedRatio >= 1.0 {
                newW = 1.0
                newH = CGFloat(1.0 / normalizedRatio)
            } else {
                newH = 1.0
                newW = CGFloat(normalizedRatio)
            }
            let rect = CGRect(
                x: (1.0 - newW) * 0.5,
                y: (1.0 - newH) * 0.5,
                width: newW,
                height: newH
            )
            if isCropping {
                params = next
                draftCrop = rect
            } else {
                next.geometry.cropX = Float(rect.origin.x)
                next.geometry.cropY = Float(rect.origin.y)
                next.geometry.cropWidth = Float(rect.width)
                next.geometry.cropHeight = Float(rect.height)
                params = next
            }
        } else if ratio == .original {
            let full = CGRect(x: 0, y: 0, width: 1, height: 1)
            if isCropping {
                params = next
                draftCrop = full
            } else {
                next.geometry.cropX = 0
                next.geometry.cropY = 0
                next.geometry.cropWidth = 1
                next.geometry.cropHeight = 1
                params = next
            }
        } else {
            params = next
        }
    }

    // MARK: - Zoom & Pan

    func setZoom(_ newScale: CGFloat) {
        let clamped = max(1.0, min(12.0, newScale))
        if clamped <= 1.01 {
            zoomScale = 1.0
            panOffset = .zero
        } else {
            zoomScale = clamped
        }
    }

    func zoomIn() {
        setZoom(zoomScale * 1.35)
    }

    func zoomOut() {
        setZoom(zoomScale / 1.35)
    }

    func resetZoom() {
        zoomScale = 1.0
        panOffset = .zero
    }

    func toggleDetailZoom() {
        if zoomScale > 1.05 {
            resetZoom()
        } else {
            setZoom(3.0)
        }
    }

    func toggleOpticalLoupe() {
        guard !isCropping else { return }
        isOpticalLoupeActive.toggle()
    }

    func stepLoupeMagnification(up: Bool) {
        loupeMagnification = loupeMagnification.stepped(up: up)
    }

    func clearCatalogCache() {
        catalogStore.clearCache()
        developedLoupeCache.removeAll()
        developedLoupeImage = nil
        for i in libraryItems.indices {
            libraryItems[i].flag = .unflagged
            libraryItems[i].rating = 0
            libraryItems[i].hasEdits = false
            libraryItems[i].isPrinted = false
        }
        updateStats(for: activeRollID, items: libraryItems)
        if currentActiveURL != nil {
            isSuppressingPersist = true
            params = EditParameters()
            isSuppressingPersist = false
            reprocess()
        }
    }

    // MARK: - Film Stock & Grain

    func selectStock(_ stock: CuratedFilmStock?) {
        let previousStock = CuratedFilmCatalog.stock(for: params.filmLUT.selectedPresetID)
        if let stock = stock {
            params.filmLUT.selectedPresetID = stock.id
            params.filmLUT.customLUTPath = nil
            params.filmLUT.inputSpace = .sRGB
            if stock.category == .blackAndWhite {
                params.filmLUT.intensity = 1.0
            } else if previousStock == nil || previousStock?.category == .blackAndWhite || params.filmLUT.intensity == 0 {
                params.filmLUT.intensity = 0.75
            }
        } else {
            params.filmLUT.selectedPresetID = nil
            params.filmLUT.customLUTPath = nil
            params.filmLUT.intensity = 0.75
        }
    }

    var visibleFilmStocks: [CuratedFilmStock] {
        let brandOrder = ["Darkroom", "Kodak", "Fuji", "Ilford", "Agfa", "Polaroid", "Rollei", "Lomography"]
        let filtered = CuratedFilmCatalog.allStocks.filter { stock in
            switch filmShelfFilter {
            case .all: return true
            case .favorites: return settings.favoriteStockIDs.contains(stock.id)
            case .color: return stock.category == .color
            case .bw: return stock.category == .blackAndWhite
            }
        }
        return brandOrder.flatMap { brand in
            filtered.filter { $0.brand == brand }
        }
    }

    func selectNextStock() {
        let list = visibleFilmStocks
        guard !list.isEmpty else { return }
        guard let currentID = params.filmLUT.selectedPresetID,
              let idx = list.firstIndex(where: { $0.id == currentID }) else {
            selectStock(list[0])
            return
        }
        let nextIdx = min(list.count - 1, idx + 1)
        if nextIdx != idx {
            selectStock(list[nextIdx])
        }
    }

    func selectPreviousStock() {
        let list = visibleFilmStocks
        guard let currentID = params.filmLUT.selectedPresetID else { return }
        guard let idx = list.firstIndex(where: { $0.id == currentID }) else {
            selectStock(nil)
            return
        }
        if idx == 0 {
            selectStock(nil)
        } else {
            selectStock(list[idx - 1])
        }
    }

    func selectGrainProfile(_ profile: GrainProfile) {
        params.grain = profile.defaultSettings
    }

    func rotate90(clockwise: Bool) {
        if isCropping {
            let old = draftCrop
            if clockwise {
                draftCrop = CGRect(
                    x: max(0, min(1, 1.0 - old.origin.y - old.height)),
                    y: max(0, min(1, old.origin.x)),
                    width: old.height,
                    height: old.width
                )
            } else {
                draftCrop = CGRect(
                    x: max(0, min(1, old.origin.y)),
                    y: max(0, min(1, 1.0 - old.origin.x - old.width)),
                    width: old.height,
                    height: old.width
                )
            }
        }
        var next = params
        next.geometry.rotate90(clockwise: clockwise)
        params = next
    }

    // MARK: - Single & Batch JPEG Export

    func exportJPEG(
        spec: JPEGExportSpec,
        to destinationURL: URL,
        completion: @escaping (Result<(URL, BlindDevelopRecipe?), Error>) -> Void
    ) {
        guard let engine = renderEngine, let meta = metadata else { return }
        let currentParams = params
        let currentLUT = activeLUT
        let currentPhysics = settings.grainPhysics
        // Each One-of-One print draws its own independent camera leak profile from its unique edition seed
        let recipe: BlindDevelopRecipe? = spec.oneOfOnePrint
            ? BlindDevelopRecipe.generate(editionNumber: settings.nextPrintEditionNumber(), roll: nil)
            : nil

        isExporting = true
        exportProgress = 0

        Task.detached(priority: .userInitiated) { [exporter] in
            do {
                let writtenURL = try exporter.export(
                    rawURL: meta.fileURL,
                    metadata: meta,
                    params: currentParams,
                    lut: currentLUT,
                    spec: spec,
                    renderEngine: engine,
                    destinationURL: destinationURL,
                    blindRecipe: recipe,
                    grainPhysics: currentPhysics
                )
                await MainActor.run {
                    self.markPrinted([meta.fileURL])
                    self.exportProgress = 1.0
                    self.isExporting = false
                    completion(.success((writtenURL, recipe)))
                }
            } catch {
                await MainActor.run {
                    self.isExporting = false
                    self.errorMessage = error.localizedDescription
                    completion(.failure(error))
                }
            }
        }
    }

    private func markPrinted(_ urls: [URL]) {
        for url in urls {
            catalogStore.update(url: url, isPrinted: true)
            if let idx = libraryItems.firstIndex(where: { $0.url == url }) {
                libraryItems[idx].isPrinted = true
            }
        }
        catalogStore.save()
    }
}
