import Foundation

enum ROMWorkshopError: LocalizedError {
    case invalidSize(String)
    case mismatchedPair(String)
    case notCloantoEncrypted
    case missingROMKey
    case invalidPatch(String)
    case checksumMismatch(String)
    case stringTooLong(actual: Int, max: Int)
    case nonASCIIString
    case invalidHex(String)
    case outOfBounds(String)

    var errorDescription: String? {
        switch self {
        case .invalidSize(let msg): msg
        case .mismatchedPair(let msg): msg
        case .notCloantoEncrypted: "This ROM does not start with the Cloanto AMIROMTYPE1 header."
        case .missingROMKey: "A valid rom.key file is required to decrypt a Cloanto ROM."
        case .invalidPatch(let msg): "Invalid patch: \(msg)"
        case .checksumMismatch(let msg): "Patch verification failed: \(msg)"
        case .stringTooLong(let actual, let max): "Replacement is \(actual) bytes; maximum allowed in-place is \(max) bytes."
        case .nonASCIIString: "In-place ROM strings must use plain ASCII characters."
        case .invalidHex(let msg): "Invalid hex bytes: \(msg)"
        case .outOfBounds(let msg): "Offset out of bounds: \(msg)"
        }
    }
}

struct ROMStringOccurrence: Identifiable, Hashable, Sendable {
    let offset: Int
    let value: String
    let maxByteLength: Int
    let isNullTerminated: Bool

    var id: Int { offset }
    var offsetHex: String { String(format: "$%06X", offset) }
}

enum ROMWorkshopEngine {
    private static let cloantoMagic = Data("AMIROMTYPE1".utf8)
    private static let ipsHeader = Data("PATCH".utf8)
    private static let ipsFooter = Data("EOF".utf8)
    private static let bpsHeader = Data("BPS1".utf8)
    private static let ipsEOFOffset = 0x454F46 // ASCII "EOF"

    // MARK: - Checksum Repair

    static func repairAmigaChecksum(_ data: Data) throws -> Data {
        guard data.count >= 0x20, data.count % 4 == 0 else {
            throw ROMWorkshopError.invalidSize("Amiga ROM checksums require a 4-byte-aligned image of at least 32 bytes.")
        }

        var result = data
        let checksumOffset = result.count - 0x18
        writeUInt32BE(&result, at: checksumOffset, 0)

        var sum: UInt32 = 0
        result.withUnsafeBytes { raw in
            for offset in stride(from: 0, to: result.count, by: 4) {
                let word = readUInt32BE(raw, at: offset)
                let (partial, overflow) = sum.addingReportingOverflow(word)
                sum = partial &+ (overflow ? 1 : 0)
            }
        }

        writeUInt32BE(&result, at: checksumOffset, ~sum)
        return result
    }

    // MARK: - EPROM Hardware Prep

    static func byteSwap16(_ data: Data) -> Data {
        ROMBinaryInspector.byteSwap16(data)
    }

    static func double256To512(_ data: Data) throws -> Data {
        guard data.count == 262_144 else {
            throw ROMWorkshopError.invalidSize("Doubling expects a 256 KB (262,144-byte) ROM image; got \(data.count) bytes.")
        }
        var out = Data(capacity: 524_288)
        out.append(data)
        out.append(data)
        return out
    }

    static func split32BitToHILO(_ data: Data) throws -> (hi: Data, lo: Data) {
        guard data.count >= 4, data.count % 4 == 0 else {
            throw ROMWorkshopError.invalidSize("HI/LO splitting requires a 4-byte-aligned 32-bit ROM image.")
        }
        let half = data.count / 2
        var hi = Data(count: half)
        var lo = Data(count: half)

        data.withUnsafeBytes { src in
            hi.withUnsafeMutableBytes { hDst in
                lo.withUnsafeMutableBytes { lDst in
                    guard let s = src.baseAddress?.assumingMemoryBound(to: UInt8.self),
                          let h = hDst.baseAddress?.assumingMemoryBound(to: UInt8.self),
                          let l = lDst.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                    let words = data.count / 4
                    for i in 0..<words {
                        let sIdx = i * 4
                        let dIdx = i * 2
                        h[dIdx] = s[sIdx]
                        h[dIdx + 1] = s[sIdx + 1]
                        l[dIdx] = s[sIdx + 2]
                        l[dIdx + 1] = s[sIdx + 3]
                    }
                }
            }
        }

        return (hi, lo)
    }

