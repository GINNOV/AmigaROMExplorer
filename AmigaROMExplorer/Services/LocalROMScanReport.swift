import Foundation

struct ScannedROMFileSummary: Identifiable, Hashable, Sendable {
    let url: URL
    let displayName: String
    let md5: String
    let byteCount: Int
    let detail: String?

    init(
        url: URL,
        displayName: String,
        md5: String,
        byteCount: Int,
        detail: String? = nil
    ) {
        self.url = url
        self.displayName = displayName
        self.md5 = md5
        self.byteCount = byteCount
        self.detail = detail
    }

    var id: String { url.standardizedFileURL.path }
}

struct ChecksumMismatchSummary: Identifiable, Hashable, Sendable {
    let file: ScannedROMFileSummary
    let hint: String
    let expectedMD5: String?
    let catalogDestination: String?

    var id: String { file.id }
}

struct LocalROMScanReport: Equatable, Sendable {
    let scannedFirmwareFiles: Int
    let matchedCatalogEntries: Int
    let skippedArchiveFiles: [ScannedROMFileSummary]
    let validUnlistedFiles: [ScannedROMFileSummary]
    let unrecognizedFiles: [ScannedROMFileSummary]
    let checksumMismatches: [ChecksumMismatchSummary]

    init(
        scannedFirmwareFiles: Int,
        matchedCatalogEntries: Int,
        skippedArchiveFiles: [ScannedROMFileSummary],
        validUnlistedFiles: [ScannedROMFileSummary] = [],
        unrecognizedFiles: [ScannedROMFileSummary],
        checksumMismatches: [ChecksumMismatchSummary]
    ) {
        self.scannedFirmwareFiles = scannedFirmwareFiles
        self.matchedCatalogEntries = matchedCatalogEntries
        self.skippedArchiveFiles = skippedArchiveFiles
        self.validUnlistedFiles = validUnlistedFiles
        self.unrecognizedFiles = unrecognizedFiles
        self.checksumMismatches = checksumMismatches
    }

    static let empty = LocalROMScanReport(
        scannedFirmwareFiles: 0,
        matchedCatalogEntries: 0,
        skippedArchiveFiles: [],
        validUnlistedFiles: [],
        unrecognizedFiles: [],
        checksumMismatches: []
    )

    var summaryLine: String {
        var parts = ["Scanned \(scannedFirmwareFiles) file\(scannedFirmwareFiles == 1 ? "" : "s")"]
        parts.append("\(matchedCatalogEntries) matched catalog entr\(matchedCatalogEntries == 1 ? "y" : "ies")")

        if !validUnlistedFiles.isEmpty {
            let count = validUnlistedFiles.count
            parts.append("\(count) valid unlisted")
        }

        if !checksumMismatches.isEmpty {
            let count = checksumMismatches.count
            parts.append("\(count) checksum mismatch\(count == 1 ? "" : "es")")
        }

        if !unrecognizedFiles.isEmpty {
            let count = unrecognizedFiles.count
            parts.append("\(count) unrecognized")
        }

        if !skippedArchiveFiles.isEmpty {
            let count = skippedArchiveFiles.count
            parts.append("\(count) skipped archive\(count == 1 ? "" : "s")")
        }

        return parts.joined(separator: " · ")
    }

    var hasIssues: Bool {
        !checksumMismatches.isEmpty || !validUnlistedFiles.isEmpty || !unrecognizedFiles.isEmpty || !skippedArchiveFiles.isEmpty
    }

    func exportMarkdown() -> String {
        var lines: [String] = [
            "# Amiga ROM Explorer Scan Audit",
            "",
            summaryLine,
            ""
        ]

        if !checksumMismatches.isEmpty {
            lines.append("## Checksum Mismatches")
            lines.append("")
            lines.append("| File | Hint | Expected MD5 | Found MD5 |")
            lines.append("| --- | --- | --- | --- |")
            for item in checksumMismatches {
                lines.append("| `\(item.file.displayName)` | \(item.hint) | `\(item.expectedMD5 ?? "—")` | `\(item.file.md5)` |")
            }
            lines.append("")
        }

        if !validUnlistedFiles.isEmpty {
            lines.append("## Valid ROMs Not in Reference Catalog")
            lines.append("")
            lines.append("| File | Size (bytes) | MD5 | Details |")
            lines.append("| --- | ---: | --- | --- |")
            for item in validUnlistedFiles {
                lines.append("| `\(item.displayName)` | \(item.byteCount) | `\(item.md5)` | \(item.detail ?? "—") |")
            }
            lines.append("")
        }

        if !unrecognizedFiles.isEmpty {
            lines.append("## Unrecognized Files")
            lines.append("")
            lines.append("| File | Size (bytes) | MD5 |")
            lines.append("| --- | ---: | --- |")
            for item in unrecognizedFiles {
                lines.append("| `\(item.displayName)` | \(item.byteCount) | `\(item.md5)` |")
            }
            lines.append("")
        }

        if !skippedArchiveFiles.isEmpty {
            lines.append("## Skipped Archives")
            lines.append("")
            for item in skippedArchiveFiles {
                lines.append("- `\(item.displayName)` (\(item.byteCount) bytes)")
            }
            lines.append("")
        }

        return lines.joined(separator: "\n")
    }

