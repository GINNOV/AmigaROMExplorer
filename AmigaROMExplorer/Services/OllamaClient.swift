import Foundation

struct OllamaClient: Sendable {
    private let rawBaseURL: String
    let baseURL: URL?
    let model: String

    init(baseURL: String = AppSettings.defaultOllamaBaseURL, model: String = AppSettings.defaultOllamaModel) {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        self.rawBaseURL = trimmed
        self.baseURL = Self.validatedURL(from: trimmed)
        self.model = model
    }

    private static func validatedURL(from string: String) -> URL? {
        guard let components = URLComponents(string: string),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty else {
            return nil
        }
        return components.url
    }

    func isAvailable() async -> Bool {
        guard let baseURL else { return false }
        var request = URLRequest(url: baseURL.appendingPathComponent("api/tags"))
        request.timeoutInterval = 2
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    func listModels() async throws -> [String] {
        guard let baseURL else {
            throw OllamaError.invalidBaseURL(rawBaseURL)
        }
        var request = URLRequest(url: baseURL.appendingPathComponent("api/tags"))
        request.timeoutInterval = 4
        let (data, response) = try await URLSession.shared.data(for: request)
        let statusCode = (response as? HTTPURLResponse)?.statusCode
        guard statusCode == 200 else {
            throw OllamaError.badResponse(statusCode: statusCode)
        }
        let decoded = try JSONDecoder().decode(OllamaTagsResponse.self, from: data)
        return decoded.models.map(\.name).sorted()
    }

    func researchROM(
        item: ROMCatalogItem,
        baseline: ROMResearch,
        binaryInspection: ROMBinaryInspection? = nil
    ) async throws -> ROMResearch {
        guard let baseURL else {
            throw OllamaError.invalidBaseURL(rawBaseURL)
        }

        let prompt = researchPrompt(item: item, baseline: baseline, binaryInspection: binaryInspection)
        let body = OllamaChatRequest(
            model: model,
            stream: false,
            format: "json",
            messages: [
                OllamaChatMessage(role: "system", content: systemPrompt),
                OllamaChatMessage(role: "user", content: prompt)
            ]
        )

        var request = URLRequest(url: baseURL.appendingPathComponent("api/chat"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        request.timeoutInterval = 120

        let (data, response) = try await URLSession.shared.data(for: request)
        let statusCode = (response as? HTTPURLResponse)?.statusCode
        guard statusCode == 200 else {
            throw OllamaError.badResponse(statusCode: statusCode)
        }

        let decoded = try JSONDecoder().decode(OllamaChatResponse.self, from: data)
        guard let content = decoded.message.content.data(using: .utf8) else {
            throw OllamaError.invalidPayload
        }

        let payload = try JSONDecoder().decode(ResearchPayload.self, from: content)
        return ROMResearch(
            romID: item.id,
            title: payload.title.isEmpty ? item.displayTitle : payload.title,
            summary: payload.summary,
            contentsDescription: payload.contentsDescription,
            purpose: payload.purpose,
            hardwareIDs: payload.hardwareIDs.isEmpty ? item.parsed.hardwareTokens : payload.hardwareIDs,
            history: payload.history,
            technicalInsights: payload.technicalInsights,
            notableLibraries: payload.notableLibraries,
            compatibilityNotes: payload.compatibilityNotes,
            researchSource: .subAgent,
            researchedAt: Date()
        )
    }

    private var systemPrompt: String {
        """
        You are an Amiga firmware historian and preservation expert. Respond ONLY with valid JSON matching the requested schema. Be precise about hardware models, ROM purposes, and technical details. Never invent file sizes or checksums.
        """
    }

    private func researchPrompt(
        item: ROMCatalogItem,
        baseline: ROMResearch,
        binaryInspection: ROMBinaryInspection?
    ) -> String {
        let telemetryBlock: String
        if let binaryInspection {
            telemetryBlock = """

            Verified binary telemetry from local ROM file:
            \(binaryInspection.promptContextSummary)
            """
        } else {
            telemetryBlock = ""
        }

        return """
        Deep-research this Amiga ROM entry.

        Manifest source archive: \(item.manifest.source)
        Destination path: \(item.manifest.destination)
        Status: \(item.manifest.status.label)
        Parsed title: \(item.displayTitle)
        Category: \(item.category.title)
        Version: \(item.versionLabel)
        Variant: \(item.variantLabel)
        Machines: \(item.machines.map(\.name).joined(separator: ", "))
        File size bytes: \(item.fileInfo?.byteCount ?? 0)
        MD5: \(item.fileInfo?.md5 ?? "unknown")\(telemetryBlock)

        Baseline summary for refinement:
        \(baseline.summary)

        Return JSON with keys:
        title, summary, contentsDescription, purpose, hardwareIDs (array of ids like a500, a1200, cd32), history, technicalInsights (array), notableLibraries (array), compatibilityNotes
        """
    }

    enum OllamaError: LocalizedError {
        case invalidBaseURL(String)
        case badResponse(statusCode: Int?)
        case invalidPayload

        var errorDescription: String? {
            switch self {
            case .invalidBaseURL(let url):
                "Invalid Ollama URL: \(url.isEmpty ? "(empty)" : url)"
            case .badResponse(let statusCode):
                if let statusCode {
                    "Ollama returned HTTP \(statusCode)."
                } else {
                    "Ollama returned an unexpected response."
                }
            case .invalidPayload:
                "Ollama returned a response that could not be decoded as UTF-8 JSON."
            }
        }
    }
}

private struct OllamaChatRequest: Encodable {
    let model: String
    let stream: Bool
    let format: String
    let messages: [OllamaChatMessage]
}

private struct OllamaChatMessage: Encodable {
    let role: String
    let content: String
}

private struct OllamaTagsResponse: Decodable {
    struct Model: Decodable {
        let name: String
    }

    let models: [Model]
}

private struct OllamaChatResponse: Decodable {
    struct Message: Decodable {
        let content: String
    }

    let message: Message
}

private struct ResearchPayload: Decodable {
    let title: String
    let summary: String
    let contentsDescription: String
    let purpose: String
    let hardwareIDs: [String]
    let history: String
    let technicalInsights: [String]
    let notableLibraries: [String]
    let compatibilityNotes: String

    enum CodingKeys: String, CodingKey {
        case title
        case summary
        case contentsDescription
        case purpose
        case hardwareIDs
        case history
        case technicalInsights
        case notableLibraries
        case compatibilityNotes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        summary = try container.decodeIfPresent(String.self, forKey: .summary) ?? ""
        contentsDescription = try container.decodeIfPresent(String.self, forKey: .contentsDescription) ?? ""
        purpose = try container.decodeIfPresent(String.self, forKey: .purpose) ?? ""
        hardwareIDs = try container.decodeIfPresent([String].self, forKey: .hardwareIDs) ?? []
        history = try container.decodeIfPresent(String.self, forKey: .history) ?? ""
        technicalInsights = try container.decodeIfPresent([String].self, forKey: .technicalInsights) ?? []
        notableLibraries = try container.decodeIfPresent([String].self, forKey: .notableLibraries) ?? []
        compatibilityNotes = try container.decodeIfPresent(String.self, forKey: .compatibilityNotes) ?? ""
    }
}