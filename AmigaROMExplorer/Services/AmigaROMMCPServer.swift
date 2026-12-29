import Foundation

final class AmigaROMMCPServer: Sendable {
    private let manifestLoader: @Sendable () throws -> [ManifestEntry]
    private let checksumLoader: @Sendable () -> ROMChecksumIndex
    private let researchCacheDirectory: URL
    private let defaultLibraryPaths: [String]

    init(
        manifestLoader: (@Sendable () throws -> [ManifestEntry])? = nil,
        checksumLoader: (@Sendable () -> ROMChecksumIndex)? = nil,
        researchCacheDirectory: URL? = nil,
        defaultLibraryPaths: [String]? = nil
    ) {
        self.manifestLoader = manifestLoader ?? { try BundledCatalogLoader.loadManifest() }
        self.checksumLoader = checksumLoader ?? { ROMChecksumIndex.loadBundled() }
        if let researchCacheDirectory {
            self.researchCacheDirectory = researchCacheDirectory
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.researchCacheDirectory = base.appendingPathComponent("AmigaROMExplorer/Research", isDirectory: true)
        }
        self.defaultLibraryPaths = defaultLibraryPaths ?? AppSettings.firmwareDirectoryURLs().map(\.path)
    }

    // MARK: - Config & Metadata Helpers for UI

    static let serverName = "amiga-rom-explorer"
    static let protocolVersion = "2024-11-05"

    static var serverExecutablePath: String {
        if let bundlePath = Bundle.main.executablePath,
           bundlePath.contains(".app/Contents/MacOS/") {
            return bundlePath
        }
        return "/Applications/AmigaROMExplorer.app/Contents/MacOS/AmigaROMExplorer"
    }

    static func standardMCPConfigJSON() -> String {
        let escaped = serverExecutablePath
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return """
        {
          "mcpServers": {
            "\(serverName)": {
              "command": "\(escaped)",
              "args": ["--mcp-server"]
            }
          }
        }
        """
    }

    static func codexCLICommand() -> String {
        "codex mcp add \(serverName) -- \"\(serverExecutablePath)\" --mcp-server"
    }

    static let toolSummaries: [(name: String, summary: String)] = [
        ("search_catalog", "Search 150 bundled ROM profiles by keyword, category, or machine"),
        ("inspect_rom", "Inspect a .rom, .bin, .adf, or .zip header, checksum, hashes & residents"),
        ("scan_library", "Scan local ROM folder(s) and report matches, mismatches & gaps"),
        ("hardware_readiness", "Evaluate canonical Kickstart & Extended ROM readiness for 13 models"),
        ("compare_roms", "Diff headers, checksums, Resident modules, and byte ranges"),
        ("save_research_profile", "Save AI-generated research straight into the app's local cache"),
        ("prep_eprom", "Repair checksum, byte-swap, double 256→512 KB, split HI/LO, or decrypt"),
        ("patch_rom", "Apply .ips/.bps patches or create a shareable .ips binary delta"),
        ("kickstart13_boot_screen", "Inspect, recolor, or export SVG for the KS 1.3 hand-and-disk screen")
    ]

    // MARK: - Stdio Transport