    func exportCSV() -> String {
        func esc(_ value: String) -> String {
            "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        var rows: [String] = ["category,file,size_bytes,md5,expected_md5,hint"]
        for m in checksumMismatches {
            rows.append(["mismatch", m.file.displayName, String(m.file.byteCount), m.file.md5, m.expectedMD5 ?? "", m.hint].map(esc).joined(separator: ","))
        }
        for v in validUnlistedFiles {
            rows.append(["valid_unlisted", v.displayName, String(v.byteCount), v.md5, "", v.detail ?? "Valid ROM not in reference catalog"].map(esc).joined(separator: ","))
        }
        for u in unrecognizedFiles {
            rows.append(["unrecognized", u.displayName, String(u.byteCount), u.md5, "", u.detail ?? "Not in reference catalog"].map(esc).joined(separator: ","))
        }
        for s in skippedArchiveFiles {
            rows.append(["skipped_archive", s.displayName, String(s.byteCount), "", "", "Extract before scanning"].map(esc).joined(separator: ","))
        }
        return rows.joined(separator: "\n")
    }

    func exportJSON() -> String {
        struct Payload: Encodable {
            let summary: String
            let scannedFirmwareFiles: Int
            let matchedCatalogEntries: Int
            let checksumMismatches: [Mismatch]
            let validUnlistedFiles: [FileEntry]
            let unrecognizedFiles: [FileEntry]
            let skippedArchiveFiles: [FileEntry]
        }
        struct Mismatch: Encodable {
            let file: String
            let path: String
            let md5: String
            let expectedMD5: String?
            let hint: String
            let catalogDestination: String?
        }
        struct FileEntry: Encodable {
            let file: String
            let path: String
            let byteCount: Int
            let md5: String
            let detail: String?
        }
        let payload = Payload(
            summary: summaryLine,
            scannedFirmwareFiles: scannedFirmwareFiles,
            matchedCatalogEntries: matchedCatalogEntries,
            checksumMismatches: checksumMismatches.map {
                Mismatch(
                    file: $0.file.displayName,
                    path: $0.file.url.path,
                    md5: $0.file.md5,
                    expectedMD5: $0.expectedMD5,
                    hint: $0.hint,
                    catalogDestination: $0.catalogDestination
                )
            },
            validUnlistedFiles: validUnlistedFiles.map {
                FileEntry(file: $0.displayName, path: $0.url.path, byteCount: $0.byteCount, md5: $0.md5, detail: $0.detail)
            },
            unrecognizedFiles: unrecognizedFiles.map {
                FileEntry(file: $0.displayName, path: $0.url.path, byteCount: $0.byteCount, md5: $0.md5, detail: $0.detail)
            },
            skippedArchiveFiles: skippedArchiveFiles.map {
                FileEntry(file: $0.displayName, path: $0.url.path, byteCount: $0.byteCount, md5: $0.md5, detail: $0.detail)
            }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(payload),
              let string = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return string
    }
}

struct LocalROMScanBundle: Sendable {
    let index: LocalROMIndex
    let skippedArchives: [ScannedROMFileSummary]
}

enum LocalROMScanner {
    static let archiveExtensions: Set<String> = ["zip", "7z", "rar", "lha", "lzx"]

    static func scan(root: URL) -> LocalROMScanBundle {
        scanSinglePass(root: root)
    }

    static func scan(roots: [URL]) -> LocalROMScanBundle {
        var allFiles: [LocalROMFile] = []
        var allSkipped: [ScannedROMFileSummary] = []
        var seenSkipped = Set<String>()

        for root in roots {
            let bundle = scanSinglePass(root: root)
            allFiles.append(contentsOf: bundle.index.files)
            for skipped in bundle.skippedArchives where seenSkipped.insert(skipped.id).inserted {
                allSkipped.append(skipped)
            }
        }

        allSkipped.sort { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        return LocalROMScanBundle(index: LocalROMIndex.index(from: allFiles), skippedArchives: allSkipped)
    }

    static func scanSinglePass(root: URL) -> LocalROMScanBundle {
        let manager = FileManager.default
        guard let enumerator = manager.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return LocalROMScanBundle(index: .empty, skippedArchives: [])
        }

        var files: [LocalROMFile] = []
        var skipped: [ScannedROMFileSummary] = []

        for case let fileURL as URL in enumerator {
            let ext = fileURL.pathExtension.lowercased()
            if ext == "zip" {
                let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
                if values?.isDirectory == true || values?.isRegularFile == false { continue }
                let zipEntries = ZIPArchiveReader.extractFirmwareEntries(from: fileURL)
                if zipEntries.isEmpty {
                    skipped.append(
                        ScannedROMFileSummary(
                            url: fileURL,
                            displayName: fileURL.lastPathComponent,
                            md5: "",
                            byteCount: values?.fileSize ?? 0
                        )
                    )
                } else {
                    for entry in zipEntries {
                        let entryBasename = ((entry.name as NSString).lastPathComponent).lowercased()
                        let analysis = LocalROMIndex.analyzeBinaryVariants(
                            data: entry.data,
                            fileName: (entry.name as NSString).lastPathComponent
                        )
                        files.append(
                            LocalROMFile(
                                url: fileURL,
                                basename: entryBasename,
                                normalizedName: LocalROMIndex.normalizeName(entryBasename),
                                byteCount: entry.data.count,
                                md5: ROMBinaryInspector.md5Hex(entry.data),
                                modifiedAt: values?.contentModificationDate,
                                archiveEntryName: entry.name,
                                alternateMD5s: analysis.alternateMD5s,
                                binaryHint: analysis.binaryHint,
                                hasValidBinaryROM: analysis.hasValidBinaryROM,
                                isSplitChip: analysis.isSplitChip
                            )
                        )
                    }
                }
            } else if archiveExtensions.contains(ext) {
                let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey])
                if values?.isDirectory == true || values?.isRegularFile == false { continue }
                skipped.append(
                    ScannedROMFileSummary(
                        url: fileURL,
                        displayName: fileURL.lastPathComponent,
                        md5: "",
                        byteCount: values?.fileSize ?? 0
                    )
                )
            } else if LocalROMIndex.isFirmwareFile(fileURL) {
                if let file = LocalROMIndex.inspect(fileURL) {
                    files.append(file)
                }
            }
        }

        pairSplitChipFiles(&files)
        skipped.sort { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        return LocalROMScanBundle(index: LocalROMIndex.index(from: files), skippedArchives: skipped)
    }

    private struct SplitPairKey: Hashable {
        let directory: String
        let stem: String
        let byteCount: Int
    }

    private enum SplitHalf {
        case hi
        case lo
    }

    private static let splitTokenPairs: [(hi: String, lo: String)] = [
        ("even", "odd"),
        ("hi", "lo"),
        ("u6a", "u6b"),
        ("rom0", "rom1")
    ]

    private static func splitHalfInfo(for basename: String) -> (half: SplitHalf, stem: String)? {
        let lower = basename.lowercased()
        for pair in splitTokenPairs {
            for (token, half) in [(pair.hi, SplitHalf.hi), (pair.lo, SplitHalf.lo)] {
                let pattern = "(^|[^a-z0-9])\(NSRegularExpression.escapedPattern(for: token))([^a-z0-9]|$)"
                if let regex = try? NSRegularExpression(pattern: pattern),
                   let match = regex.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)),
                   let fullRange = Range(match.range, in: lower) {
                    let prefix = String(lower[..<fullRange.lowerBound])
                    let suffix = String(lower[fullRange.upperBound...])
                    let leadSep = Range(match.range(at: 1), in: lower).map { String(lower[$0]) } ?? ""
                    let trailSep = Range(match.range(at: 2), in: lower).map { String(lower[$0]) } ?? ""
                    let stem = "\(prefix)\(leadSep)<PAIR>\(trailSep)\(suffix)"
                    return (half, stem)
                }
            }
        }
        return nil
    }

    private static func pairSplitChipFiles(_ files: inout [LocalROMFile]) {
        let validChipSizes: Set<Int> = [65_536, 131_072, 262_144, 524_288]
        var buckets: [SplitPairKey: (hi: Int?, lo: Int?)] = [:]

        for idx in files.indices {
            let file = files[idx]
            guard file.archiveEntryName == nil,
                  validChipSizes.contains(file.byteCount),
                  let info = splitHalfInfo(for: file.basename) else { continue }
            let key = SplitPairKey(
                directory: file.url.deletingLastPathComponent().standardizedFileURL.path,
                stem: info.stem,
                byteCount: file.byteCount
            )
            var slot = buckets[key] ?? (nil, nil)
            if info.half == .hi, slot.hi == nil { slot.hi = idx }
            if info.half == .lo, slot.lo == nil { slot.lo = idx }
            buckets[key] = slot
        }

        for (_, slot) in buckets {
            guard let hiIdx = slot.hi, let loIdx = slot.lo else { continue }
            let hiFile = files[hiIdx]
            let loFile = files[loIdx]
            guard let hiData = try? Data(contentsOf: hiFile.url, options: [.mappedIfSafe]),
                  let loData = try? Data(contentsOf: loFile.url, options: [.mappedIfSafe]),
                  hiData.count == loData.count, hiData.count >= 2, hiData.count % 2 == 0 else { continue }

            var joinedCandidates: [Data] = []
            if let normal = try? ROMWorkshopEngine.joinHILO(hi: hiData, lo: loData) {
                joinedCandidates.append(normal)
                joinedCandidates.append(ROMWorkshopEngine.byteSwap16(normal))
            }
            if let swappedOrder = try? ROMWorkshopEngine.joinHILO(hi: loData, lo: hiData) {
                joinedCandidates.append(swappedOrder)
                joinedCandidates.append(ROMWorkshopEngine.byteSwap16(swappedOrder))
            }

            let joinedMD5s = joinedCandidates.map { ROMBinaryInspector.md5Hex($0) }
            var pairHint: String?
            var pairIsValid = false
            for candidate in joinedCandidates {
                let info = ROMBinaryInspector.inspect(data: candidate)
                if let header = info.header, let checksum = info.checksum, checksum.isValid {
                    pairIsValid = true
                    pairHint = "Valid split pair · Kickstart \(header.versionString) (\(header.romSizeLabel) · Checksum OK) — variant not in reference catalog"
                    break
                }
            }

            let mergedHiAlts = Array(Set(hiFile.alternateMD5s + joinedMD5s)).sorted()
            let mergedLoAlts = Array(Set(loFile.alternateMD5s + joinedMD5s)).sorted()
            files[hiIdx] = hiFile.updating(
                alternateMD5s: mergedHiAlts,
                binaryHint: pairHint ?? hiFile.binaryHint,
                hasValidBinaryROM: pairIsValid || hiFile.hasValidBinaryROM
            )
            files[loIdx] = loFile.updating(
                alternateMD5s: mergedLoAlts,
                binaryHint: pairHint ?? loFile.binaryHint,
                hasValidBinaryROM: pairIsValid || loFile.hasValidBinaryROM
            )
        }
    }
}

