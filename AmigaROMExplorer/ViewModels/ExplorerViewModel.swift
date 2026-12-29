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

@MainActor
@Observable
final class ExplorerViewModel {
    var selectedCategory: ROMCategory?
    var selectedHardwareModel: HardwareModel?
    var selectedItemID: ROMCatalogItem.ID?
    var searchText = ""
    var firmwareDirectoryPath: String
    var catalogMode: CatalogMode
    var ollamaBaseURL: String
    var ollamaModel: String
    var enableSubAgents: Bool
    var prefetchResearch: Bool
    var showOnboarding: Bool
    var ollamaStatus: OllamaConnectionStatus = .notTested

    var isTestingOllama: Bool { ollamaStatus == .testing }
    var ollamaStatusMessage: String { ollamaStatus.message }

    let catalog: ROMCatalogStore
    let research: ROMResearchService

    init() {
        let uiTesting = UITestingSupport.isActive
        let initialFirmwareURL = AppSettings.firmwareDirectoryURL()

        firmwareDirectoryPath = initialFirmwareURL?.path ?? ""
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
        catalog = ROMCatalogStore(localFirmwareDirectory: initialFirmwareURL)
        research = ROMResearchService(
            autoHydrate: true,
            runsAgents: !uiTesting,
            useSubAgents: resolvedEnableSubAgents
        )

        catalog.reload()
    }

    var filteredItems: [ROMCatalogItem] {
        let base = catalog.items(for: selectedCategory, hardwareModel: selectedHardwareModel)
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return base }

        let loweredQuery = query.lowercased()
        return base.filter { item in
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

    var listTitle: String {
        if let selectedHardwareModel {
            return selectedHardwareModel.name
        }
        if let selectedCategory {
            return selectedCategory.title
        }
        return "All ROMs"
    }

    var listSubtitle: String {
        if let selectedHardwareModel {
            return selectedHardwareModel.chipset
        }
        if let selectedCategory {
            return selectedCategory.subtitle
        }
        return isReferenceOnlyMode ? "Reference catalog" : "\(catalog.installedCount) installed"
    }

    func selectAllROMs() {
        selectedCategory = nil
        selectedHardwareModel = nil
        selectedItemID = nil
    }

    func selectCategory(_ category: ROMCategory?) {
        selectedCategory = category
        selectedHardwareModel = nil
        selectedItemID = nil
    }

    func selectHardwareModel(_ model: HardwareModel) {
        selectedHardwareModel = model
        selectedCategory = nil
        selectedItemID = nil
    }

    var isReferenceOnlyMode: Bool {
        catalogMode == .referenceOnly || catalog.localFirmwareDirectory == nil
    }

    func reloadCatalog() {
        persistSettings()
        catalog.updateLocalDirectory(firmwareDirectoryPath.isEmpty ? nil : URL(fileURLWithPath: firmwareDirectoryPath, isDirectory: true))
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

    func setLocalFirmwareDirectory(_ path: String?) {
        if let path, !path.isEmpty {
            firmwareDirectoryPath = path
            catalogMode = .localLibrary
            AppSettings.catalogMode = .localLibrary
            UserDefaults.standard.set(path, forKey: AppSettings.firmwareDirectoryKey)
            catalog.updateLocalDirectory(URL(fileURLWithPath: path, isDirectory: true))
        } else {
            firmwareDirectoryPath = ""
            catalogMode = .referenceOnly
            AppSettings.catalogMode = .referenceOnly
            AppSettings.clearFirmwareDirectory()
            catalog.clearLocalDirectory()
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
                return
            }
            let available = await client.isAvailable()
            ollamaStatus = available
                ? .reachable
                : .unreachable("Could not reach Ollama at \(configuredURL).")
        }
    }

    func persistSettings() {
        if firmwareDirectoryPath.isEmpty {
            AppSettings.clearFirmwareDirectory()
        } else {
            UserDefaults.standard.set(firmwareDirectoryPath, forKey: AppSettings.firmwareDirectoryKey)
            AppSettings.catalogMode = catalogMode
        }
        UserDefaults.standard.set(ollamaBaseURL, forKey: AppSettings.ollamaBaseURLKey)
        UserDefaults.standard.set(ollamaModel, forKey: AppSettings.ollamaModelKey)
        UserDefaults.standard.set(enableSubAgents, forKey: AppSettings.enableSubAgentsKey)
        UserDefaults.standard.set(prefetchResearch, forKey: AppSettings.prefetchResearchKey)
        research.configure(ollamaBaseURL: ollamaBaseURL, model: ollamaModel, enableSubAgents: enableSubAgents)
    }
}