import Foundation

struct MetadataDiffRow: Identifiable, Hashable, Sendable {
    let field: String
    let leftValue: String
    let rightValue: String

    var id: String { field }
    var isDifferent: Bool { leftValue != rightValue }
}

struct ResidentModuleDiff: Identifiable, Hashable, Sendable {
    enum Status: Hashable, Sendable {
        case added(version: String)
        case removed(version: String)
        case changed(from: String, to: String)
        case unchanged(version: String)
    }

    let name: String
    let status: Status

    var id: String { name }
}

struct ByteDiffRange: Identifiable, Hashable, Sendable {
    let startOffset: Int
    let length: Int

    var id: Int { startOffset }
    var rangeLabel: String {
        let end = startOffset + length - 1
        return String(format: "$%06X–$%06X (%d B)", startOffset, end, length)
    }
}

struct ByteDiffSummary: Hashable, Sendable {
    let leftByteCount: Int
    let rightByteCount: Int
    let differingBytes: Int
    let percentDifferent: Double
    let changedRanges: [ByteDiffRange]
    let truncatedRanges: Bool
}

struct ROMDiffReport: Sendable {
    let left: ROMCatalogItem
    let right: ROMCatalogItem
    let leftInspection: ROMBinaryInspection?
    let rightInspection: ROMBinaryInspection?
    let metadataDiffs: [MetadataDiffRow]
    let residentDiffs: [ResidentModuleDiff]
    let byteDiff: ByteDiffSummary?
}

enum ROMDiffEngine {
    static func compare(left: ROMCatalogItem, right: ROMCatalogItem) -> ROMDiffReport {
        let leftData = left.fileInfo?.loadData()
        let rightData = right.fileInfo?.loadData()

        let leftInspection = leftData.map { ROMBinaryInspector.inspect(data: $0, fileName: left.displayTitle) }
        let rightInspection = rightData.map { ROMBinaryInspector.inspect(data: $0, fileName: right.displayTitle) }

        let metadataDiffs = buildMetadataDiffs(
            left: left,
            right: right,
            leftInspection: leftInspection,
            rightInspection: rightInspection
        )
        let residentDiffs = buildResidentDiffs(left: leftInspection, right: rightInspection)
        let byteDiff = buildByteDiff(left: leftData, right: rightData)

        return ROMDiffReport(
            left: left,
            right: right,
            leftInspection: leftInspection,
            rightInspection: rightInspection,
            metadataDiffs: metadataDiffs,
            residentDiffs: residentDiffs,
            byteDiff: byteDiff
        )
    }

    private static func buildMetadataDiffs(
        left: ROMCatalogItem,
        right: ROMCatalogItem,
        leftInspection: ROMBinaryInspection?,
        rightInspection: ROMBinaryInspection?
    ) -> [MetadataDiffRow] {
        var rows: [MetadataDiffRow] = [
            MetadataDiffRow(field: "Category", leftValue: left.category.title, rightValue: right.category.title),
            MetadataDiffRow(field: "Version", leftValue: left.versionLabel.isEmpty ? "—" : left.versionLabel, rightValue: right.versionLabel.isEmpty ? "—" : right.versionLabel),
            MetadataDiffRow(field: "Variant", leftValue: left.humanizedVariant, rightValue: right.humanizedVariant),
            MetadataDiffRow(field: "Dump Quality", leftValue: left.parsed.dumpQuality.label, rightValue: right.parsed.dumpQuality.label),
            MetadataDiffRow(field: "Machines", leftValue: left.machines.map(\.name).joined(separator: ", "), rightValue: right.machines.map(\.name).joined(separator: ", ")),
            MetadataDiffRow(field: "Year", leftValue: left.parsed.year.map(String.init) ?? "—", rightValue: right.parsed.year.map(String.init) ?? "—"),
            MetadataDiffRow(field: "Publisher", leftValue: left.parsed.publisher ?? "—", rightValue: right.parsed.publisher ?? "—")
        ]

        if leftInspection != nil || rightInspection != nil {
            rows.append(MetadataDiffRow(
                field: "Size",
                leftValue: leftInspection.map { "\($0.byteCount) bytes" } ?? "Not on disk",
                rightValue: rightInspection.map { "\($0.byteCount) bytes" } ?? "Not on disk"
            ))
            rows.append(MetadataDiffRow(
                field: "Amiga Checksum",
                leftValue: leftInspection?.checksum.map { $0.isValid ? "Valid ($\($0.storedHex))" : "Invalid ($\($0.storedHex))" } ?? "—",
                rightValue: rightInspection?.checksum.map { $0.isValid ? "Valid ($\($0.storedHex))" : "Invalid ($\($0.storedHex))" } ?? "—"
            ))
            rows.append(MetadataDiffRow(
                field: "MD5",
                leftValue: leftInspection?.md5 ?? "—",
                rightValue: rightInspection?.md5 ?? "—"
            ))
            rows.append(MetadataDiffRow(
                field: "CRC32",
                leftValue: leftInspection?.crc32 ?? "—",
                rightValue: rightInspection?.crc32 ?? "—"
            ))
        }

        return rows
    }

