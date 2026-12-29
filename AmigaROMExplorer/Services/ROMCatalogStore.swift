import Foundation

@MainActor
@Observable
final class ROMCatalogStore {
    private(set) var items: [ROMCatalogItem] = []
    private(set) var categoryCounts: [ROMCategory: Int] = [:]
    private(set) var hardwareModelCounts: [(model: HardwareModel, count: Int)] = []
    private(set) var installedCount = 0
    private(set) var isLoading = false
    private(set) var lastError: String?
    private(set) var localFirmwareDirectory: URL?
    private(set) var localScanReport: LocalROMScanReport?
    private(set) var catalogSource: CatalogSource = .bundled

    private let manifestLoader: @Sendable () throws -> [ManifestEntry]
    private let checksumLoader: @Sendable () -> ROMChecksumIndex
    private var reloadTask: Task<Void, Never>?

    enum CatalogSource: String {
        case bundled
        case bundledWithLocalFiles
    }

    init(
        localFirmwareDirectory: URL? = AppSettings.firmwareDirectoryURL(),
        manifestLoader: (@Sendable () throws -> [ManifestEntry])? = nil,
        checksumLoader: (@Sendable () -> ROMChecksumIndex)? = nil
    ) {
        self.localFirmwareDirectory = localFirmwareDirectory
        self.manifestLoader = manifestLoader ?? { try BundledCatalogLoader.loadManifest() }
        self.checksumLoader = checksumLoader ?? { ROMChecksumIndex.loadBundled() }
    }

    func reload() {
        reloadTask?.cancel()
        reloadTask = Task {
            await reloadAsync()
        }
    }

    func reloadAsync() async {
        reloadTask?.cancel()
        isLoading = true
        lastError = nil

        let localRoot = localFirmwareDirectory
        let manifestLoader = self.manifestLoader
        let checksumLoader = self.checksumLoader

        let resultTask = Task.detached(priority: .userInitiated) { () -> Result<CatalogBuildResult, Error> in
            do {
                let entries = try manifestLoader()
                if Task.isCancelled { return .failure(CancellationError()) }
                let buildResult = Self.buildCatalogOffMain(
                    entries: entries,
                    localRoot: localRoot,
                    checksumLoader: checksumLoader
                )
                return .success(buildResult)
            } catch {
                return .failure(error)
            }
        }

        let outcome = await withTaskCancellationHandler {
            await resultTask.value
        } onCancel: {
            resultTask.cancel()
        }

        guard !Task.isCancelled else { return }

        switch outcome {
        case .success(let buildResult):
            apply(buildResult: buildResult, localRoot: localRoot)
            isLoading = false
        case .failure(is CancellationError):
            break
        case .failure(let error):
            lastError = error.localizedDescription
            items = []
            categoryCounts = [:]
            hardwareModelCounts = []
            installedCount = 0
            localScanReport = nil
            isLoading = false
        }
    }

    func updateLocalDirectory(_ url: URL?) {
        localFirmwareDirectory = url
        reload()
    }

    func clearLocalDirectory() {
        localFirmwareDirectory = nil
        reload()
    }

    func items(for category: ROMCategory?, hardwareModel: HardwareModel? = nil) -> [ROMCatalogItem] {
        items.filter { item in
            let matchesCategory = category.map { item.category == $0 } ?? true
            let matchesHardware = hardwareModel.map { model in
                item.machines.contains(where: { $0.id == model.id })
            } ?? true
            return matchesCategory && matchesHardware
        }
    }

    func item(withID id: String) -> ROMCatalogItem? {
        items.first { $0.id == id }
    }

    private func apply(buildResult: CatalogBuildResult, localRoot: URL?) {
        let sorted = buildResult.items.sorted {
            $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending
        }
        items = sorted
        installedCount = sorted.reduce(0) { $0 + ($1.isOnDisk ? 1 : 0) }
        categoryCounts = Dictionary(grouping: sorted, by: \.category).mapValues(\.count)

        var hwCounts: [String: Int] = [:]
        for item in sorted {
            for model in item.machines {
                hwCounts[model.id, default: 0] += 1
            }
        }
        hardwareModelCounts = HardwareModel.catalog.compactMap { model in
            guard let count = hwCounts[model.id], count > 0 else { return nil }
            return (model, count)
        }

        localScanReport = buildResult.scanReport
        catalogSource = localRoot == nil ? .bundled : .bundledWithLocalFiles
    }

    private struct CatalogBuildResult: Sendable {
        let items: [ROMCatalogItem]
        let scanReport: LocalROMScanReport?
    }

    nonisolated static func deduplicate(_ entries: [ManifestEntry]) -> [ManifestEntry] {
        var indexByDestination: [String: Int] = [:]
        var result: [ManifestEntry] = []
        result.reserveCapacity(entries.count)

        for entry in entries {
            if let existingIndex = indexByDestination[entry.destination] {
                let existing = result[existingIndex]
                if existing.status == .duplicateSameContent && entry.status != .duplicateSameContent {
                    result[existingIndex] = entry
                }
            } else {
                indexByDestination[entry.destination] = result.count
                result.append(entry)
            }
        }

        return result
    }

    nonisolated private static func buildCatalogOffMain(
        entries rawEntries: [ManifestEntry],
        localRoot: URL?,
        checksumLoader: @Sendable () -> ROMChecksumIndex
    ) -> CatalogBuildResult {
        let entries = deduplicate(rawEntries)

        guard let localRoot else {
            return CatalogBuildResult(
                items: entries.map { makeCatalogItem($0, fileInfo: nil) },
                scanReport: nil
            )
        }

        let scanBundle = LocalROMScanner.scan(root: localRoot)
        let checksums = checksumLoader()
        var matchedURLs: Set<URL> = []

        let items = entries.map { entry -> ROMCatalogItem in
            let matchedURL = LocalROMMatcher.match(
                entry: entry,
                localRoot: localRoot,
                index: scanBundle.index,
                checksums: checksums
            )
            if let matchedURL {
                matchedURLs.insert(matchedURL.standardizedFileURL)
            }
            let fileInfo = matchedURL.flatMap { url -> ROMFileInfo? in
                let standardized = url.standardizedFileURL
                let scanned = scanBundle.index.byURL[standardized] ?? LocalROMIndex.inspect(standardized)
                guard let scanned else { return nil }
                return ROMFileInfo(
                    absolutePath: scanned.url.path,
                    byteCount: scanned.byteCount,
                    md5: scanned.md5,
                    modifiedAt: scanned.modifiedAt
                )
            }
            return makeCatalogItem(entry, fileInfo: fileInfo)
        }

        let scanReport = LocalROMScanAnalyzer.makeReport(
            scanBundle: scanBundle,
            matchedURLs: matchedURLs,
            entries: entries,
            checksums: checksums,
            matchedCatalogEntries: items.filter(\.isOnDisk).count
        )

        return CatalogBuildResult(items: items, scanReport: scanReport)
    }

    nonisolated private static func makeCatalogItem(_ entry: ManifestEntry, fileInfo: ROMFileInfo?) -> ROMCatalogItem {
        ROMCatalogItem(manifest: entry, parsed: ROMPathParser.parse(manifest: entry), fileInfo: fileInfo)
    }
}