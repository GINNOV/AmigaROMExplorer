import Foundation

enum HunkRelocationError: LocalizedError {
    case notAmigaHunk
    case truncatedData(String)
    case unsupportedHunkType(UInt32)
    case invalidRelocation(String)

    var errorDescription: String? {
        switch self {
        case .notAmigaHunk: "File is not an AmigaDOS LoadSeg hunk executable/library (missing HUNK_HEADER $000003F3)."
        case .truncatedData(let msg): "Truncated Amiga hunk file: \(msg)"
        case .unsupportedHunkType(let type): "Unsupported hunk type $\(String(format: "%08X", type))."
        case .invalidRelocation(let msg): "Invalid relocation entry: \(msg)"
        }
    }
}

struct RelocatedModuleResult: Sendable {
    let data: Data
    let relocationCount: Int
    let segmentCount: Int
    let baseAddress: UInt32
    let residents: [ROMResidentModule]
}

enum AmigaHunkRelocator {
    private static let hunkHeader: UInt32 = 0x0000_03F3
    private static let hunkName: UInt32 = 0x0000_03E8
    private static let hunkCode: UInt32 = 0x0000_03E9
    private static let hunkData: UInt32 = 0x0000_03EA
    private static let hunkBSS: UInt32 = 0x0000_03EB
    private static let hunkReloc32: UInt32 = 0x0000_03EC
    private static let hunkSymbol: UInt32 = 0x0000_03F0
    private static let hunkDebug: UInt32 = 0x0000_03F1
    private static let hunkEnd: UInt32 = 0x0000_03F2
    private static let hunkReloc32Short: UInt32 = 0x0000_03FC

    private struct RelocEntry {
        let sourceSegment: Int
        let targetSegment: Int
        let offset: Int
    }

    static func isHunkFile(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        return data.withUnsafeBytes { readUInt32BE($0, at: 0) == hunkHeader }
    }

