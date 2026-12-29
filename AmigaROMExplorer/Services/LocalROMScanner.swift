import CryptoKit
import Foundation

struct LocalROMFile: Sendable {
    let url: URL
    let basename: String
    let normalizedName: String
    let byteCount: Int
    let md5: String
    let modifiedAt: Date?
    let archiveEntryName: String?
    let alternateMD5s: [String]
    let binaryHint: String?
    let hasValidBinaryROM: Bool
    let isSplitChip: Bool

    init(
        url: URL,
        basename: String,
        normalizedName: String,
        byteCount: Int,
        md5: String,
        modifiedAt: Date?,
        archiveEntryName: String? = nil,
        alternateMD5s: [String] = [],
        binaryHint: String? = nil,
        hasValidBinaryROM: Bool = false,
        isSplitChip: Bool = false
    ) {
        self.url = url
        self.basename = basename
        self.normalizedName = normalizedName
        self.byteCount = byteCount
        self.md5 = md5
        self.modifiedAt = modifiedAt
        self.archiveEntryName = archiveEntryName
        self.alternateMD5s = alternateMD5s
        self.binaryHint = binaryHint
        self.hasValidBinaryROM = hasValidBinaryROM
        self.isSplitChip = isSplitChip
    }

    func updating(
        alternateMD5s: [String],
        binaryHint: String?,
        hasValidBinaryROM: Bool
    ) -> LocalROMFile {
        LocalROMFile(
            url: url,
            basename: basename,
            normalizedName: normalizedName,
            byteCount: byteCount,
            md5: md5,
            modifiedAt: modifiedAt,
            archiveEntryName: archiveEntryName,
            alternateMD5s: alternateMD5s,
            binaryHint: binaryHint,
            hasValidBinaryROM: hasValidBinaryROM,
            isSplitChip: isSplitChip
        )
    }
}

struct LocalROMIndex: Sendable {
    let files: [LocalROMFile]
    let byURL: [URL: LocalROMFile]
    let byBasename: [String: [LocalROMFile]]
    let byMD5: [String: [LocalROMFile]]
    let byNormalizedName: [String: [LocalROMFile]]

    static let firmwareExtensions: Set<String> = [
        "rom", "bin", "adf",
        "a500", "a600", "a1000", "a1200", "a2000", "a3000", "a4000", "a4000t",
        "cd32", "cdtv"
    ]

    static func build(root: URL) -> LocalROMIndex {
        LocalROMScanner.scanSinglePass(root: root).index
    }

    static var empty: LocalROMIndex {
        index(from: [])
    }

    static func index(from files: [LocalROMFile]) -> LocalROMIndex {
        var byURL: [URL: LocalROMFile] = [:]
        var byBasename: [String: [LocalROMFile]] = [:]
        var byMD5: [String: [LocalROMFile]] = [:]
        var byNormalizedName: [String: [LocalROMFile]] = [:]

        for file in files {
            byURL[file.url.standardizedFileURL] = file
            byBasename[file.basename, default: []].append(file)
            byMD5[file.md5, default: []].append(file)
            for alt in file.alternateMD5s where alt != file.md5 && !alt.isEmpty {
                byMD5[alt, default: []].append(file)
            }
            byNormalizedName[file.normalizedName, default: []].append(file)
        }

        return LocalROMIndex(
            files: files,
            byURL: byURL,
            byBasename: byBasename,
            byMD5: byMD5,
            byNormalizedName: byNormalizedName
        )
    }

    static func isFirmwareFile(_ url: URL) -> Bool {
        firmwareExtensions.contains(url.pathExtension.lowercased())
    }

    struct BinaryVariantAnalysis: Sendable {
        let alternateMD5s: [String]
        let binaryHint: String?
        let hasValidBinaryROM: Bool
        let isSplitChip: Bool
    }

