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
    private(set) var localFirmwareDirectories: [URL] = []
    var localFirmwareDirectory: URL? { localFirmwareDirectories.first }
    private(set) var localScanReport: LocalROMScanReport?
    private(set) var catalogSource: CatalogSource = .bundled

    private let manifestLoader: @Sendable () throws -> [ManifestEntry]
    private let checksumLoader: @Sendable () -> ROMChecksumIndex
    private var reloadTask: Task<Void, Never>?
    private var reloadGeneration = UUID()

    enum CatalogSource: String {
        case bundled
        case bundledWithLocalFiles
    }

    init(
        localFirmwareDirectory: URL? = AppSettings.firmwareDirectoryURL(),
        manifestLoader: (@Sendable () throws -> [ManifestEntry])? = nil,
        checksumLoader: (@Sendable () -> ROMChecksumIndex)? = nil
    ) {
        self.localFirmwareDirectories = localFirmwareDirectory.map { [$0] } ?? []
        self.manifestLoader = manifestLoader ?? { try BundledCatalogLoader.loadManifest() }
        self.checksumLoader = checksumLoader ?? { ROMChecksumIndex.loadBundled() }
    }

    init(
        localFirmwareDirectories: [URL],
        manifestLoader: (@Sendable () throws -> [ManifestEntry])? = nil,
        checksumLoader: (@Sendable () -> ROMChecksumIndex)? = nil
    ) {
        self.localFirmwareDirectories = localFirmwareDirectories
        self.manifestLoader = manifestLoader ?? { try BundledCatalogLoader.loadManifest() }
        self.checksumLoader = checksumLoader ?? { ROMChecksumIndex.loadBundled() }
    }

    func reload() {
        reloadTask?.cancel()
        isLoading = true
        lastError = nil
        let generation = UUID()
        reloadGeneration = generation
        reloadTask = Task { [weak self] in
            guard let self else { return }
            await self.performReload(generation: generation)
        }
    }

    func reloadAsync() async {
        reloadTask?.cancel()
        reloadTask = nil
        let generation = UUID()
        reloadGeneration = generation
        await performReload(generation: generation)
    }

    private func performReload(generation: UUID) async {
        isLoading = true
        lastError = nil

        let localRoots = localFirmwareDirectories
        let manifestLoader = self.manifestLoader
        let checksumLoader = self.checksumLoader

        let resultTask = Task.detached(priority: .userInitiated) { () -> Result<CatalogBuildResult, Error> in
            do {
                let entries = try manifestLoader()
                if Task.isCancelled { return .failure(CancellationError()) }
                let buildResult = Self.buildCatalogOffMain(
                    entries: entries,
                    localRoots: localRoots,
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

        guard reloadGeneration == generation else { return }

        switch outcome {
        case .success(let buildResult):
            apply(buildResult: buildResult, localRoots: localRoots)
            isLoading = false
        case .failure(is CancellationError):
            isLoading = false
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
        localFirmwareDirectories = url.map { [$0] } ?? []
        reload()
    }

    func updateLocalDirectories(_ urls: [URL]) {
        localFirmwareDirectories = urls
        reload()
    }

    func clearLocalDirectory() {
        localFirmwareDirectories = []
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

    private func apply(buildResult: CatalogBuildResult, localRoots: [URL]) {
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
        catalogSource = localRoots.isEmpty ? .bundled : .bundledWithLocalFiles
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
        localRoots: [URL],
        checksumLoader: @Sendable () -> ROMChecksumIndex
    ) -> CatalogBuildResult {
        let entries = deduplicate(rawEntries)

        guard !localRoots.isEmpty else {
            return CatalogBuildResult(
                items: entries.map { makeCatalogItem($0, fileInfo: nil) },
                scanReport: nil
            )
        }

        let scanBundle = LocalROMScanner.scan(roots: localRoots)
        let checksums = checksumLoader()
        var matchedURLs: Set<URL> = []
        var matchedMD5s: Set<String> = []

        let items = entries.map { entry -> ROMCatalogItem in
            let matchedFile = LocalROMMatcher.matchFile(
                entry: entry,
                localRoots: localRoots,
                index: scanBundle.index,
                checksums: checksums
            )
            if let matchedFile {
                matchedURLs.insert(matchedFile.url.standardizedFileURL)
                if !matchedFile.md5.isEmpty {
                    matchedMD5s.insert(matchedFile.md5)
                }
                for alt in matchedFile.alternateMD5s where !alt.isEmpty {
                    matchedMD5s.insert(alt)
                }
            }
            let fileInfo = matchedFile.map { scanned in
                ROMFileInfo(
                    absolutePath: scanned.url.path,
                    byteCount: scanned.byteCount,
                    md5: scanned.md5,
                    modifiedAt: scanned.modifiedAt,
                    archiveEntryName: scanned.archiveEntryName
                )
            }
            return makeCatalogItem(entry, fileInfo: fileInfo)
        }

        let scanReport = LocalROMScanAnalyzer.makeReport(
            scanBundle: scanBundle,
            matchedURLs: matchedURLs,
            matchedMD5s: matchedMD5s,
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