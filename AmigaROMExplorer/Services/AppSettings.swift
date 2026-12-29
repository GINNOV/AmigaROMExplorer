import Foundation

enum CatalogMode: String, Sendable {
    case referenceOnly
    case localLibrary
}

enum AppSettings {
    static let firmwareDirectoryKey = "firmwareDirectoryPath"
    static let firmwareDirectoriesKey = "firmwareDirectoryPaths"
    static let ollamaBaseURLKey = "ollamaBaseURL"
    static let ollamaModelKey = "ollamaModel"
    static let enableSubAgentsKey = "enableSubAgents"
    static let prefetchResearchKey = "prefetchResearch"
    static let hasCompletedOnboardingKey = "hasCompletedOnboarding"
    static let catalogModeKey = "catalogMode"

    static let defaultOllamaBaseURL = "http://127.0.0.1:11434"
    static let defaultOllamaModel = "qwen2.5:1.5b"

    static let bundledManifestName = "manifest"
    static let bundledModernCatalogName = "modern_catalog"
    static let bundledChecksumsName = "checksums"
    static let bundledResearchFolderName = "research"

    static func firmwareDirectoryURLs() -> [URL] {
        var rawPaths = UserDefaults.standard.stringArray(forKey: firmwareDirectoriesKey) ?? []
        if rawPaths.isEmpty,
           let legacy = UserDefaults.standard.string(forKey: firmwareDirectoryKey),
           !legacy.isEmpty {
            rawPaths = [legacy]
        }

        var seen = Set<String>()
        var urls: [URL] = []
        for path in rawPaths where !path.isEmpty && FileManager.default.fileExists(atPath: path) {
            let url = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
            if seen.insert(url.path).inserted {
                urls.append(url)
            }
        }
        return urls
    }

    static func firmwareDirectoryURL() -> URL? {
        firmwareDirectoryURLs().first
    }

    static func setFirmwareDirectories(_ paths: [String]) {
        var seen = Set<String>()
        let normalized = paths.compactMap { raw -> String? in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let standardized = URL(fileURLWithPath: trimmed, isDirectory: true).standardizedFileURL.path
            return seen.insert(standardized).inserted ? standardized : nil
        }

        if normalized.isEmpty {
            clearFirmwareDirectory()
        } else {
            UserDefaults.standard.set(normalized, forKey: firmwareDirectoriesKey)
            UserDefaults.standard.set(normalized[0], forKey: firmwareDirectoryKey)
        }
    }

    static var catalogMode: CatalogMode {
        get {
            guard let raw = UserDefaults.standard.string(forKey: catalogModeKey),
                  let mode = CatalogMode(rawValue: raw) else {
                return firmwareDirectoryURLs().isEmpty ? .referenceOnly : .localLibrary
            }
            return mode
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: catalogModeKey)
        }
    }

    static var hasCompletedOnboarding: Bool {
        get { UserDefaults.standard.bool(forKey: hasCompletedOnboardingKey) }
        set { UserDefaults.standard.set(newValue, forKey: hasCompletedOnboardingKey) }
    }

    static func clearFirmwareDirectory() {
        UserDefaults.standard.removeObject(forKey: firmwareDirectoryKey)
        UserDefaults.standard.removeObject(forKey: firmwareDirectoriesKey)
        catalogMode = .referenceOnly
    }
}