    static func analyzeBinaryVariants(
        data: Data,
        fileName: String,
        romKeyData: Data? = nil
    ) -> BinaryVariantAnalysis {
        guard data.count <= 2_097_152 else {
            return BinaryVariantAnalysis(alternateMD5s: [], binaryHint: nil, hasValidBinaryROM: false, isSplitChip: false)
        }

        let inspection = ROMBinaryInspector.inspect(data: data, fileName: fileName, romKeyData: romKeyData)
        var altMD5s: [String] = []

        if inspection.encoding == .byteSwapped {
            let unswapped = ROMWorkshopEngine.byteSwap16(data)
            altMD5s.append(ROMBinaryInspector.md5Hex(unswapped))
        }

        if data.count == 524_288 && data.prefix(262_144) == data.suffix(262_144) {
            let half = Data(data.prefix(262_144))
            altMD5s.append(ROMBinaryInspector.md5Hex(half))
        }

        if case .cloantoEncrypted(let decrypted) = inspection.encoding, decrypted, let key = romKeyData,
           let plain = try? ROMWorkshopEngine.decryptCloanto(data, romKey: key) {
            altMD5s.append(ROMBinaryInspector.md5Hex(plain))
        }

        let sizeText = formatROMSize(data.count)
        let binaryHint: String?
        let hasValidBinaryROM: Bool
        var isSplitChip = false

        switch inspection.encoding {
        case .splitROM(let hint):
            isSplitChip = true
            hasValidBinaryROM = true
            binaryHint = "Split 16-bit chip (\(hint)) · \(sizeText) — pair with matching half or join in ROM Workshop"
        case .cloantoEncrypted(let decrypted) where !decrypted:
            hasValidBinaryROM = true
            binaryHint = "Cloanto encrypted ROM · \(sizeText) — place rom.key in this folder to verify"
        default:
            if let header = inspection.header, let checksum = inspection.checksum {
                if checksum.isValid {
                    hasValidBinaryROM = true
                    binaryHint = "Valid Kickstart \(header.versionString) (\(header.romSizeLabel) · Checksum OK) — variant not in reference catalog"
                } else {
                    hasValidBinaryROM = false
                    binaryHint = "Kickstart \(header.versionString) (\(header.romSizeLabel)) with invalid native checksum"
                }
            } else {
                hasValidBinaryROM = false
                binaryHint = nil
            }
        }

        return BinaryVariantAnalysis(
            alternateMD5s: Array(Set(altMD5s)).sorted(),
            binaryHint: binaryHint,
            hasValidBinaryROM: hasValidBinaryROM,
            isSplitChip: isSplitChip
        )
    }

    static func formatROMSize(_ bytes: Int) -> String {
        if bytes >= 1_048_576 && bytes % 1_048_576 == 0 {
            return "\(bytes / 1_048_576) MB"
        }
        if bytes >= 1024 {
            return "\(bytes / 1024) KB"
        }
        return "\(bytes) B"
    }

    static func inspect(_ url: URL) -> LocalROMFile? {
        let values = try? url.resourceValues(forKeys: [
            .isRegularFileKey,
            .isDirectoryKey,
            .fileSizeKey,
            .contentModificationDateKey
        ])
        if values?.isDirectory == true { return nil }
        if values?.isRegularFile == false { return nil }

        let fileSize = values?.fileSize ?? 0
        let basename = url.lastPathComponent.lowercased()
        let keyURL = url.deletingLastPathComponent().appendingPathComponent("rom.key")
        let romKeyData = (fileSize > 0 && fileSize <= 2_097_152) ? (try? Data(contentsOf: keyURL)) : nil

        if fileSize > 0, fileSize <= 2_097_152,
           let data = try? Data(contentsOf: url, options: [.mappedIfSafe]),
           !data.isEmpty {
            let md5 = ROMBinaryInspector.md5Hex(data)
            let analysis = analyzeBinaryVariants(data: data, fileName: url.lastPathComponent, romKeyData: romKeyData)
            return LocalROMFile(
                url: url,
                basename: basename,
                normalizedName: normalizeName(basename),
                byteCount: data.count,
                md5: md5,
                modifiedAt: values?.contentModificationDate,
                alternateMD5s: analysis.alternateMD5s,
                binaryHint: analysis.binaryHint,
                hasValidBinaryROM: analysis.hasValidBinaryROM,
                isSplitChip: analysis.isSplitChip
            )
        }

        guard let digest = streamMD5(url: url), digest.byteCount > 0 else { return nil }

        return LocalROMFile(
            url: url,
            basename: basename,
            normalizedName: normalizeName(basename),
            byteCount: values?.fileSize ?? digest.byteCount,
            md5: digest.md5,
            modifiedAt: values?.contentModificationDate
        )
    }

    private static func streamMD5(url: URL) -> (md5: String, byteCount: Int)? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        var hasher = Insecure.MD5()
        var totalBytes = 0
        let chunkSize = 64 * 1024

        while true {
            let chunk: Data?
            do {
                chunk = try handle.read(upToCount: chunkSize)
            } catch {
                return nil
            }
            guard let chunk, !chunk.isEmpty else { break }
            totalBytes += chunk.count
            hasher.update(data: chunk)
        }

        let md5 = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return (md5, totalBytes)
    }

    static func normalizeName(_ name: String) -> String {
        var normalized = name.lowercased()
        if let dot = normalized.lastIndex(of: ".") {
            normalized = String(normalized[..<dot])
        }

        normalized = normalized.replacingOccurrences(
            of: #"\[[^\]]*\]"#,
            with: "",
            options: .regularExpression
        )

        return normalized
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: ".", with: " ")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

enum LocalROMMatcher {
    static func match(
        entry: ManifestEntry,
        localRoot: URL,
        index: LocalROMIndex,
        checksums: ROMChecksumIndex
    ) -> URL? {
        matchFile(entry: entry, localRoots: [localRoot], index: index, checksums: checksums)?.url
    }

