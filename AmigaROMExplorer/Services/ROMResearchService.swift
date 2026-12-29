import Foundation

private actor ResearchAgentPool {
    private struct Waiter {
        let id: UUID
        let continuation: CheckedContinuation<Bool, Never>
    }

    private let maxConcurrent: Int
    private var running = 0
    private var waiters: [Waiter] = []

    init(maxConcurrent: Int) {
        self.maxConcurrent = maxConcurrent
    }

    func acquire() async -> Bool {
        if Task.isCancelled { return false }

        if running < maxConcurrent {
            running += 1
            return true
        }

        let waiterID = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(returning: false)
                    return
                }
                waiters.append(Waiter(id: waiterID, continuation: continuation))
            }
        } onCancel: {
            Task { await self.cancelWaiter(id: waiterID) }
        }
    }

    private func cancelWaiter(id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        let waiter = waiters.remove(at: index)
        waiter.continuation.resume(returning: false)
    }

    func release() {
        while !waiters.isEmpty {
            let next = waiters.removeFirst()
            next.continuation.resume(returning: true)
            return
        }
        running = max(0, running - 1)
    }

    var activeCount: Int { running }
}

@MainActor
@Observable
final class ROMResearchService {
    private(set) var states: [String: ResearchState] = [:]
    private(set) var activeAgentCount = 0
    private(set) var completedCount = 0
    private(set) var isCacheReady = false
    private(set) var bulkResearchMessage: String?
    private(set) var queuedResearchCount = 0

    private let cache: ResearchCache
    private let agentPool = ResearchAgentPool(maxConcurrent: 4)
    private var ollamaClient: OllamaClient
    private var useSubAgents: Bool
    private let runsAgents: Bool
    private var hydrationTask: Task<Void, Never>?
    private var activeTasks: [String: Task<Void, Never>] = [:]
    private var previousCompleted: [String: ROMResearch] = [:]

    init(
        autoHydrate: Bool = true,
        runsAgents: Bool = true,
        cache: ResearchCache = .shared,
        useSubAgents: Bool? = nil
    ) {
        self.cache = cache
        self.runsAgents = runsAgents
        ollamaClient = OllamaClient(
            baseURL: UserDefaults.standard.string(forKey: AppSettings.ollamaBaseURLKey) ?? AppSettings.defaultOllamaBaseURL,
            model: UserDefaults.standard.string(forKey: AppSettings.ollamaModelKey) ?? AppSettings.defaultOllamaModel
        )
        self.useSubAgents = useSubAgents
            ?? UserDefaults.standard.object(forKey: AppSettings.enableSubAgentsKey) as? Bool
            ?? true

        guard autoHydrate else { return }

        hydrationTask = Task {
            await cache.loadAll()
            await hydrateFromCache()
        }
    }

    func configure(ollamaBaseURL: String, model: String, enableSubAgents: Bool) {
        ollamaClient = OllamaClient(baseURL: ollamaBaseURL, model: model)
        useSubAgents = enableSubAgents
    }

    func waitForHydration() async {
        await hydrationTask?.value
    }

    func hydrateFromCache() async {
        await hydrateFromCache(merging: await cache.allResearch())
    }

    func hydrateFromCache(merging cached: [ROMResearch]) async {
        for research in cached {
            switch states[research.romID] ?? .idle {
            case .queued, .researching:
                previousCompleted[research.romID] = research
                continue
            case .idle, .failed, .completed:
                states[research.romID] = .completed(research)
            }
        }
        recountCompleted()
        isCacheReady = true
    }

    func setState(_ state: ResearchState, for item: ROMCatalogItem) {
        states[item.id] = state
        recountCompleted()
    }

    func state(for item: ROMCatalogItem) -> ResearchState {
        states[item.id] ?? .idle
    }

    func research(for item: ROMCatalogItem) -> ROMResearch? {
        if case .completed(let research) = states[item.id] {
            return research
        }
        return nil
    }

    func requestResearch(for item: ROMCatalogItem, forceRefresh: Bool = false) {
        if !forceRefresh, case .completed = states[item.id] ?? .idle {
            return
        }

        switch states[item.id] ?? .idle {
        case .idle, .failed:
            states[item.id] = .queued
            spawnAgent(for: item, forceRefresh: forceRefresh)
        case .completed(let existing) where forceRefresh:
            previousCompleted[item.id] = existing
            states[item.id] = .queued
            spawnAgent(for: item, forceRefresh: true)
        case .queued, .researching, .completed:
            break
        }
        queuedResearchCount = ResearchBulkPlanner.queuedCount(in: states)
    }

    func prefetch(items: [ROMCatalogItem]) {
        for item in items.prefix(12) where states[item.id] == nil {
            requestResearch(for: item)
        }
    }

