import Foundation
import Observation

enum OllamaConnectionStatus: Equatable, Sendable {
    case notTested
    case testing
    case reachable
    case unreachable(String)

    var message: String {
        switch self {
        case .notTested: "Not tested"
        case .testing: "Testing…"
        case .reachable: "Ollama is reachable."
        case .unreachable(let reason): reason
        }
    }
}

enum AvailabilityFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case onDisk = "On Disk"
    case missing = "Missing"

    var id: String { rawValue }
}

enum QualityFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case verifiedGood = "Verified Good"
    case recommended = "Recommended"

    var id: String { rawValue }
}

enum ChipsetFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case ocs = "OCS"
    case ecs = "ECS"
    case aga = "AGA"

    var id: String { rawValue }
}

enum ROMSortOrder: String, CaseIterable, Identifiable, Sendable {
    case title = "Title"
    case version = "Version"
    case year = "Year"
    case category = "Category"

    var id: String { rawValue }
}

@MainActor
@Observable
final class ExplorerViewModel {
    var selectedCategory: ROMCategory?
    var selectedHardwareModel: HardwareModel?
    var selectedItemID: ROMCatalogItem.ID?
    var showHardwareReadiness = false
    var showROMWorkshop = false
    var workshopInitialURL: URL?
    var workshopInitialData: Data?
    var workshopInitialName: String?
    var workshopInitialTab: WorkshopTab?
    var searchText = ""

    // Filters & sorting
    var availabilityFilter: AvailabilityFilter = .all
    var qualityFilter: QualityFilter = .all
    var chipsetFilter: ChipsetFilter = .all
    var sortOrder: ROMSortOrder = .title

    // Multi-folder library settings
    var firmwareDirectoryPaths: [String]
    var firmwareDirectoryPath: String {
        get { firmwareDirectoryPaths.first ?? "" }
        set {
            if newValue.isEmpty {
                firmwareDirectoryPaths = []
            } else {
                firmwareDirectoryPaths = [newValue]
            }
        }
    }

    var catalogMode: CatalogMode
    var ollamaBaseURL: String
    var ollamaModel: String
    var enableSubAgents: Bool
    var prefetchResearch: Bool
    var showOnboarding: Bool
    var ollamaStatus: OllamaConnectionStatus = .notTested
    var availableOllamaModels: [String] = []
    var isLoadingOllamaModels = false

    // Workbench sheets
    var identifiedDropURLs: [URL] = []
    var showIdentifierSheet = false
    var compareBaseItem: ROMCatalogItem?
    var showCompareSheet = false
    var showEmulatorExporter = false
    var showSettingsSheet = false

    var isTestingOllama: Bool { ollamaStatus == .testing }
    var ollamaStatusMessage: String { ollamaStatus.message }

    let catalog: ROMCatalogStore
    let research: ROMResearchService

    init() {
        let uiTesting = UITestingSupport.isActive
        let initialURLs = AppSettings.firmwareDirectoryURLs()

        firmwareDirectoryPaths = initialURLs.map(\.path)
        catalogMode = AppSettings.catalogMode
        ollamaBaseURL = UserDefaults.standard.string(forKey: AppSettings.ollamaBaseURLKey) ?? AppSettings.defaultOllamaBaseURL
        ollamaModel = UserDefaults.standard.string(forKey: AppSettings.ollamaModelKey) ?? AppSettings.defaultOllamaModel
        var resolvedEnableSubAgents = UserDefaults.standard.object(forKey: AppSettings.enableSubAgentsKey) as? Bool ?? true
        prefetchResearch = UserDefaults.standard.object(forKey: AppSettings.prefetchResearchKey) as? Bool ?? false

        if uiTesting {
            if ProcessInfo.processInfo.arguments.contains(UITestingSupport.disableSubAgentsArgument) {
                resolvedEnableSubAgents = false
            }
            showOnboarding = false
            AppSettings.hasCompletedOnboarding = true
        } else {
            showOnboarding = !AppSettings.hasCompletedOnboarding
        }

        enableSubAgents = resolvedEnableSubAgents
        catalog = ROMCatalogStore(localFirmwareDirectories: initialURLs)
        research = ROMResearchService(
            autoHydrate: true,
            runsAgents: !uiTesting,
            useSubAgents: resolvedEnableSubAgents
        )

        catalog.reload()
    }

    var hasActiveFilters: Bool {
        availabilityFilter != .all || qualityFilter != .all || chipsetFilter != .all
    }

    func resetFilters() {
        availabilityFilter = .all
        qualityFilter = .all
        chipsetFilter = .all
    }