enum LocalROMScanAnalyzer {
    static func makeReport(
        scanBundle: LocalROMScanBundle,
        matchedURLs: Set<URL>,
        matchedMD5s: Set<String> = [],
        entries: [ManifestEntry],
        checksums: ROMChecksumIndex,
        matchedCatalogEntries: Int
    ) -> LocalROMScanReport {
        let normalizedMatched = Set(matchedURLs.map(\.standardizedFileURL))
        var validUnlisted: [ScannedROMFileSummary] = []
        var unrecognized: [ScannedROMFileSummary] = []
        var mismatches: [ChecksumMismatchSummary] = []

        for file in scanBundle.index.files {
            let isMatched = normalizedMatched.contains(file.url.standardizedFileURL)
                || (!file.md5.isEmpty && matchedMD5s.contains(file.md5))
                || file.alternateMD5s.contains(where: { matchedMD5s.contains($0) })
            if isMatched {
                continue
            }

            let displayName: String
            if let entryName = file.archiveEntryName {
                displayName = "\(file.url.lastPathComponent) → \((entryName as NSString).lastPathComponent)"
            } else {
                displayName = file.url.lastPathComponent
            }

            let summary = ScannedROMFileSummary(
                url: file.url,
                displayName: displayName,
                md5: file.md5,
                byteCount: file.byteCount,
                detail: file.binaryHint
            )

            if file.hasValidBinaryROM {
                validUnlisted.append(summary)
            } else if let mismatch = mismatchHint(for: file, entries: entries, checksums: checksums) {
                mismatches.append(
                    ChecksumMismatchSummary(
                        file: summary,
                        hint: mismatch.hint,
                        expectedMD5: mismatch.expectedMD5,
                        catalogDestination: mismatch.catalogDestination
                    )
                )
            } else {
                unrecognized.append(summary)
            }
        }

        return LocalROMScanReport(
            scannedFirmwareFiles: scanBundle.index.files.count,
            matchedCatalogEntries: matchedCatalogEntries,
            skippedArchiveFiles: scanBundle.skippedArchives,
            validUnlistedFiles: validUnlisted,
            unrecognizedFiles: unrecognized,
            checksumMismatches: mismatches
        )
    }