    static func joinHILO(hi: Data, lo: Data) throws -> Data {
        guard hi.count == lo.count else {
            throw ROMWorkshopError.mismatchedPair("HI (\(hi.count) B) and LO (\(lo.count) B) files must have identical sizes.")
        }
        guard hi.count >= 2, hi.count % 2 == 0 else {
            throw ROMWorkshopError.invalidSize("HI/LO chip files must have an even byte length.")
        }
        var out = Data(count: hi.count * 2)
        hi.withUnsafeBytes { hSrc in
            lo.withUnsafeBytes { lSrc in
                out.withUnsafeMutableBytes { dst in
                    guard let h = hSrc.baseAddress?.assumingMemoryBound(to: UInt8.self),
                          let l = lSrc.baseAddress?.assumingMemoryBound(to: UInt8.self),
                          let d = dst.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                    let pairs = hi.count / 2
                    for i in 0..<pairs {
                        let sIdx = i * 2
                        let dIdx = i * 4
                        d[dIdx] = h[sIdx]
                        d[dIdx + 1] = h[sIdx + 1]
                        d[dIdx + 2] = l[sIdx]
                        d[dIdx + 3] = l[sIdx + 1]
                    }
                }
            }
        }
        return out
    }

    static func decryptCloanto(_ data: Data, romKey: Data) throws -> Data {
        guard !romKey.isEmpty else {
            throw ROMWorkshopError.missingROMKey
        }
        guard data.count > cloantoMagic.count, data.prefix(cloantoMagic.count) == cloantoMagic else {
            throw ROMWorkshopError.notCloantoEncrypted
        }
        let payload = data.dropFirst(cloantoMagic.count)
        let keyBytes = Array(romKey)
        let keyLen = keyBytes.count
        var out = Data(count: payload.count)
        var i = 0
        out.withUnsafeMutableBytes { dst in
            guard let d = dst.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            for byte in payload {
                d[i] = byte ^ keyBytes[i % keyLen]
                i += 1
            }
        }
        return out
    }

    // MARK: - IPS Patcher & Creator

    static func applyIPS(patch: Data, to source: Data) throws -> Data {
        guard patch.count >= 8, patch.prefix(5) == ipsHeader else {
            throw ROMWorkshopError.invalidPatch("Missing PATCH header.")
        }

        var output = source
        var cursor = 5

        while cursor + 3 <= patch.count {
            if patch.subdata(in: cursor..<(cursor + 3)) == ipsFooter {
                cursor += 3
                if cursor + 3 == patch.count {
                    let truncateSize = readUInt24BE(patch, at: cursor)
                    if truncateSize < output.count {
                        output = output.prefix(truncateSize)
                    }
                }
                return output
            }

            let offset = readUInt24BE(patch, at: cursor)
            cursor += 3
            guard cursor + 2 <= patch.count else {
                throw ROMWorkshopError.invalidPatch("Unexpected end of file reading record length.")
            }
            let length = (Int(patch[cursor]) << 8) | Int(patch[cursor + 1])
            cursor += 2

            if length == 0 {
                // RLE record
                guard cursor + 3 <= patch.count else {
                    throw ROMWorkshopError.invalidPatch("Truncated RLE record.")
                }
                let rleCount = (Int(patch[cursor]) << 8) | Int(patch[cursor + 1])
                let fillByte = patch[cursor + 2]
                cursor += 3
                let endOffset = offset + rleCount
                if endOffset > output.count {
                    output.append(Data(count: endOffset - output.count))
                }
                for i in offset..<endOffset {
                    output[i] = fillByte
                }
            } else {
                guard cursor + length <= patch.count else {
                    throw ROMWorkshopError.invalidPatch("Truncated data record.")
                }
                let endOffset = offset + length
                if endOffset > output.count {
                    output.append(Data(count: endOffset - output.count))
                }
                output.replaceSubrange(offset..<endOffset, with: patch.subdata(in: cursor..<(cursor + length)))
                cursor += length
            }
        }

        throw ROMWorkshopError.invalidPatch("Missing EOF trailer.")
    }

    static func createIPS(from original: Data, to modified: Data) throws -> Data {
        guard original.count <= 0xFF_FFFF, modified.count <= 0xFF_FFFF else {
            throw ROMWorkshopError.invalidSize("IPS patches support files up to 16 MB.")
        }

        var patch = Data(ipsHeader)
        let maxLen = max(original.count, modified.count)
        var i = 0

        while i < maxLen {
            let origByte: UInt8? = i < original.count ? original[i] : nil
            let modByte: UInt8? = i < modified.count ? modified[i] : nil

            if origByte == modByte || modByte == nil {
                i += 1
                continue
            }

            var start = i
            // Avoid colliding with ASCII "EOF" (0x454F46) offset sentinel
            if start == ipsEOFOffset, start > 0 {
                start -= 1
            }

            var end = i + 1
            while end < modified.count && (end - start) < 0xFFFF {
                let ob: UInt8? = end < original.count ? original[end] : nil
                if ob == modified[end] { break }
                end += 1
            }

            let count = end - start
            appendUInt24BE(&patch, start)
            patch.append(UInt8((count >> 8) & 0xFF))
            patch.append(UInt8(count & 0xFF))
            patch.append(modified.subdata(in: start..<end))
            i = end
        }

        patch.append(ipsFooter)
        if modified.count < original.count {
            appendUInt24BE(&patch, modified.count)
        }
        return patch
    }