    var filteredItems: [ROMCatalogItem] {
        var base = catalog.items(for: selectedCategory, hardwareModel: selectedHardwareModel)

        switch availabilityFilter {
        case .all: break
        case .onDisk: base = base.filter(\.isOnDisk)
        case .missing: base = base.filter { !$0.isOnDisk }
        }

        switch qualityFilter {
        case .all: break
        case .verifiedGood: base = base.filter { $0.parsed.dumpQuality == .good }
        case .recommended: base = base.filter { MachineReadinessEvaluator.isCanonicalRecommended($0) }
        }

        if chipsetFilter != .all {
            let needle = chipsetFilter.rawValue
            base = base.filter { item in
                item.machines.contains { $0.chipset.localizedCaseInsensitiveContains(needle) }
            }
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            let loweredQuery = query.lowercased()
            base = base.filter { item in
                let haystack = [
                    item.displayTitle,
                    item.manifest.source,
                    item.manifest.destination,
                    item.machines.map(\.name).joined(separator: " "),
                    item.parsed.variantLabel,
                    item.versionLabel
                ].joined(separator: " ").lowercased()

                return haystack.contains(loweredQuery)
            }
        }

        switch sortOrder {
        case .title:
            return base.sorted { $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending }
        case .version:
            return base.sorted { $0.versionLabel.localizedStandardCompare($1.versionLabel) == .orderedAscending }
        case .year:
            return base.sorted {
                let ly = $0.parsed.year ?? Int.max
                let ry = $1.parsed.year ?? Int.max
                if ly != ry { return ly < ry }
                return $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending
            }
        case .category:
            return base.sorted {
                if $0.category.title != $1.category.title {
                    return $0.category.title < $1.category.title
                }
                return $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending
            }
        }
    }

    var selectedItem: ROMCatalogItem? {
        guard let selectedItemID else { return nil }
        return catalog.item(withID: selectedItemID)
    }

    var categoryCounts: [ROMCategory: Int] {
        catalog.categoryCounts
    }

    var hardwareModelCounts: [(model: HardwareModel, count: Int)] {
        catalog.hardwareModelCounts
    }

    var machineReadiness: [MachineReadinessSummary] {
        MachineReadinessEvaluator.evaluate(items: catalog.items, isReferenceOnlyMode: isReferenceOnlyMode)
    }

    var listTitle: String {
        if showHardwareReadiness { return "Hardware Readiness" }
        if let selectedHardwareModel { return selectedHardwareModel.name }
        if let selectedCategory { return selectedCategory.title }
        return "All ROMs"
    }

    var listSubtitle: String {
        if showHardwareReadiness {
            return isReferenceOnlyMode ? "Canonical ROM guide" : "Readiness across \(HardwareModel.catalog.count) systems"
        }
        if let selectedHardwareModel { return selectedHardwareModel.chipset }
        if let selectedCategory { return selectedCategory.subtitle }
        return isReferenceOnlyMode ? "Reference catalog" : "\(catalog.installedCount) installed"
    }

    func selectAllROMs() {
        showHardwareReadiness = false
        showROMWorkshop = false
        selectedCategory = nil
        selectedHardwareModel = nil
        selectedItemID = nil
    }

    func selectHardwareReadiness() {
        showHardwareReadiness = true
        showROMWorkshop = false
        selectedCategory = nil
        selectedHardwareModel = nil
        selectedItemID = nil
    }

    func openWorkshop(for item: ROMCatalogItem? = nil, tab: WorkshopTab? = nil) {
        showHardwareReadiness = false
        showROMWorkshop = true
        workshopInitialTab = tab
        if let item, let info = item.fileInfo {
            workshopInitialData = info.loadData()
            workshopInitialName = info.archiveEntryName.map { ($0 as NSString).lastPathComponent } ?? URL(fileURLWithPath: info.absolutePath).lastPathComponent
            workshopInitialURL = URL(fileURLWithPath: info.absolutePath)
        } else {
            workshopInitialData = nil
            workshopInitialName = nil
            workshopInitialURL = nil
        }
    }

    func selectCategory(_ category: ROMCategory?) {
        showHardwareReadiness = false
        showROMWorkshop = false
        selectedCategory = category
        selectedHardwareModel = nil
        selectedItemID = nil
    }

    func selectHardwareModel(_ model: HardwareModel) {
        showHardwareReadiness = false
        showROMWorkshop = false
        selectedHardwareModel = model
        selectedCategory = nil
        selectedItemID = nil
    }

    func revealItemInCatalog(_ item: ROMCatalogItem) {
        showHardwareReadiness = false
        showROMWorkshop = false
        selectedCategory = nil
        selectedHardwareModel = nil
        selectedItemID = item.id
    }

    var isReferenceOnlyMode: Bool {
        catalogMode == .referenceOnly || catalog.localFirmwareDirectories.isEmpty
    }

    func reloadCatalog() {
        persistSettings()
        let urls = firmwareDirectoryPaths.map { URL(fileURLWithPath: $0, isDirectory: true) }
        catalog.updateLocalDirectories(urls)
    }

