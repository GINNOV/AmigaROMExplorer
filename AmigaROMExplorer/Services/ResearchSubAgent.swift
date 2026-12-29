import Foundation

actor ResearchSubAgent {
    private let agentID: String
    private let cache: ResearchCache
    private let ollama: OllamaClient
    private let useLLM: Bool

    init(
        agentID: String = UUID().uuidString,
        cache: ResearchCache = .shared,
        ollama: OllamaClient = OllamaClient(),
        useLLM: Bool = true
    ) {
        self.agentID = agentID
        self.cache = cache
        self.ollama = ollama
        self.useLLM = useLLM
    }

    nonisolated var name: String { "Agent-\(agentID.prefix(6))" }

    func research(
        item: ROMCatalogItem,
        forceRefresh: Bool = false,
        onProgress: (@MainActor @Sendable (String) -> Void)? = nil
    ) async -> ROMResearch {
        let existingCached = await cache.research(for: item.id)

        if !forceRefresh, let cached = existingCached {
            return cached
        }

        await onProgress?("\(name): analyzing manifest metadata…")
        let baseline = ROMKnowledgeBase.baselineResearch(for: item)

        guard useLLM, await ollama.isAvailable() else {
            if let existing = existingCached, existing.researchSource != .knowledgeBase {
                await onProgress?("\(name): LLM unavailable, keeping existing research")
                return existing
            }
            await onProgress?("\(name): knowledge base synthesis complete")
            await cache.store(baseline)
            return baseline
        }

        await onProgress?("\(name): deep research via LLM sub-agent…")
        let binaryInspection: ROMBinaryInspection? = item.fileInfo.flatMap { info in
            guard let data = info.loadData() else { return nil }
            let url = URL(fileURLWithPath: info.absolutePath)
            let keyURL = url.deletingLastPathComponent().appendingPathComponent("rom.key")
            let keyData = try? Data(contentsOf: keyURL)
            return ROMBinaryInspector.inspect(data: data, fileName: info.archiveEntryName ?? url.lastPathComponent, romKeyData: keyData)
        }

        do {
            let enriched = try await ollama.researchROM(item: item, baseline: baseline, binaryInspection: binaryInspection)
            let merged = merge(baseline: baseline, enriched: enriched)
            await cache.store(merged)
            await onProgress?("\(name): research complete")
            return merged
        } catch {
            if let existing = existingCached, existing.researchSource != .knowledgeBase {
                await onProgress?("\(name): LLM failed, keeping existing research")
                return existing
            }
            await onProgress?("\(name): LLM unavailable, using knowledge base")
            await cache.store(baseline)
            return baseline
        }
    }

    private func merge(baseline: ROMResearch, enriched: ROMResearch) -> ROMResearch {
        ROMResearch(
            romID: baseline.romID,
            title: nonEmpty(enriched.title, fallback: baseline.title),
            summary: nonEmpty(enriched.summary, fallback: baseline.summary),
            contentsDescription: nonEmpty(enriched.contentsDescription, fallback: baseline.contentsDescription),
            purpose: nonEmpty(enriched.purpose, fallback: baseline.purpose),
            hardwareIDs: enriched.hardwareIDs.isEmpty ? baseline.hardwareIDs : enriched.hardwareIDs,
            history: nonEmpty(enriched.history, fallback: baseline.history),
            technicalInsights: unique(baseline.technicalInsights + enriched.technicalInsights),
            notableLibraries: unique(baseline.notableLibraries + enriched.notableLibraries),
            compatibilityNotes: nonEmpty(enriched.compatibilityNotes, fallback: baseline.compatibilityNotes),
            researchSource: .hybrid,
            researchedAt: Date()
        )
    }

    private func nonEmpty(_ value: String, fallback: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : value
    }

    private func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }
}