    static func relocate(hunkData: Data, toBaseAddress romAddress: UInt32) throws -> RelocatedModuleResult {
        guard hunkData.count >= 20 else {
            throw HunkRelocationError.notAmigaHunk
        }

        var cursor = 0
        func readLong(_ context: String) throws -> UInt32 {
            guard cursor + 4 <= hunkData.count else {
                throw HunkRelocationError.truncatedData(context)
            }
            let value = hunkData.withUnsafeBytes { readUInt32BE($0, at: cursor) }
            cursor += 4
            return value
        }

        func readShort(_ context: String) throws -> UInt16 {
            guard cursor + 2 <= hunkData.count else {
                throw HunkRelocationError.truncatedData(context)
            }
            let value = (UInt16(hunkData[cursor]) << 8) | UInt16(hunkData[cursor + 1])
            cursor += 2
            return value
        }

        let magic = try readLong("magic")
        guard magic == hunkHeader else {
            throw HunkRelocationError.notAmigaHunk
        }

        // Skip optional resident library names
        while true {
            let nameLongs = Int(try readLong("resident library name length"))
            if nameLongs == 0 { break }
            let byteCount = nameLongs * 4
            guard cursor + byteCount <= hunkData.count else {
                throw HunkRelocationError.truncatedData("resident library name")
            }
            cursor += byteCount
        }

        let _ = Int(try readLong("table size"))
        let firstHunk = Int(try readLong("first hunk"))
        let lastHunk = Int(try readLong("last hunk"))
        guard lastHunk >= firstHunk else {
            throw HunkRelocationError.truncatedData("invalid hunk range")
        }
        let segmentCount = (lastHunk - firstHunk) + 1
        var declaredSizes: [Int] = []
        declaredSizes.reserveCapacity(segmentCount)
        for i in 0..<segmentCount {
            let rawSize = try readLong("hunk size \(i)")
            let longs = Int(rawSize & 0x3FFF_FFFF)
            declaredSizes.append(longs * 4)
        }

        var segments: [Data] = Array(repeating: Data(), count: segmentCount)
        var relocs: [RelocEntry] = []
        var currentHunk = 0

        while cursor < hunkData.count && currentHunk < segmentCount {
            let rawType = try readLong("hunk type")
            let type = rawType & 0x3FFF_FFFF

            switch type {
            case Self.hunkCode, Self.hunkData:
                let longs = Int(try readLong("segment length"))
                let byteLen = longs * 4
                guard cursor + byteLen <= hunkData.count else {
                    throw HunkRelocationError.truncatedData("segment payload")
                }
                var seg = hunkData.subdata(in: cursor..<(cursor + byteLen))
                cursor += byteLen
                let targetSize = max(seg.count, declaredSizes[currentHunk])
                if targetSize > seg.count {
                    seg.append(Data(count: targetSize - seg.count))
                }
                segments[currentHunk] = seg

            case hunkBSS:
                let longs = Int(try readLong("BSS length"))
                let byteLen = max(longs * 4, declaredSizes[currentHunk])
                segments[currentHunk] = Data(count: byteLen)

            case hunkReloc32:
                while true {
                    let count = Int(try readLong("reloc32 count"))
                    if count == 0 { break }
                    let targetSeg = Int(try readLong("reloc32 target segment"))
                    guard targetSeg >= 0, targetSeg < segmentCount else {
                        throw HunkRelocationError.invalidRelocation("Target segment \(targetSeg) out of range.")
                    }
                    for _ in 0..<count {
                        let relOffset = Int(try readLong("reloc32 offset"))
                        relocs.append(RelocEntry(sourceSegment: currentHunk, targetSegment: targetSeg, offset: relOffset))
                    }
                }

            case hunkReloc32Short:
                while true {
                    let count = Int(try readShort("reloc32short count"))
                    if count == 0 { break }
                    let targetSeg = Int(try readShort("reloc32short target segment"))
                    guard targetSeg >= 0, targetSeg < segmentCount else {
                        throw HunkRelocationError.invalidRelocation("Short target segment \(targetSeg) out of range.")
                    }
                    for _ in 0..<count {
                        let relOffset = Int(try readShort("reloc32short offset"))
                        relocs.append(RelocEntry(sourceSegment: currentHunk, targetSegment: targetSeg, offset: relOffset))
                    }
                }
                // Pad to 4-byte boundary
                if (cursor % 4) != 0 {
                    cursor += (4 - (cursor % 4))
                }

            case hunkSymbol:
                while true {
                    let symLongs = Int(try readLong("symbol name length"))
                    if symLongs == 0 { break }
                    let skipBytes = symLongs * 4 + 4
                    guard cursor + skipBytes <= hunkData.count else {
                        throw HunkRelocationError.truncatedData("symbol table")
                    }
                    cursor += skipBytes
                }

            case hunkDebug:
                let dbgLongs = Int(try readLong("debug length"))
                let skipBytes = dbgLongs * 4
                guard cursor + skipBytes <= hunkData.count else {
                    throw HunkRelocationError.truncatedData("debug hunk")
                }
                cursor += skipBytes

            case hunkName:
                let nameLongs = Int(try readLong("hunk name length"))
                let skipBytes = nameLongs * 4
                guard cursor + skipBytes <= hunkData.count else {
                    throw HunkRelocationError.truncatedData("hunk name")
                }
                cursor += skipBytes

            case hunkEnd:
                currentHunk += 1

            default:
                throw HunkRelocationError.unsupportedHunkType(type)
            }
        }

        // Lay out segments sequentially (4-byte aligned)
        var segmentOffsets: [Int] = []
        var combined = Data()
        for seg in segments {
            segmentOffsets.append(combined.count)
            combined.append(seg)
            let rem = combined.count % 4
            if rem != 0 {
                combined.append(Data(count: 4 - rem))
            }
        }

        // Apply relocations
        for entry in relocs {
            let patchOffset = segmentOffsets[entry.sourceSegment] + entry.offset
            guard patchOffset >= 0, patchOffset + 4 <= combined.count else {
                throw HunkRelocationError.invalidRelocation("Relocation offset $\(String(format: "%X", patchOffset)) exceeds segment bounds.")
            }
            let currentVal = combined.withUnsafeBytes { readUInt32BE($0, at: patchOffset) }
            let targetBase = romAddress &+ UInt32(segmentOffsets[entry.targetSegment])
            let relocatedVal = currentVal &+ targetBase
            writeUInt32BE(&combined, at: patchOffset, relocatedVal)
        }

        let residents = findResidents(in: combined, baseAddress: romAddress)
        return RelocatedModuleResult(
            data: combined,
            relocationCount: relocs.count,
            segmentCount: segmentCount,
            baseAddress: romAddress,
            residents: residents
        )
    }