    private struct MismatchHint {
        let hint: String
        let expectedMD5: String?
        let catalogDestination: String?
    }

    private static func mismatchHint(
        for file: LocalROMFile,
        entries: [ManifestEntry],
        checksums: ROMChecksumIndex
    ) -> MismatchHint? {
        for entry in entries {
            let catalogBasename = ((entry.destination as NSString).lastPathComponent).lowercased()
            guard catalogBasename == file.basename else { continue }

            if let expected = checksums.md5(for: entry.destination), file.md5 != expected {
                return MismatchHint(
                    hint: "Filename matches catalog entry but checksum differs",
                    expectedMD5: expected,
                    catalogDestination: entry.destination
                )
            }
        }

        if file.normalizedName.contains("bootstrap") {
            return versionFamilyMismatch(
                for: file,
                entries: entries.filter { $0.destination.hasPrefix("bootstrap/") },
                checksums: checksums,
                hint: "Looks like an Amiga 1000 bootstrap ROM"
            )
        }

        if let version = kickstartVersionHint(from: file.normalizedName) {
            let family = entries.filter {
                entryMatchesKickstartVersion($0, major: version.major, minor: version.minor)
            }
            return versionFamilyMismatch(
                for: file,
                entries: family,
                checksums: checksums,
                hint: "Looks like Kickstart v\(version.major).\(version.minor)"
            )
        }

        if let aliasMatch = aliasOverlapMismatch(for: file, entries: entries, checksums: checksums) {
            return aliasMatch
        }

        return nil
    }