    static func matchFile(
        entry: ManifestEntry,
        localRoots: [URL],
        index: LocalROMIndex,
        checksums: ROMChecksumIndex
    ) -> LocalROMFile? {
        let expectedMD5 = checksums.md5(for: entry.destination)

        for localRoot in localRoots {
            let exact = localRoot.appendingPathComponent(entry.destination).standardizedFileURL
            if let exactFile = index.byURL[exact] ?? LocalROMIndex.inspect(exact) {
                if let expectedMD5, exactFile.md5 != expectedMD5 {
                    continue
                }
                return exactFile
            }
        }

        if let expectedMD5, let candidates = index.byMD5[expectedMD5], !candidates.isEmpty {
            return candidates.first(where: { $0.archiveEntryName == nil }) ?? candidates[0]
        }

        let destinationBasename = (entry.destination as NSString).lastPathComponent.lowercased()
        if let file = verifiedCandidate(index.byBasename[destinationBasename], expectedMD5: expectedMD5) {
            return file
        }

        let sourceBasename = ((entry.source as NSString).lastPathComponent as NSString)
            .deletingPathExtension
            .lowercased()
        if let file = verifiedCandidate(index.byBasename["\(sourceBasename).rom"], expectedMD5: expectedMD5) {
            return file
        }

        let normalizedSource = LocalROMIndex.normalizeName((entry.source as NSString).lastPathComponent)
        if let file = verifiedCandidate(index.byNormalizedName[normalizedSource], expectedMD5: expectedMD5) {
            return file
        }

        if let aliasKeys = aliasKeys(for: entry),
           let file = matchAliasKeys(aliasKeys, in: index, checksums: checksums, destination: entry.destination) {
            return file
        }

        return nil
    }

    private static func verifiedCandidate(
        _ candidates: [LocalROMFile]?,
        expectedMD5: String?
    ) -> LocalROMFile? {
        guard let candidates, candidates.count == 1 else { return nil }
        let candidate = candidates[0]
        if let expectedMD5, candidate.md5 != expectedMD5 { return nil }
        return candidate
    }

    static func aliasKeys(for entry: ManifestEntry) -> [String]? {
        let destination = entry.destination.lowercased()
        let source = entry.source.lowercased()
        let combined = "\(destination) \(source)"

        if combined.contains("bootstrap") {
            return ["kickstart bootstrap", "amiga 1000 rom bootstrap", "bootstrap"]
        }

        if combined.contains("boot-rom") || combined.contains("boot rom") {
            if combined.contains("rom0") { return ["rom0", "boot rom 0"] }
            if combined.contains("rom1") { return ["rom1", "boot rom 1"] }
        }

        guard combined.contains("kickstart") || destination.contains("/kickstart/") else {
            return nil
        }

        if let version = extractKickstartVersion(from: combined) {
            let compactMinor = version.minor < 10 ? "\(version.minor)" : String(version.minor)
            return [
                "kick\(version.major)\(compactMinor)",
                "kickstart\(version.major)\(compactMinor)",
                "kickstart\(version.major).\(version.minor)",
                "kickstart \(version.major).\(version.minor)",
                "kickstart v\(version.major).\(version.minor)",
                "kickstart v\(version.major) \(version.minor)",
                "kickstart\(version.major) \(version.minor)"
            ]
        }

        return nil
    }

    static func extractKickstartVersion(from text: String) -> (major: Int, minor: Int)? {
        if let match = text.range(of: #"v(\d+)[\-\.](\d+)"#, options: .regularExpression) {
            let token = String(text[match])
            let digits = token.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            if digits.count >= 2 { return (digits[0], digits[1]) }
        }

        if let match = text.range(of: #"kickstart[\-/]?v?(\d+)[\-\.](\d+)"#, options: .regularExpression) {
            let token = String(text[match])
            let digits = token.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            if digits.count >= 2 { return (digits[0], digits[1]) }
        }

        return nil
    }

    private static func matchAliasKeys(
        _ keys: [String],
        in index: LocalROMIndex,
        checksums: ROMChecksumIndex,
        destination: String
    ) -> LocalROMFile? {
        var seenURLs = Set<URL>()
        var candidates: [LocalROMFile] = []

        for key in keys {
            let normalizedKey = LocalROMIndex.normalizeName(key)
            guard normalizedKey.count >= 4 else { continue }
            for file in index.files where file.normalizedName == normalizedKey || file.normalizedName.contains(normalizedKey) {
                if seenURLs.insert(file.url.standardizedFileURL).inserted {
                    candidates.append(file)
                }
            }
        }

        guard !candidates.isEmpty else { return nil }

        if let md5 = checksums.md5(for: destination) {
            return candidates.first { $0.md5 == md5 }
        }

        if candidates.count == 1 { return candidates[0] }

        return nil
    }
}