    func prefetchIfEnabled() {
        guard prefetchResearch, !UITestingSupport.isActive, !catalog.items.isEmpty else { return }
        research.prefetch(items: catalog.items)
    }

    func select(_ item: ROMCatalogItem?) {
        selectedItemID = item?.id
    }

    func researchAll(forceRefresh: Bool = false) {
        persistSettings()
        research.researchAll(items: catalog.items, forceRefresh: forceRefresh)
    }

    func openIdentifier(with urls: [URL]) {
        guard !urls.isEmpty else { return }
        identifiedDropURLs = urls
        showIdentifierSheet = true
    }

    func openCompare(with item: ROMCatalogItem?) {
        compareBaseItem = item ?? selectedItem ?? catalog.items.first
        showCompareSheet = true
    }

    func setLocalFirmwareDirectory(_ path: String?) {
        if let path, !path.isEmpty {
            let standardized = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.path
            firmwareDirectoryPaths = [standardized]
            catalogMode = .localLibrary
            AppSettings.catalogMode = .localLibrary
            AppSettings.setFirmwareDirectories(firmwareDirectoryPaths)
            catalog.updateLocalDirectories([URL(fileURLWithPath: standardized, isDirectory: true)])
        } else {
            firmwareDirectoryPaths = []
            catalogMode = .referenceOnly
            AppSettings.catalogMode = .referenceOnly
            AppSettings.clearFirmwareDirectory()
            catalog.clearLocalDirectory()
        }
    }

    func addLocalFirmwareDirectory(_ path: String) {
        let standardized = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.path
        guard !firmwareDirectoryPaths.contains(standardized) else { return }
        firmwareDirectoryPaths.append(standardized)
        catalogMode = .localLibrary
        AppSettings.catalogMode = .localLibrary
        AppSettings.setFirmwareDirectories(firmwareDirectoryPaths)
        catalog.updateLocalDirectories(firmwareDirectoryPaths.map { URL(fileURLWithPath: $0, isDirectory: true) })
    }

    func removeLocalFirmwareDirectory(_ path: String) {
        firmwareDirectoryPaths.removeAll { $0 == path }
        AppSettings.setFirmwareDirectories(firmwareDirectoryPaths)
        if firmwareDirectoryPaths.isEmpty {
            catalogMode = .referenceOnly
            AppSettings.catalogMode = .referenceOnly
            catalog.clearLocalDirectory()
        } else {
            catalog.updateLocalDirectories(firmwareDirectoryPaths.map { URL(fileURLWithPath: $0, isDirectory: true) })
        }
    }

    func completeOnboarding(referenceOnly: Bool) {
        if referenceOnly {
            setLocalFirmwareDirectory(nil)
        }
        persistSettings()
        AppSettings.hasCompletedOnboarding = true
        showOnboarding = false
    }

    func testOllamaConnection() {
        ollamaStatus = .testing
        let client = OllamaClient(baseURL: ollamaBaseURL, model: ollamaModel)
        let configuredURL = ollamaBaseURL

        Task {
            if client.baseURL == nil {
                ollamaStatus = .unreachable("Invalid Ollama URL: \(configuredURL)")
                availableOllamaModels = []
                return
            }
            do {
                let models = try await client.listModels()
                availableOllamaModels = models
                ollamaStatus = .reachable
            } catch {
                let available = await client.isAvailable()
                if available {
                    ollamaStatus = .reachable
                } else {
                    availableOllamaModels = []
                    ollamaStatus = .unreachable("Could not reach Ollama at \(configuredURL).")
                }
            }
        }
    }

    func fetchOllamaModels() {
        let client = OllamaClient(baseURL: ollamaBaseURL, model: ollamaModel)
        guard client.baseURL != nil else { return }
        isLoadingOllamaModels = true
        Task {
            if let models = try? await client.listModels() {
                availableOllamaModels = models
            }
            isLoadingOllamaModels = false
        }
    }

    func persistSettings() {
        if firmwareDirectoryPaths.isEmpty {
            AppSettings.clearFirmwareDirectory()
        } else {
            AppSettings.setFirmwareDirectories(firmwareDirectoryPaths)
            AppSettings.catalogMode = catalogMode
        }
        UserDefaults.standard.set(ollamaBaseURL, forKey: AppSettings.ollamaBaseURLKey)
        UserDefaults.standard.set(ollamaModel, forKey: AppSettings.ollamaModelKey)
        UserDefaults.standard.set(enableSubAgents, forKey: AppSettings.enableSubAgentsKey)
        UserDefaults.standard.set(prefetchResearch, forKey: AppSettings.prefetchResearchKey)
        research.configure(ollamaBaseURL: ollamaBaseURL, model: ollamaModel, enableSubAgents: enableSubAgents)
    }
}