    // MARK: - BPS v1 Patch Applier

    static func applyBPS(patch: Data, to source: Data) throws -> Data {
        guard patch.count >= 19, patch.prefix(4) == bpsHeader else {
            throw ROMWorkshopError.invalidPatch("Missing BPS1 header.")
        }

        let contentEnd = patch.count - 12
        let expectedSourceCRC = readUInt32LE(patch, at: contentEnd)
        let expectedTargetCRC = readUInt32LE(patch, at: contentEnd + 4)
        let expectedPatchCRC = readUInt32LE(patch, at: contentEnd + 8)

        let actualPatchCRC = ROMBinaryInspector.crc32(patch.subdata(in: 0..<(patch.count - 4)))
        guard actualPatchCRC == expectedPatchCRC else {
            throw ROMWorkshopError.checksumMismatch("BPS patch file CRC32 does not match footer.")
        }

        let actualSourceCRC = ROMBinaryInspector.crc32(source)
        guard actualSourceCRC == expectedSourceCRC else {
            throw ROMWorkshopError.checksumMismatch("Source ROM CRC32 does not match BPS expected source checksum.")
        }

        var cursor = 4
        func decodeVarInt() throws -> Int {
            var data = 0
            var shift = 1
            while true {
                guard cursor < contentEnd else {
                    throw ROMWorkshopError.invalidPatch("Truncated BPS variable-length integer.")
                }
                let x = Int(patch[cursor])
                cursor += 1
                data += (x & 0x7F) * shift
                if (x & 0x80) != 0 { break }
                shift <<= 7
                data += shift
            }
            return data
        }

        _ = try decodeVarInt() // sourceSize
        let targetSize = try decodeVarInt()
        let metadataSize = try decodeVarInt()
        cursor += metadataSize
        guard cursor <= contentEnd else {
            throw ROMWorkshopError.invalidPatch("Invalid BPS metadata size.")
        }

        var target = Data(count: targetSize)
        var outputOffset = 0
        var sourceRelativeOffset = 0
        var targetRelativeOffset = 0

        while cursor < contentEnd {
            let cmd = try decodeVarInt()
            let action = cmd & 3
            let length = (cmd >> 2) + 1

            guard outputOffset + length <= targetSize else {
                throw ROMWorkshopError.invalidPatch("BPS target write exceeds declared target size.")
            }

            switch action {
            case 0: // SourceRead
                guard outputOffset + length <= source.count else {
                    throw ROMWorkshopError.invalidPatch("BPS SourceRead exceeds source size.")
                }
                for i in 0..<length {
                    target[outputOffset + i] = source[outputOffset + i]
                }
                outputOffset += length

            case 1: // TargetRead
                guard cursor + length <= contentEnd else {
                    throw ROMWorkshopError.invalidPatch("BPS TargetRead exceeds patch bounds.")
                }
                for i in 0..<length {
                    target[outputOffset + i] = patch[cursor + i]
                }
                cursor += length
                outputOffset += length

            case 2: // SourceCopy
                let rel = try decodeVarInt()
                let delta = (rel & 1) != 0 ? -(rel >> 1) : (rel >> 1)
                sourceRelativeOffset += delta
                guard sourceRelativeOffset >= 0, sourceRelativeOffset + length <= source.count else {
                    throw ROMWorkshopError.invalidPatch("BPS SourceCopy out of bounds.")
                }
                for i in 0..<length {
                    target[outputOffset + i] = source[sourceRelativeOffset + i]
                }
                sourceRelativeOffset += length
                outputOffset += length

            case 3: // TargetCopy
                let rel = try decodeVarInt()
                let delta = (rel & 1) != 0 ? -(rel >> 1) : (rel >> 1)
                targetRelativeOffset += delta
                guard targetRelativeOffset >= 0 else {
                    throw ROMWorkshopError.invalidPatch("BPS TargetCopy negative offset.")
                }
                for i in 0..<length {
                    target[outputOffset + i] = target[targetRelativeOffset + i]
                }
                targetRelativeOffset += length
                outputOffset += length

            default:
                throw ROMWorkshopError.invalidPatch("Unknown BPS action.")
            }
        }

        let actualTargetCRC = ROMBinaryInspector.crc32(target)
        guard actualTargetCRC == expectedTargetCRC else {
            throw ROMWorkshopError.checksumMismatch("Patched output CRC32 does not match BPS expected target checksum.")
        }

        return target
    }

    // MARK: - Bounded In-Place String & Hex Editor