    func researchAll(items: [ROMCatalogItem], forceRefresh: Bool = false) {
        var queued = 0

        for item in items where ResearchBulkPlanner.shouldQueue(state: states[item.id], forceRefresh: forceRefresh) {
            requestResearch(for: item, forceRefresh: forceRefresh)
            queued += 1
        }

        queuedResearchCount = ResearchBulkPlanner.queuedCount(in: states)
        bulkResearchMessage = ResearchBulkPlanner.bulkMessage(
            queued: queued,
            total: items.count,
            forceRefresh: forceRefresh,
            useSubAgents: useSubAgents,
            activeAgentCount: activeAgentCount,
            queuedResearchCount: queuedResearchCount
        )
    }

    func resetResearch(for item: ROMCatalogItem) {
        activeTasks.removeValue(forKey: item.id)?.cancel()
        previousCompleted.removeValue(forKey: item.id)
        let baseline = ROMKnowledgeBase.baselineResearch(for: item)
        states[item.id] = .completed(baseline)
        recountCompleted()
        Task {
            await cache.store(baseline)
        }
    }

    func cancelAllResearch() {
        let tasks = Array(activeTasks.values)
        activeTasks.removeAll()
        for task in tasks {
            task.cancel()
        }

        for (id, state) in states {
            switch state {
            case .queued, .researching:
                if let cached = previousCompleted.removeValue(forKey: id) {
                    states[id] = .completed(cached)
                } else {
                    states[id] = .idle
                }
            default:
                break
            }
        }

        recountCompleted()
        queuedResearchCount = ResearchBulkPlanner.queuedCount(in: states)
        bulkResearchMessage = "Research cancelled."
    }

    func applyProgress(_ progress: String, for itemID: String) {
        switch states[itemID] {
        case .queued, .researching:
            states[itemID] = .researching(progress: progress)
            bulkResearchMessage = progress
        case .completed, .failed, .idle, .none:
            break
        }
    }

    private func recountCompleted() {
        completedCount = states.values.reduce(0) { count, state in
            if case .completed = state { return count + 1 }
            return count
        }
    }

    private func refreshBulkResearchCompletionState() {
        queuedResearchCount = ResearchBulkPlanner.queuedCount(in: states)

        guard activeAgentCount == 0, queuedResearchCount == 0 else { return }

        let researching = states.values.contains { if case .researching = $0 { true } else { false } }
        guard !researching else { return }

        bulkResearchMessage = "Research complete — \(completedCount) profiles ready."
    }

    private func spawnAgent(for item: ROMCatalogItem, forceRefresh: Bool = false) {
        guard runsAgents else { return }

        let itemID = item.id
        let cache = self.cache
        let ollamaClient = self.ollamaClient
        let useSubAgents = self.useSubAgents

        let task = Task { [weak self] in
            guard let self else { return }
            await self.waitForHydration()

            if Task.isCancelled {
                self.finishCancelled(itemID: itemID)
                return
            }

            if !forceRefresh, case .completed = self.states[itemID] {
                self.previousCompleted.removeValue(forKey: itemID)
                self.activeTasks[itemID] = nil
                self.queuedResearchCount = ResearchBulkPlanner.queuedCount(in: self.states)
                return
            }

            let acquired = await self.agentPool.acquire()
            guard acquired else {
                self.finishCancelled(itemID: itemID)
                return
            }

            defer {
                Task { [weak self] in
                    guard let self else { return }
                    await self.agentPool.release()
                    self.activeAgentCount = await self.agentPool.activeCount
                    self.activeTasks[itemID] = nil
                    self.refreshBulkResearchCompletionState()
                }
            }

            if Task.isCancelled {
                self.finishCancelled(itemID: itemID)
                return
            }

            self.activeAgentCount = await self.agentPool.activeCount
            self.queuedResearchCount = ResearchBulkPlanner.queuedCount(in: self.states)
            self.bulkResearchMessage = "Researching \(item.displayTitle)…"

            let agent = ResearchSubAgent(cache: cache, ollama: ollamaClient, useLLM: useSubAgents)
            self.applyProgress("\(agent.name) starting…", for: itemID)

            let result = await agent.research(item: item, forceRefresh: forceRefresh) { @MainActor [weak self] progress in
                self?.applyProgress(progress, for: itemID)
            }

            guard !Task.isCancelled else {
                self.finishCancelled(itemID: itemID)
                return
            }

            self.previousCompleted.removeValue(forKey: itemID)
            self.states[itemID] = .completed(result)
            self.recountCompleted()
        }

        activeTasks[itemID] = task
    }

    private func finishCancelled(itemID: String) {
        if let cached = previousCompleted.removeValue(forKey: itemID) {
            states[itemID] = .completed(cached)
        } else if case .queued = states[itemID] {
            states[itemID] = .idle
        } else if case .researching = states[itemID] {
            states[itemID] = .idle
        }
        activeTasks[itemID] = nil
        recountCompleted()
        queuedResearchCount = ResearchBulkPlanner.queuedCount(in: states)
    }
}