    private static func buildResidentDiffs(
        left: ROMBinaryInspection?,
        right: ROMBinaryInspection?
    ) -> [ResidentModuleDiff] {
        guard let leftMods = left?.residents, let rightMods = right?.residents,
              (!leftMods.isEmpty || !rightMods.isEmpty) else {
            return []
        }

        let leftMap = Dictionary(leftMods.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let rightMap = Dictionary(rightMods.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let allNames = Set(leftMap.keys).union(rightMap.keys).sorted()

        return allNames.compactMap { name in
            switch (leftMap[name], rightMap[name]) {
            case (nil, let r?):
                return ResidentModuleDiff(name: name, status: .added(version: "v\(r.version)"))
            case (let l?, nil):
                return ResidentModuleDiff(name: name, status: .removed(version: "v\(l.version)"))
            case (let l?, let r?):
                if l.version != r.version || l.idString != r.idString {
                    return ResidentModuleDiff(name: name, status: .changed(from: "v\(l.version)", to: "v\(r.version)"))
                }
                return ResidentModuleDiff(name: name, status: .unchanged(version: "v\(l.version)"))
            case (nil, nil):
                return nil
            }
        }
    }

    static func buildByteDiff(left: Data?, right: Data?, maxRanges: Int = 64) -> ByteDiffSummary? {
        guard let left, let right else { return nil }
        let minLen = min(left.count, right.count)
        let maxLen = max(left.count, right.count)
        guard maxLen > 0 else { return nil }

        var differing = maxLen - minLen
        var ranges: [ByteDiffRange] = []
        var truncated = false
        var currentStart: Int?

        left.withUnsafeBytes { lRaw in
            right.withUnsafeBytes { rRaw in
                for i in 0..<minLen {
                    if lRaw[i] != rRaw[i] {
                        differing += 1
                        if currentStart == nil {
                            currentStart = i
                        }
                    } else if let start = currentStart {
                        if ranges.count < maxRanges {
                            ranges.append(ByteDiffRange(startOffset: start, length: i - start))
                        } else {
                            truncated = true
                        }
                        currentStart = nil
                    }
                }
            }
        }

        if let start = currentStart {
            if ranges.count < maxRanges {
                ranges.append(ByteDiffRange(startOffset: start, length: minLen - start))
            } else {
                truncated = true
            }
        }

        return ByteDiffSummary(
            leftByteCount: left.count,
            rightByteCount: right.count,
            differingBytes: differing,
            percentDifferent: Double(differing) / Double(maxLen) * 100.0,
            changedRanges: ranges,
            truncatedRanges: truncated
        )
    }
}