    static func searchStrings(in data: Data, query: String, minLength: Int = 4, limit: Int = 200) -> [ROMStringOccurrence] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var results: [ROMStringOccurrence] = []

        data.withUnsafeBytes { raw in
            var i = 0
            while i < raw.count && results.count < limit {
                if isPrintableASCII(raw[i]) {
                    let start = i
                    while i < raw.count && isPrintableASCII(raw[i]) {
                        i += 1
                    }
                    let length = i - start
                    if length >= minLength && length <= 256 {
                        let bytes = UnsafeRawBufferPointer(rebasing: raw[start..<i])
                        if let str = String(bytes: bytes, encoding: .ascii) {
                            if needle.isEmpty || str.lowercased().contains(needle) {
                                let isNull = (i < raw.count && raw[i] == 0)
                                results.append(
                                    ROMStringOccurrence(
                                        offset: start,
                                        value: str,
                                        maxByteLength: length,
                                        isNullTerminated: isNull
                                    )
                                )
                            }
                        }
                    }
                }
                i += 1
            }
        }

        return results
    }

    static func replaceString(
        in data: Data,
        at offset: Int,
        maxByteLength: Int,
        with replacement: String,
        padWithNull: Bool = true
    ) throws -> Data {
        guard offset >= 0, maxByteLength > 0, offset + maxByteLength <= data.count else {
            throw ROMWorkshopError.outOfBounds("String range \(offset)..<\(offset + maxByteLength) exceeds ROM size.")
        }
        guard let asciiData = replacement.data(using: .ascii) else {
            throw ROMWorkshopError.nonASCIIString
        }
        guard asciiData.count <= maxByteLength else {
            throw ROMWorkshopError.stringTooLong(actual: asciiData.count, max: maxByteLength)
        }

        var output = data
        let padByte: UInt8 = padWithNull ? 0x00 : 0x20
        for idx in 0..<maxByteLength {
            output[offset + idx] = idx < asciiData.count ? asciiData[idx] : padByte
        }
        return output
    }

    static func parseHexBytes(_ hexString: String) throws -> [UInt8] {
        let cleaned = hexString
            .replacingOccurrences(of: "0x", with: "")
            .replacingOccurrences(of: "0X", with: "")
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: ",", with: " ")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined()

        guard !cleaned.isEmpty else {
            throw ROMWorkshopError.invalidHex("Enter at least one byte.")
        }
        guard cleaned.count % 2 == 0 else {
            throw ROMWorkshopError.invalidHex("Hex string must contain an even number of digits.")
        }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(cleaned.count / 2)
        var idx = cleaned.startIndex
        while idx < cleaned.endIndex {
            let next = cleaned.index(idx, offsetBy: 2)
            guard let byte = UInt8(cleaned[idx..<next], radix: 16) else {
                throw ROMWorkshopError.invalidHex("Invalid byte '\(cleaned[idx..<next])'.")
            }
            bytes.append(byte)
            idx = next
        }
        return bytes
    }

    static func writeHexBytes(in data: Data, at offset: Int, hexString: String) throws -> Data {
        let bytes = try parseHexBytes(hexString)
        guard offset >= 0, offset + bytes.count <= data.count else {
            throw ROMWorkshopError.outOfBounds("Write of \(bytes.count) bytes at $\(String(format: "%X", offset)) exceeds ROM size (\(data.count)).")
        }
        var output = data
        output.replaceSubrange(offset..<(offset + bytes.count), with: bytes)
        return output
    }

    // MARK: - Helpers

    @inline(__always)
    private static func isPrintableASCII(_ byte: UInt8) -> Bool {
        byte >= 0x20 && byte <= 0x7E
    }

    @inline(__always)
    private static func readUInt24BE(_ data: Data, at offset: Int) -> Int {
        (Int(data[offset]) << 16) | (Int(data[offset + 1]) << 8) | Int(data[offset + 2])
    }

    private static func appendUInt24BE(_ data: inout Data, _ value: Int) {
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8(value & 0xFF))
    }

    @inline(__always)
    private static func readUInt32BE(_ raw: UnsafeRawBufferPointer, at offset: Int) -> UInt32 {
        (UInt32(raw[offset]) << 24)
            | (UInt32(raw[offset + 1]) << 16)
            | (UInt32(raw[offset + 2]) << 8)
            | UInt32(raw[offset + 3])
    }

    @inline(__always)
    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private static func writeUInt32BE(_ data: inout Data, at offset: Int, _ value: UInt32) {
        data[offset] = UInt8((value >> 24) & 0xFF)
        data[offset + 1] = UInt8((value >> 16) & 0xFF)
        data[offset + 2] = UInt8((value >> 8) & 0xFF)
        data[offset + 3] = UInt8(value & 0xFF)
    }
}