    static func runStdio() -> Never {
        let server = AmigaROMMCPServer()
        let stdout = FileHandle.standardOutput

        while let line = readLine(strippingNewline: true) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            if let response = server.handleRequestLine(trimmed),
               let data = (response + "\n").data(using: .utf8) {
                stdout.write(data)
                fflush(Darwin.stdout)
            }
        }
        exit(0)
    }

    // MARK: - JSON-RPC Dispatch

    func handleRequestLine(_ line: String) -> String? {
        guard let data = line.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return makeErrorResponse(id: nil, code: -32700, message: "Parse error")
        }

        let id = json["id"]
        guard let method = json["method"] as? String else {
            return makeErrorResponse(id: id, code: -32600, message: "Invalid Request: missing method")
        }

        let params = json["params"] as? [String: Any] ?? [:]

        // Notifications have no response
        if method.hasPrefix("notifications/") || id == nil {
            return nil
        }

        switch method {
        case "initialize":
            let requestedVersion = params["protocolVersion"] as? String
            let negotiatedVersion = (requestedVersion == "2025-03-26" || requestedVersion == "2024-11-05")
                ? requestedVersion!
                : Self.protocolVersion
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "3.1"
            let result: [String: Any] = [
                "protocolVersion": negotiatedVersion,
                "capabilities": [
                    "tools": [:]
                ],
                "serverInfo": [
                    "name": Self.serverName,
                    "version": version
                ]
            ]
            return makeResultResponse(id: id, result: result)

        case "ping":
            return makeResultResponse(id: id, result: [:])

        case "tools/list":
            return makeResultResponse(id: id, result: ["tools": toolDefinitions()])

        case "tools/call":
            guard let name = params["name"] as? String else {
                return makeErrorResponse(id: id, code: -32602, message: "Invalid params: missing tool name")
            }
            let args = params["arguments"] as? [String: Any] ?? [:]
            return makeResultResponse(id: id, result: executeTool(name: name, arguments: args))

        default:
            return makeErrorResponse(id: id, code: -32601, message: "Method not found: \(method)")
        }
    }

    // MARK: - Tool Execution

    private func executeTool(name: String, arguments: [String: Any]) -> [String: Any] {
        do {
            let payload: Any
            switch name {
            case "search_catalog":
                payload = try handleSearchCatalog(arguments)
            case "inspect_rom":
                payload = try handleInspectROM(arguments)
            case "scan_library":
                payload = try handleScanLibrary(arguments)
            case "hardware_readiness":
                payload = try handleHardwareReadiness(arguments)
            case "compare_roms":
                payload = try handleCompareROMs(arguments)
            case "save_research_profile":
                payload = try handleSaveResearchProfile(arguments)
            case "prep_eprom":
                payload = try handlePrepEPROM(arguments)
            case "patch_rom":
                payload = try handlePatchROM(arguments)
            case "kickstart13_boot_screen":
                payload = try handleKickstart13BootScreen(arguments)
            default:
                return toolError("Unknown tool: \(name)")
            }
            return toolSuccess(payload)
        } catch {
            return toolError(error.localizedDescription)
        }
    }

    private func handleSearchCatalog(_ args: [String: Any]) throws -> [String: Any] {
        let query = (args["query"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let categoryRaw = (args["category"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let machineFilter = (args["machine"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let limit = max(1, min(100, (args["limit"] as? Int) ?? 25))

        let categoryFilter = categoryRaw.flatMap { parseCategory($0) }
        let entries = try deduplicateEntries(manifestLoader())
        let checksums = checksumLoader()

        var matches: [[String: Any]] = []
        for entry in entries {
            let parsed = ROMPathParser.parse(manifest: entry)
            let item = ROMCatalogItem(manifest: entry, parsed: parsed, fileInfo: nil)

            if let categoryFilter, item.category != categoryFilter { continue }
            if let machineFilter, !machineFilter.isEmpty,
               !item.machines.contains(where: { $0.id.lowercased() == machineFilter || $0.name.lowercased().contains(machineFilter) }) {
                continue
            }
            if !query.isEmpty {
                let haystack = [
                    item.id,
                    item.displayTitle,
                    item.versionLabel,
                    item.variantLabel,
                    item.manifest.destination,
                    item.machines.map(\.name).joined(separator: " ")
                ].joined(separator: " ").lowercased()
                if !haystack.contains(query) { continue }
            }

            var record: [String: Any] = [
                "id": item.id,
                "title": item.displayTitle,
                "category": item.category.rawValue,
                "version": item.versionLabel,
                "variant": item.variantLabel,
                "machines": item.machines.map(\.id),
                "destination": item.manifest.destination,
                "expected_md5": checksums.md5(for: item.manifest.destination) as Any
            ]
            if let cached = loadCachedResearch(for: item.id) {
                record["cached_summary"] = cached.summary
                record["research_source"] = cached.researchSource.rawValue
            }
            matches.append(record)
            if matches.count >= limit { break }
        }

        return [
            "total_catalog_entries": entries.count,
            "returned": matches.count,
            "items": matches
        ]
    }

    private func handleInspectROM(_ args: [String: Any]) throws -> [String: Any] {
        let path = try requiredString(args, "path")
        let keyPath = args["rom_key_path"] as? String
        let loaded = try loadROMFile(path: path)
        let keyData = keyPath.flatMap { try? Data(contentsOf: URL(fileURLWithPath: $0)) }
            ?? nearbyROMKey(for: URL(fileURLWithPath: path))
        let info = ROMBinaryInspector.inspect(data: loaded.data, fileName: loaded.name, romKeyData: keyData)

        let checksums = checksumLoader()
        let entries = (try? deduplicateEntries(manifestLoader())) ?? []
        let catalogMatch = entries.first { checksums.md5(for: $0.destination) == info.md5 }.map {
            let parsed = ROMPathParser.parse(manifest: $0)
            return [
                "id": $0.destination,
                "title": parsed.title,
                "destination": $0.destination
            ]
        }

        var result: [String: Any] = [
            "file_name": info.fileName,
            "byte_count": info.byteCount,
            "encoding": info.encoding.label,
            "md5": info.md5,
            "sha1": info.sha1,
            "crc32": info.crc32,
            "catalog_match": catalogMatch as Any,
            "resident_count": info.residents.count,
            "residents": info.residents.prefix(80).map { res in
                [
                    "name": res.name,
                    "version": res.version,
                    "type": res.type.label,
                    "address": res.addressHex,
                    "id_string": res.idString
                ] as [String: Any]
            }
        ]
        if let header = info.header {
            result["header"] = [
                "magic": String(format: "$%04X", header.magic),
                "size_label": header.romSizeLabel,
                "version": header.versionString,
                "exec_version": "v\(header.execVersion).\(header.execRevision)",
                "initial_pc": String(format: "$%08X", header.initialPC)
            ]
        }
        if let checksum = info.checksum {
            result["checksum"] = [
                "stored": checksum.storedHex,
                "computed": checksum.computedHex,
                "is_valid": checksum.isValid
            ]
        }
        return result
    }

    private func handleScanLibrary(_ args: [String: Any]) throws -> [String: Any] {
        let roots = resolveLibraryRoots(explicitPath: args["path"] as? String)
        guard !roots.isEmpty else {
            throw MCPToolError.message("No ROM library folder provided or configured in Settings.")
        }

        let entries = try deduplicateEntries(manifestLoader())
        let checksums = checksumLoader()
        let bundle = LocalROMScanner.scan(roots: roots)

        var matchedURLs = Set<URL>()
        var matchedMD5s = Set<String>()
        var matchedCount = 0

        for entry in entries {
            if let file = LocalROMMatcher.matchFile(entry: entry, localRoots: roots, index: bundle.index, checksums: checksums) {
                matchedURLs.insert(file.url.standardizedFileURL)
                if !file.md5.isEmpty { matchedMD5s.insert(file.md5) }
                for alt in file.alternateMD5s where !alt.isEmpty { matchedMD5s.insert(alt) }
                matchedCount += 1
            }
        }

        let report = LocalROMScanAnalyzer.makeReport(
            scanBundle: bundle,
            matchedURLs: matchedURLs,
            matchedMD5s: matchedMD5s,
            entries: entries,
            checksums: checksums,
            matchedCatalogEntries: matchedCount
        )

        return [
            "roots": roots.map(\.path),
            "summary": report.summaryLine,
            "scanned_files": report.scannedFirmwareFiles,
            "matched_catalog_entries": report.matchedCatalogEntries,
            "total_catalog_entries": entries.count,
            "skipped_archives": report.skippedArchiveFiles.map { ["file": $0.displayName, "bytes": $0.byteCount] },
            "valid_unlisted_files": report.validUnlistedFiles.map {
                ["file": $0.displayName, "bytes": $0.byteCount, "md5": $0.md5, "detail": $0.detail as Any]
            },
            "checksum_mismatches": report.checksumMismatches.map {
                ["file": $0.file.displayName, "hint": $0.hint, "found_md5": $0.file.md5, "expected_md5": $0.expectedMD5 as Any]
            },
            "unrecognized_files": report.unrecognizedFiles.map {
                ["file": $0.displayName, "bytes": $0.byteCount, "md5": $0.md5]
            }
        ]
    }

    private func handleHardwareReadiness(_ args: [String: Any]) throws -> [String: Any] {
        let roots = resolveLibraryRoots(explicitPath: args["path"] as? String)
        let entries = try deduplicateEntries(manifestLoader())
        let checksums = checksumLoader()
        let bundle = roots.isEmpty ? LocalROMScanBundle(index: .empty, skippedArchives: []) : LocalROMScanner.scan(roots: roots)

        let items = entries.map { entry -> ROMCatalogItem in
            let matchedFile = roots.isEmpty ? nil : LocalROMMatcher.matchFile(entry: entry, localRoots: roots, index: bundle.index, checksums: checksums)
            let fileInfo = matchedFile.map {
                ROMFileInfo(
                    absolutePath: $0.url.path,
                    byteCount: $0.byteCount,
                    md5: $0.md5,
                    modifiedAt: $0.modifiedAt,
                    archiveEntryName: $0.archiveEntryName
                )
            }
            return ROMCatalogItem(manifest: entry, parsed: ROMPathParser.parse(manifest: entry), fileInfo: fileInfo)
        }

        let summaries = MachineReadinessEvaluator.evaluate(items: items, isReferenceOnlyMode: roots.isEmpty)
        return [
            "reference_only": roots.isEmpty,
            "models": summaries.map { summary in
                [
                    "id": summary.model.id,
                    "name": summary.model.name,
                    "status": summary.status.label,
                    "summary": summary.summaryNote,
                    "installed_matching_roms": summary.installedMatchingROMs,
                    "total_matching_roms": summary.totalMatchingROMs,
                    "requirements": summary.requirements.map {
                        [
                            "label": $0.label,
                            "satisfied": $0.isSatisfied,
                            "matched_title": $0.matchedItem?.displayTitle as Any
                        ] as [String: Any]
                    }
                ] as [String: Any]
            }
        ]
    }

    private func handleCompareROMs(_ args: [String: Any]) throws -> [String: Any] {
        let leftPath = try requiredString(args, "left_path")
        let rightPath = try requiredString(args, "right_path")
        let left = try loadROMFile(path: leftPath)
        let right = try loadROMFile(path: rightPath)

        let leftInfo = ROMBinaryInspector.inspect(data: left.data, fileName: left.name)
        let rightInfo = ROMBinaryInspector.inspect(data: right.data, fileName: right.name)
        let byteDiff = ROMDiffEngine.buildByteDiff(left: left.data, right: right.data)

        let leftRes = Dictionary(uniqueKeysWithValues: leftInfo.residents.map { ($0.name, $0.version) })
        let rightRes = Dictionary(uniqueKeysWithValues: rightInfo.residents.map { ($0.name, $0.version) })
        let allNames = Set(leftRes.keys).union(rightRes.keys).sorted()
        var residentChanges: [[String: Any]] = []
        for name in allNames {
            switch (leftRes[name], rightRes[name]) {
            case (nil, let rv?): residentChanges.append(["name": name, "status": "added", "to_version": rv])
            case (let lv?, nil): residentChanges.append(["name": name, "status": "removed", "from_version": lv])
            case (let lv?, let rv?) where lv != rv: residentChanges.append(["name": name, "status": "changed", "from_version": lv, "to_version": rv])
            default: break
            }
        }

        return [
            "left": [
                "file": left.name,
                "bytes": left.data.count,
                "md5": leftInfo.md5,
                "version": leftInfo.header?.versionString as Any,
                "checksum_valid": leftInfo.checksum?.isValid as Any
            ],
            "right": [
                "file": right.name,
                "bytes": right.data.count,
                "md5": rightInfo.md5,
                "version": rightInfo.header?.versionString as Any,
                "checksum_valid": rightInfo.checksum?.isValid as Any
            ],
            "resident_changes": residentChanges,
            "byte_diff": byteDiff.map {
                [
                    "differing_bytes": $0.differingBytes,
                    "percent_different": $0.percentDifferent,
                    "changed_ranges": $0.changedRanges.map(\.rangeLabel),
                    "truncated": $0.truncatedRanges
                ] as [String: Any]
            } as Any
        ]
    }

    private func handleSaveResearchProfile(_ args: [String: Any]) throws -> [String: Any] {
        let romID = try requiredString(args, "rom_id")
        let summary = try requiredString(args, "summary")

        let existing = loadCachedResearch(for: romID)
        let baseline: ROMResearch?
        if let entry = (try? deduplicateEntries(manifestLoader()))?.first(where: { $0.destination == romID }) {
            let item = ROMCatalogItem(manifest: entry, parsed: ROMPathParser.parse(manifest: entry), fileInfo: nil)
            baseline = ROMKnowledgeBase.baselineResearch(for: item)
        } else {
            baseline = nil
        }

        func pickString(_ key: String, fallback: String) -> String {
            if let v = args[key] as? String, !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return v
            }
            return fallback
        }

        func pickArray(_ key: String, fallback: [String]) -> [String] {
            if let arr = args[key] as? [String], !arr.isEmpty {
                return arr
            }
            return fallback
        }

        let research = ROMResearch(
            romID: romID,
            title: pickString("title", fallback: existing?.title ?? baseline?.title ?? romID),
            summary: summary,
            contentsDescription: pickString("contents_description", fallback: existing?.contentsDescription ?? baseline?.contentsDescription ?? ""),
            purpose: pickString("purpose", fallback: existing?.purpose ?? baseline?.purpose ?? ""),
            hardwareIDs: pickArray("hardware_ids", fallback: existing?.hardwareIDs ?? baseline?.hardwareIDs ?? []),
            history: pickString("history", fallback: existing?.history ?? baseline?.history ?? ""),
            technicalInsights: pickArray("technical_insights", fallback: existing?.technicalInsights ?? baseline?.technicalInsights ?? []),
            notableLibraries: pickArray("notable_libraries", fallback: existing?.notableLibraries ?? baseline?.notableLibraries ?? []),
            compatibilityNotes: pickString("compatibility_notes", fallback: existing?.compatibilityNotes ?? baseline?.compatibilityNotes ?? ""),
            researchSource: .hybrid,
            researchedAt: Date()
        )

        try FileManager.default.createDirectory(at: researchCacheDirectory, withIntermediateDirectories: true)
        let outURL = researchCacheDirectory.appendingPathComponent(safeFileName(for: romID) + ".json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(research).write(to: outURL, options: .atomic)

        return [
            "saved": true,
            "rom_id": romID,
            "cache_path": outURL.path,
            "title": research.title
        ]
    }

    private func handlePrepEPROM(_ args: [String: Any]) throws -> [String: Any] {
        let inputPath = try requiredString(args, "input_path")
        let outputPath = try requiredString(args, "output_path")
        let operation = try requiredString(args, "operation").lowercased()
        let loaded = try loadROMFile(path: inputPath)
        let outURL = URL(fileURLWithPath: outputPath)

        switch operation {
        case "repair_checksum":
            let out = try ROMWorkshopEngine.repairAmigaChecksum(loaded.data)
            try out.write(to: outURL, options: .atomic)
            return epromOutput(paths: [outURL.path], data: out)

        case "byte_swap":
            let out = ROMWorkshopEngine.byteSwap16(loaded.data)
            try out.write(to: outURL, options: .atomic)
            return epromOutput(paths: [outURL.path], data: out)

        case "double_256_to_512":
            let out = try ROMWorkshopEngine.double256To512(loaded.data)
            try out.write(to: outURL, options: .atomic)
            return epromOutput(paths: [outURL.path], data: out)

        case "split_hi_lo":
            let pair = try ROMWorkshopEngine.split32BitToHILO(loaded.data)
            var isDir: ObjCBool = false
            let hiURL: URL
            let loURL: URL
            if FileManager.default.fileExists(atPath: outputPath, isDirectory: &isDir), isDir.boolValue {
                let base = (loaded.name as NSString).deletingPathExtension
                hiURL = outURL.appendingPathComponent("\(base)-HI-U6A.bin")
                loURL = outURL.appendingPathComponent("\(base)-LO-U6B.bin")
            } else {
                let stem = outURL.deletingPathExtension().path
                hiURL = URL(fileURLWithPath: "\(stem)-HI-U6A.bin")
                loURL = URL(fileURLWithPath: "\(stem)-LO-U6B.bin")
            }
            try pair.hi.write(to: hiURL, options: .atomic)
            try pair.lo.write(to: loURL, options: .atomic)
            return [
                "output_paths": [hiURL.path, loURL.path],
                "hi_md5": ROMBinaryInspector.md5Hex(pair.hi),
                "lo_md5": ROMBinaryInspector.md5Hex(pair.lo),
                "each_bytes": pair.hi.count
            ]

        case "decrypt_cloanto":
            let keyData: Data
            if let keyPath = args["rom_key_path"] as? String {
                keyData = try Data(contentsOf: URL(fileURLWithPath: keyPath))
            } else if let autoKey = nearbyROMKey(for: URL(fileURLWithPath: inputPath)) {
                keyData = autoKey
            } else {
                throw ROMWorkshopError.missingROMKey
            }
            let out = try ROMWorkshopEngine.decryptCloanto(loaded.data, romKey: keyData)
            try out.write(to: outURL, options: .atomic)
            return epromOutput(paths: [outURL.path], data: out)

        default:
            throw MCPToolError.message("Unsupported operation '\(operation)'. Use repair_checksum, byte_swap, double_256_to_512, split_hi_lo, or decrypt_cloanto.")
        }
    }

    private func handlePatchROM(_ args: [String: Any]) throws -> [String: Any] {
        let mode = try requiredString(args, "mode").lowercased()
        let outputPath = try requiredString(args, "output_path")
        let outURL = URL(fileURLWithPath: outputPath)

        switch mode {
        case "apply":
            let romPath = try requiredString(args, "rom_path")
            let patchPath = try requiredString(args, "patch_path")
            let repair = (args["repair_checksum"] as? Bool) ?? true
            let loaded = try loadROMFile(path: romPath)
            let patchURL = URL(fileURLWithPath: patchPath)
            let patchData = try Data(contentsOf: patchURL)
            var patched = patchURL.pathExtension.lowercased() == "bps"
                ? try ROMWorkshopEngine.applyBPS(patch: patchData, to: loaded.data)
                : try ROMWorkshopEngine.applyIPS(patch: patchData, to: loaded.data)
            if repair, patched.count >= 65_536, patched.count % 4 == 0 {
                patched = try ROMWorkshopEngine.repairAmigaChecksum(patched)
            }
            try patched.write(to: outURL, options: .atomic)
            return epromOutput(paths: [outURL.path], data: patched)

        case "create":
            let origPath = try requiredString(args, "original_path")
            let modPath = try requiredString(args, "modified_path")
            let original = try loadROMFile(path: origPath).data
            let modified = try loadROMFile(path: modPath).data
            let ips = try ROMWorkshopEngine.createIPS(from: original, to: modified)
            try ips.write(to: outURL, options: .atomic)
            return [
                "output_path": outURL.path,
                "patch_bytes": ips.count,
                "md5": ROMBinaryInspector.md5Hex(ips)
            ]

        default:
            throw MCPToolError.message("Unsupported mode '\(mode)'. Use 'apply' or 'create'.")
        }
    }

    private func handleKickstart13BootScreen(_ args: [String: Any]) throws -> [String: Any] {
        let romPath = try requiredString(args, "rom_path")
        let action = try requiredString(args, "action").lowercased()
        let loaded = try loadROMFile(path: romPath)
        var doc = try KickstartBootScreenEngine.extract(from: loaded.data)

        switch action {
        case "inspect":
            return [
                "layout": doc.layout.layoutDescription,
                "palette": doc.palette.map { "$\($0.hexWord)" },
                "vector_ops": doc.vectorOps.count,
                "vector_bytes_used": doc.vectorEncodedByteCount,
                "vector_capacity": KickstartBootScreenLayout.vectorCapacity,
                "bitmap_count": doc.bitmaps.count,
                "bitmap_bytes_used": doc.bitmapEncodedByteCount,
                "bitmap_capacity": KickstartBootScreenLayout.bitmapCapacity
            ]

        case "recolor":
            let outputPath = try requiredString(args, "output_path")
            if let presetID = (args["preset"] as? String)?.lowercased(),
               let preset = BootScreenPalettePreset.presets.first(where: { $0.id == presetID }) {
                doc.palette = preset.colors
            } else if let hexList = args["palette"] as? [String], hexList.count == 4 {
                let parsed = hexList.compactMap { raw -> AmigaColor12? in
                    let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                        .replacingOccurrences(of: "$", with: "")
                        .replacingOccurrences(of: "0x", with: "")
                        .replacingOccurrences(of: "0X", with: "")
                    if cleaned.count <= 4, let word = UInt16(cleaned, radix: 16) {
                        return AmigaColor12(word16: word)
                    }
                    return AmigaColor12.fromCSSHex(raw)
                }
                guard parsed.count == 4 else {
                    throw MCPToolError.message("palette must contain 4 valid $0RGB hex colors.")
                }
                doc.palette = parsed
            } else {
                throw MCPToolError.message("Provide either 'preset' (midnight, amber, green, synthwave, wb2grey) or 4-element 'palette'.")
            }

            let out = try KickstartBootScreenEngine.apply(doc, to: loaded.data, repairChecksum: true)
            let outURL = URL(fileURLWithPath: outputPath)
            try out.write(to: outURL, options: .atomic)
            var result = epromOutput(paths: [outURL.path], data: out)
            result["palette"] = doc.palette.map { "$\($0.hexWord)" }
            return result

        case "export_svg":
            let outputPath = try requiredString(args, "output_path")
            let svg = KickstartBootScreenEngine.exportSVG(doc)
            let outURL = URL(fileURLWithPath: outputPath)
            try Data(svg.utf8).write(to: outURL, options: .atomic)
            return [
                "output_path": outURL.path,
                "svg_bytes": svg.utf8.count,
                "vector_ops": doc.vectorOps.count
            ]

        default:
            throw MCPToolError.message("Unsupported action '\(action)'. Use inspect, recolor, or export_svg.")
        }
    }

    // MARK: - Tool Schemas

    private func toolDefinitions() -> [[String: Any]] {
        [
            [
                "name": "search_catalog",
                "description": "Search Amiga ROM Explorer's bundled reference catalog (150 profiles) by keyword, category, or machine.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "query": ["type": "string", "description": "Optional search text (version, title, machine, destination)"],
                        "category": ["type": "string", "description": "Optional: kickstart, extended, boot, bootstrap, cartridge"],
                        "machine": ["type": "string", "description": "Optional Amiga model id such as a500, a1200, cd32"],
                        "limit": ["type": "integer", "description": "Max items to return (1–100, default 25)"]
                    ]
                ]
            ],
            [
                "name": "inspect_rom",
                "description": "Inspect a local .rom, .bin, .adf, or .zip firmware file (Kickstart header, native checksum, encoding, hashes, catalog match, and $4AFC Resident modules).",
                "inputSchema": [
                    "type": "object",
                    "required": ["path"],
                    "properties": [
                        "path": ["type": "string", "description": "Absolute path to a .rom, .bin, .adf, or .zip file"],
                        "rom_key_path": ["type": "string", "description": "Optional path to Cloanto rom.key"]
                    ]
                ]
            ],
            [
                "name": "scan_library",
                "description": "Scan local ROM folder(s) (including .zip archives) and return matches, skipped archives, checksum mismatches, and unrecognized files.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "path": ["type": "string", "description": "Optional folder path; defaults to the folder(s) configured in Settings"]
                    ]
                ]
            ],
            [
                "name": "hardware_readiness",
                "description": "Evaluate canonical Kickstart and Extended ROM readiness across all 13 Amiga hardware models.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "path": ["type": "string", "description": "Optional folder path; defaults to configured library folder(s)"]
                    ]
                ]
            ],
            [
                "name": "compare_roms",
                "description": "Compare two ROM files side by side (headers, checksums, Resident module version diffs, and changed byte ranges).",
                "inputSchema": [
                    "type": "object",
                    "required": ["left_path", "right_path"],
                    "properties": [
                        "left_path": ["type": "string", "description": "Path to first ROM or .zip"],
                        "right_path": ["type": "string", "description": "Path to second ROM or .zip"]
                    ]
                ]
            ],
            [
                "name": "save_research_profile",
                "description": "Save a researched ROM profile straight into Amiga ROM Explorer's local cache (useful when an external AI agent replaces Ollama).",
                "inputSchema": [
                    "type": "object",
                    "required": ["rom_id", "summary"],
                    "properties": [
                        "rom_id": ["type": "string", "description": "Catalog ROM id (manifest destination path)"],
                        "title": ["type": "string"],
                        "summary": ["type": "string"],
                        "contents_description": ["type": "string"],
                        "purpose": ["type": "string"],
                        "hardware_ids": ["type": "array", "items": ["type": "string"]],
                        "history": ["type": "string"],
                        "technical_insights": ["type": "array", "items": ["type": "string"]],
                        "notable_libraries": ["type": "array", "items": ["type": "string"]],
                        "compatibility_notes": ["type": "string"]
                    ]
                ]
            ],
            [
                "name": "prep_eprom",
                "description": "Run non-destructive EPROM prep operations: repair_checksum, byte_swap, double_256_to_512, split_hi_lo, or decrypt_cloanto.",
                "inputSchema": [
                    "type": "object",
                    "required": ["input_path", "output_path", "operation"],
                    "properties": [
                        "input_path": ["type": "string"],
                        "output_path": ["type": "string"],
                        "operation": ["type": "string", "enum": ["repair_checksum", "byte_swap", "double_256_to_512", "split_hi_lo", "decrypt_cloanto"]],
                        "rom_key_path": ["type": "string"]
                    ]
                ]
            ],
            [
                "name": "patch_rom",
                "description": "Apply an .ips/.bps patch to a ROM (mode='apply') or create a shareable .ips binary delta (mode='create').",
                "inputSchema": [
                    "type": "object",
                    "required": ["mode", "output_path"],
                    "properties": [
                        "mode": ["type": "string", "enum": ["apply", "create"]],
                        "rom_path": ["type": "string"],
                        "patch_path": ["type": "string"],
                        "original_path": ["type": "string"],
                        "modified_path": ["type": "string"],
                        "output_path": ["type": "string"],
                        "repair_checksum": ["type": "boolean"]
                    ]
                ]
            ],
            [
                "name": "kickstart13_boot_screen",
                "description": "Inspect, recolor (by preset or 4 $0RGB hex colors), or export SVG for the classic Kickstart 1.3 (r34.005) hand-and-disk boot screen.",
                "inputSchema": [
                    "type": "object",
                    "required": ["rom_path", "action"],
                    "properties": [
                        "rom_path": ["type": "string"],
                        "action": ["type": "string", "enum": ["inspect", "recolor", "export_svg"]],
                        "preset": ["type": "string", "enum": ["midnight", "amber", "green", "synthwave", "wb2grey"]],
                        "palette": ["type": "array", "items": ["type": "string"]],
                        "output_path": ["type": "string"]
                    ]
                ]
            ]
        ]
    }

    // MARK: - Helpers

    private enum MCPToolError: LocalizedError {
        case message(String)
        var errorDescription: String? {
            switch self { case .message(let msg): msg }
        }
    }

    private func requiredString(_ args: [String: Any], _ key: String) throws -> String {
        guard let value = args[key] as? String, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw MCPToolError.message("Missing required argument '\(key)'.")
        }
        return value
    }

    private func loadROMFile(path: String) throws -> (name: String, data: Data) {
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw MCPToolError.message("File not found: \(path)")
        }
        if url.pathExtension.lowercased() == "zip" {
            guard let entry = ZIPArchiveReader.extractFirmwareEntries(from: url).first else {
                throw MCPToolError.message("No firmware entry found inside ZIP archive: \(url.lastPathComponent)")
            }
            return ((entry.name as NSString).lastPathComponent, entry.data)
        }
        let data = try Data(contentsOf: url)
        return (url.lastPathComponent, data)
    }

    private func nearbyROMKey(for url: URL) -> Data? {
        let keyURL = url.deletingLastPathComponent().appendingPathComponent("rom.key")
        return try? Data(contentsOf: keyURL)
    }

    private func resolveLibraryRoots(explicitPath: String?) -> [URL] {
        if let explicitPath, !explicitPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return [URL(fileURLWithPath: explicitPath, isDirectory: true).standardizedFileURL]
        }
        return defaultLibraryPaths.compactMap { path in
            guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else { return nil }
            return URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        }
    }

    private func deduplicateEntries(_ entries: [ManifestEntry]) -> [ManifestEntry] {
        var indexByDestination: [String: Int] = [:]
        var result: [ManifestEntry] = []
        for entry in entries {
            if let existingIdx = indexByDestination[entry.destination] {
                if result[existingIdx].status == .duplicateSameContent && entry.status != .duplicateSameContent {
                    result[existingIdx] = entry
                }
            } else {
                indexByDestination[entry.destination] = result.count
                result.append(entry)
            }
        }
        return result
    }

    private func parseCategory(_ raw: String) -> ROMCategory? {
        switch raw {
        case "kickstart": .kickstart
        case "extended", "extended-rom", "extended_rom": .extendedROM
        case "boot", "boot-rom", "boot_rom": .bootROM
        case "bootstrap": .bootstrap
        case "cartridge", "cartridges": .cartridges
        default: ROMCategory(rawValue: raw)
        }
    }

    private func loadCachedResearch(for romID: String) -> ROMResearch? {
        let userFile = researchCacheDirectory.appendingPathComponent(safeFileName(for: romID) + ".json")
        if let data = try? Data(contentsOf: userFile),
           let decoded = try? JSONDecoder().decode(ROMResearch.self, from: data) {
            return decoded
        }
        if let bundledDir = BundledCatalogLoader.researchDirectoryURL() {
            let bundledFile = bundledDir.appendingPathComponent(safeFileName(for: romID) + ".json")
            if let data = try? Data(contentsOf: bundledFile),
               let decoded = try? JSONDecoder().decode(ROMResearch.self, from: data) {
                return decoded
            }
        }
        return nil
    }

    private func safeFileName(for romID: String) -> String {
        romID
            .replacingOccurrences(of: "/", with: "__")
            .replacingOccurrences(of: ":", with: "_")
    }

    private func epromOutput(paths: [String], data: Data) -> [String: Any] {
        [
            "output_paths": paths,
            "bytes": data.count,
            "md5": ROMBinaryInspector.md5Hex(data),
            "checksum_valid": ROMBinaryInspector.computeAmigaChecksum(data)?.isValid as Any
        ]
    }

    private func toolSuccess(_ payload: Any) -> [String: Any] {
        let text: String
        if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
           let string = String(data: data, encoding: .utf8) {
            text = string
        } else {
            text = "{}"
        }
        return [
            "content": [
                ["type": "text", "text": text]
            ],
            "isError": false
        ]
    }

    private func toolError(_ message: String) -> [String: Any] {
        [
            "content": [
                ["type": "text", "text": message]
            ],
            "isError": true
        ]
    }

    private func makeResultResponse(id: Any?, result: Any) -> String? {
        let object: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id ?? NSNull(),
            "result": result
        ]
        return serialize(object)
    }

    private func makeErrorResponse(id: Any?, code: Int, message: String) -> String? {
        let object: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id ?? NSNull(),
            "error": [
                "code": code,
                "message": message
            ]
        ]
        return serialize(object)
    }

    private func serialize(_ object: [String: Any]) -> String? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let string = String(data: data, encoding: .utf8) else {
            return nil
        }
        return string
    }
}