    private static func findResidents(in data: Data, baseAddress: UInt32) -> [ROMResidentModule] {
        guard data.count >= 26 else { return [] }
        var modules: [ROMResidentModule] = []
        let limit = data.count - 26
        let endAddr = baseAddress &+ UInt32(data.count)

        data.withUnsafeBytes { raw in
            var offset = 0
            while offset <= limit {
                let word = (UInt16(raw[offset]) << 8) | UInt16(raw[offset + 1])
                if word == 0x4AFC {
                    let matchTag = readUInt32BE(raw, at: offset + 2)
                    let expected = baseAddress &+ UInt32(offset)
                    let endSkip = readUInt32BE(raw, at: offset + 6)
                    if matchTag == expected && endSkip > matchTag && endSkip <= endAddr {
                        let flags = raw[offset + 10]
                        let version = raw[offset + 11]
                        let typeRaw = raw[offset + 12]
                        let priority = Int8(bitPattern: raw[offset + 13])
                        let namePtr = readUInt32BE(raw, at: offset + 14)
                        let idPtr = readUInt32BE(raw, at: offset + 18)
                        if let name = readASCII(raw, ptr: namePtr, base: baseAddress, end: endAddr),
                           let idString = readASCII(raw, ptr: idPtr, base: baseAddress, end: endAddr, allowNewlines: true) {
                            modules.append(
                                ROMResidentModule(
                                    offset: offset,
                                    address: matchTag,
                                    flags: flags,
                                    version: version,
                                    type: ROMResidentModule.ResidentType(rawType: typeRaw),
                                    priority: priority,
                                    name: name,
                                    idString: idString.trimmingCharacters(in: .whitespacesAndNewlines)
                                )
                            )
                            offset += 26
                            continue
                        }
                    }
                }
                offset += 2
            }
        }
        return modules
    }

    private static func readASCII(
        _ raw: UnsafeRawBufferPointer,
        ptr: UInt32,
        base: UInt32,
        end: UInt32,
        allowNewlines: Bool = false
    ) -> String? {
        guard ptr >= base, ptr < end else { return nil }
        let start = Int(ptr - base)
        let maxLen = min(128, raw.count - start)
        guard maxLen >= 1 else { return nil }
        var bytes: [UInt8] = []
        for i in 0..<maxLen {
            let b = raw[start + i]
            if b == 0 { break }
            let ok = (b >= 0x20 && b <= 0x7E) || (allowNewlines && (b == 0x0A || b == 0x0D || b == 0x09))
            guard ok else { return nil }
            bytes.append(b)
        }
        guard !bytes.isEmpty else { return nil }
        return String(bytes: bytes, encoding: .ascii)
    }

    @inline(__always)
    private static func readUInt32BE(_ raw: UnsafeRawBufferPointer, at offset: Int) -> UInt32 {
        (UInt32(raw[offset]) << 24)
            | (UInt32(raw[offset + 1]) << 16)
            | (UInt32(raw[offset + 2]) << 8)
            | UInt32(raw[offset + 3])
    }

    private static func writeUInt32BE(_ data: inout Data, at offset: Int, _ value: UInt32) {
        data[offset] = UInt8((value >> 24) & 0xFF)
        data[offset + 1] = UInt8((value >> 16) & 0xFF)
        data[offset + 2] = UInt8((value >> 8) & 0xFF)
        data[offset + 3] = UInt8(value & 0xFF)
    }
}