    private static func versionFamilyMismatch(
        for file: LocalROMFile,
        entries: [ManifestEntry],
        checksums: ROMChecksumIndex,
        hint: String
    ) -> MismatchHint? {
        let expectedMD5s = Set(entries.compactMap { checksums.md5(for: $0.destination) })
        guard !expectedMD5s.isEmpty, !expectedMD5s.contains(file.md5) else { return nil }

        let closest = entries.first { entry in
            checksums.md5(for: entry.destination) != nil
        }

        return MismatchHint(
            hint: hint,
            expectedMD5: closest.flatMap { checksums.md5(for: $0.destination) },
            catalogDestination: closest?.destination
        )
    }

    private static func aliasOverlapMismatch(
        for file: LocalROMFile,
        entries: [ManifestEntry],
        checksums: ROMChecksumIndex
    ) -> MismatchHint? {
        for entry in entries {
            guard let aliasKeys = LocalROMMatcher.aliasKeys(for: entry) else { continue }

            let overlaps = aliasKeys.contains { key in
                let normalizedKey = LocalROMIndex.normalizeName(key)
                guard normalizedKey.count >= 4 else { return false }
                return file.normalizedName == normalizedKey || file.normalizedName.contains(normalizedKey)
            }
            guard overlaps else { continue }

            if let expected = checksums.md5(for: entry.destination), file.md5 != expected {
                return MismatchHint(
                    hint: "Filename resembles \(entryTitle(entry)) but checksum doesn't match catalog",
                    expectedMD5: expected,
                    catalogDestination: entry.destination
                )
            }
        }

        return nil
    }

    private static func entryTitle(_ entry: ManifestEntry) -> String {
        ROMPathParser.parse(manifest: entry).title
    }

    private static func entryMatchesKickstartVersion(_ entry: ManifestEntry, major: Int, minor: Int) -> Bool {
        let marker = "/v\(major)-\(minor)-"
        return entry.destination.hasPrefix("kickstart/") && entry.destination.contains(marker)
    }

    private static func kickstartVersionHint(from normalizedName: String) -> (major: Int, minor: Int)? {
        if let version = LocalROMMatcher.extractKickstartVersion(from: normalizedName) {
            return version
        }

        let patterns = [
            #"kick(\d)(\d)\b"#,
            #"kickstart(\d)(\d)\b"#
        ]

        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: normalizedName, range: NSRange(normalizedName.startIndex..., in: normalizedName)),
                  let majorRange = Range(match.range(at: 1), in: normalizedName),
                  let minorRange = Range(match.range(at: 2), in: normalizedName),
                  let major = Int(normalizedName[majorRange]),
                  let minor = Int(normalizedName[minorRange]) else {
                continue
            }
            return (major, minor)
        }

        return nil
    }
}