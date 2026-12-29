import CryptoKit
import Foundation

enum ROMEncoding: Hashable, Codable, Sendable {
    case standard
    case byteSwapped
    case cloantoEncrypted(decrypted: Bool)
    case splitROM(hint: String)
    case unknown

    var label: String {
        switch self {
        case .standard: "Standard (Big-Endian)"
        case .byteSwapped: "Byte-Swapped (16-bit)"
        case .cloantoEncrypted(let decrypted):
            decrypted ? "Cloanto Encrypted (Decrypted)" : "Cloanto Encrypted (Needs rom.key)"
        case .splitROM(let hint): "Split ROM (\(hint))"
        case .unknown: "Raw Binary"
        }
    }
}

struct KickstartHeader: Hashable, Codable, Sendable {
    let magic: UInt16
    let romSizeLabel: String
    let romVersion: UInt16
    let romRevision: UInt16
    let execVersion: UInt16
    let execRevision: UInt16
    let initialPC: UInt32

    var versionString: String {
        "v\(romVersion).\(romRevision)"
    }
}

struct AmigaROMChecksum: Hashable, Codable, Sendable {
    let stored: UInt32
    let computed: UInt32
    let isValid: Bool

    var storedHex: String { String(format: "%08x", stored) }
    var computedHex: String { String(format: "%08x", computed) }
}

struct ROMResidentModule: Identifiable, Hashable, Codable, Sendable {
    enum ResidentType: Hashable, Codable, Sendable {
        case task
        case device
        case resource
        case library
        case unknown(UInt8)

        init(rawType: UInt8) {
            switch rawType {
            case 1: self = .task
            case 3: self = .device
            case 8: self = .resource
            case 9: self = .library
            default: self = .unknown(rawType)
            }
        }

        var label: String {
            switch self {
            case .task: "Task"
            case .device: "Device"
            case .resource: "Resource"
            case .library: "Library"
            case .unknown(let raw): "Type \(raw)"
            }
        }
    }

    let offset: Int
    let address: UInt32
    let flags: UInt8
    let version: UInt8
    let type: ResidentType
    let priority: Int8
    let name: String
    let idString: String

    var id: String { "\(offset)-\(name)" }
    var addressHex: String { String(format: "$%06X", address) }
}

struct ROMBinaryInspection: Hashable, Codable, Sendable {
    let fileName: String
    let byteCount: Int
    let md5: String
    let sha1: String
    let crc32: String
    let encoding: ROMEncoding
    let header: KickstartHeader?
    let checksum: AmigaROMChecksum?
    let residents: [ROMResidentModule]

    var isAmigaROM: Bool {
        header != nil || !residents.isEmpty || checksum?.isValid == true
    }

    var detectedSummary: String {
        if case .cloantoEncrypted(false) = encoding {
            return "Encrypted Cloanto ROM — place rom.key beside the file to inspect contents."
        }
        var parts: [String] = []
        if let header {
            parts.append("Kickstart \(header.versionString) (\(header.romSizeLabel))")
        } else if case .splitROM(let hint) = encoding {
            parts.append("Split ROM chip image (\(hint))")
        }
        if let checksum {
            parts.append(checksum.isValid ? "Checksum valid" : "Checksum invalid")
        }
        if !residents.isEmpty {
            parts.append("\(residents.count) resident module\(residents.count == 1 ? "" : "s")")
        }
        if encoding == .byteSwapped {
            parts.append("Byte-swapped")
        }
        return parts.isEmpty ? "No Kickstart header or Resident table detected" : parts.joined(separator: " · ")
    }

    var promptContextSummary: String {
        var lines: [String] = [
            "Binary encoding: \(encoding.label)",
            "Size: \(byteCount) bytes",
            "MD5: \(md5)",
            "SHA-1: \(sha1)",
            "CRC32: \(crc32)"
        ]
        if let header {
            lines.append("Header: magic=$\(String(format: "%04X", header.magic)), ROM \(header.versionString), Exec v\(header.execVersion).\(header.execRevision), PC=$\(String(format: "%08X", header.initialPC))")
        }
        if let checksum {
            lines.append("Amiga checksum: \(checksum.isValid ? "valid" : "INVALID") (stored=$\(checksum.storedHex), sum=$\(checksum.computedHex))")
        }
        if !residents.isEmpty {
            let sample = residents.prefix(24).map { "\($0.name) v\($0.version) (\($0.type.label))" }.joined(separator: ", ")
            lines.append("Resident modules (\(residents.count)): \(sample)")
        }
        return lines.joined(separator: "\n")
    }
}

enum ROMBinaryInspector {
    private static let cloantoHeader = Data("AMIROMTYPE1".utf8)
    private static let crc32Table: [UInt32] = (0..<256).map { index in
        var c = UInt32(index)
        for _ in 0..<8 {
            c = (c & 1) != 0 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1)
        }
        return c
    }

    static func inspect(url: URL, romKeyData: Data? = nil, maxBytes: Int = 16 * 1024 * 1024) throws -> ROMBinaryInspection {
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile != false else {
            throw CocoaError(.fileReadUnknown)
        }
        if let size = values.fileSize, size > maxBytes {
            throw CocoaError(.fileReadTooLarge)
        }
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        guard data.count <= maxBytes else {
            throw CocoaError(.fileReadTooLarge)
        }
        let keyData = romKeyData ?? findROMKey(near: url)
        return inspect(data: data, fileName: url.lastPathComponent, romKeyData: keyData)
    }

    static func inspect(data: Data, fileName: String = "", romKeyData: Data? = nil) -> ROMBinaryInspection {
        let md5 = md5Hex(data)
        let sha1 = sha1Hex(data)
        let crc = String(format: "%08x", crc32(data))

        var workingData = data
        var encoding: ROMEncoding = .standard

        // 1. Cloanto AMIROMTYPE1 encrypted ROM detection
        if data.count > cloantoHeader.count,
           data.prefix(cloantoHeader.count) == cloantoHeader {
            if let key = romKeyData, !key.isEmpty {
                let payload = data.dropFirst(cloantoHeader.count)
                workingData = xorDecrypt(payload: payload, key: key)
                encoding = .cloantoEncrypted(decrypted: true)
            } else {
                return ROMBinaryInspection(
                    fileName: fileName,
                    byteCount: data.count,
                    md5: md5,
                    sha1: sha1,
                    crc32: crc,
                    encoding: .cloantoEncrypted(decrypted: false),
                    header: nil,
                    checksum: nil,
                    residents: []
                )
            }
        }

        // 2. Parse as standard big-endian
        var header = parseHeader(workingData)
        var residents = scanResidents(workingData)

        // 3. Detect 16-bit byte-swapped EPROM dumps
        if workingData.count >= 256, workingData.count % 2 == 0 {
            let b0 = workingData[workingData.startIndex]
            let b1 = workingData[workingData.startIndex + 1]
            let looksSwappedMagic = (b0 == 0x11 && b1 == 0x11) == false &&
                ((b0 == 0x14 && b1 == 0x11) || (b0 == 0x16 && b1 == 0x11))

            if looksSwappedMagic || (header == nil && residents.isEmpty) {
                let swapped = byteSwap16(workingData)
                let swappedHeader = parseHeader(swapped)
                let swappedResidents = scanResidents(swapped)
                if swappedHeader != nil || !swappedResidents.isEmpty {
                    workingData = swapped
                    header = swappedHeader
                    residents = swappedResidents
                    if case .standard = encoding {
                        encoding = .byteSwapped
                    }
                }
            }
        }

        // 4. Native Amiga 32-bit additive checksum with end-around carry
        let checksum = computeChecksumIfApplicable(workingData, hasHeader: header != nil)

        // 5. Split ROM hint
        if header == nil, residents.isEmpty, case .standard = encoding {
            if let hint = splitROMHint(for: fileName) {
                encoding = .splitROM(hint: hint)
            } else if workingData.isEmpty {
                encoding = .unknown
            }
        }

        return ROMBinaryInspection(
            fileName: fileName,
            byteCount: data.count,
            md5: md5,
            sha1: sha1,
            crc32: crc,
            encoding: encoding,
            header: header,
            checksum: checksum,
            residents: residents
        )
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        data.withUnsafeBytes { raw in
            for byte in raw {
                let idx = Int((crc ^ UInt32(byte)) & 0xFF)
                crc = crc32Table[idx] ^ (crc >> 8)
            }
        }
        return crc ^ 0xFFFF_FFFF
    }

    static func md5Hex(_ data: Data) -> String {
        Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func sha1Hex(_ data: Data) -> String {
        Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func byteSwap16(_ data: Data) -> Data {
        var out = Data(count: data.count)
        data.withUnsafeBytes { src in
            out.withUnsafeMutableBytes { dst in
                guard let s = src.baseAddress?.assumingMemoryBound(to: UInt8.self),
                      let d = dst.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                let pairs = data.count / 2
                for i in 0..<pairs {
                    let idx = i * 2
                    d[idx] = s[idx + 1]
                    d[idx + 1] = s[idx]
                }
                if data.count % 2 == 1 {
                    d[data.count - 1] = s[data.count - 1]
                }
            }
        }
        return out
    }

    static func computeAmigaChecksum(_ data: Data) -> AmigaROMChecksum? {
        guard data.count >= 0x20, data.count % 4 == 0 else { return nil }
        let storedOffset = data.count - 0x18
        guard storedOffset >= 0 else { return nil }

        var sum: UInt32 = 0
        var stored: UInt32 = 0
        data.withUnsafeBytes { raw in
            for offset in stride(from: 0, to: data.count, by: 4) {
                let word = readUInt32BE(raw, offset: offset)
                if offset == storedOffset {
                    stored = word
                }
                let (partial, overflow) = sum.addingReportingOverflow(word)
                sum = partial &+ (overflow ? 1 : 0)
            }
        }

        return AmigaROMChecksum(stored: stored, computed: sum, isValid: sum == 0xFFFF_FFFF)
    }

    private static func computeChecksumIfApplicable(_ data: Data, hasHeader: Bool) -> AmigaROMChecksum? {
        let standardSizes: Set<Int> = [262_144, 524_288, 1_048_576]
        guard data.count >= 65_536, data.count % 4 == 0,
              hasHeader || standardSizes.contains(data.count) else {
            return nil
        }
        return computeAmigaChecksum(data)
    }

    private static func parseHeader(_ data: Data) -> KickstartHeader? {
        guard data.count >= 24 else { return nil }
        return data.withUnsafeBytes { raw in
            let magic = readUInt16BE(raw, offset: 0)
            let sizeLabel: String
            switch magic {
            case 0x1111: sizeLabel = "256 KB Kickstart"
            case 0x1114: sizeLabel = "512 KB Kickstart"
            case 0x1116: sizeLabel = data.count >= 1_048_576 ? "1 MB Extended Kickstart" : "512 KB Extended Kickstart"
            default: return nil
            }

            let initialPC = readUInt32BE(raw, offset: 4)
            let romVersion = readUInt16BE(raw, offset: 12)
            let romRevision = readUInt16BE(raw, offset: 14)
            let execVersion = readUInt16BE(raw, offset: 16)
            let execRevision = readUInt16BE(raw, offset: 18)

            guard romVersion >= 27 && romVersion <= 60 else { return nil }

            return KickstartHeader(
                magic: magic,
                romSizeLabel: sizeLabel,
                romVersion: romVersion,
                romRevision: romRevision,
                execVersion: execVersion,
                execRevision: execRevision,
                initialPC: initialPC
            )
        }
    }

    private static func scanResidents(_ data: Data) -> [ROMResidentModule] {
        guard data.count >= 26 else { return [] }
        var modules: [ROMResidentModule] = []
        var seenOffsets = Set<Int>()
        let romSize = UInt32(data.count)

        data.withUnsafeBytes { raw in
            var offset = 0
            let limit = data.count - 26
            while offset <= limit {
                if readUInt16BE(raw, offset: offset) == 0x4AFC {
                    let matchTag = readUInt32BE(raw, offset: offset + 2)
                    let endSkip = readUInt32BE(raw, offset: offset + 6)
                    let offsetU32 = UInt32(offset)

                    if matchTag >= offsetU32 {
                        let romBase = matchTag - offsetU32
                        let romEnd = romBase.addingReportingOverflow(romSize)
                        if (romBase & 0xFFFF) == 0,
                           !romEnd.overflow,
                           endSkip > matchTag,
                           endSkip <= romEnd.partialValue {
                            let flags = raw[offset + 10]
                            let version = raw[offset + 11]
                            let typeRaw = raw[offset + 12]
                            let priority = Int8(bitPattern: raw[offset + 13])
                            let namePtr = readUInt32BE(raw, offset: offset + 14)
                            let idPtr = readUInt32BE(raw, offset: offset + 18)

                            if let name = readASCIIString(raw, pointer: namePtr, romBase: romBase, romEnd: romEnd.partialValue),
                               let idString = readASCIIString(raw, pointer: idPtr, romBase: romBase, romEnd: romEnd.partialValue, allowNewlines: true),
                               seenOffsets.insert(offset).inserted {
                                let cleanedID = idString
                                    .trimmingCharacters(in: .whitespacesAndNewlines)
                                modules.append(
                                    ROMResidentModule(
                                        offset: offset,
                                        address: matchTag,
                                        flags: flags,
                                        version: version,
                                        type: ROMResidentModule.ResidentType(rawType: typeRaw),
                                        priority: priority,
                                        name: name,
                                        idString: cleanedID
                                    )
                                )
                                offset += 26
                                continue
                            }
                        }
                    }
                }
                offset += 2
            }
        }

        return modules
    }

    private static func readASCIIString(
        _ raw: UnsafeRawBufferPointer,
        pointer: UInt32,
        romBase: UInt32,
        romEnd: UInt32,
        allowNewlines: Bool = false
    ) -> String? {
        guard pointer >= romBase, pointer < romEnd else { return nil }
        let start = Int(pointer - romBase)
        let maxLen = min(128, raw.count - start)
        guard maxLen >= 1 else { return nil }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(32)
        for i in 0..<maxLen {
            let b = raw[start + i]
            if b == 0 { break }
            let isPrintable = (b >= 0x20 && b <= 0x7E) || (allowNewlines && (b == 0x0A || b == 0x0D || b == 0x09))
            guard isPrintable else { return nil }
            bytes.append(b)
        }
        guard !bytes.isEmpty else { return nil }
        return String(bytes: bytes, encoding: .ascii)
    }

    private static func xorDecrypt(payload: Data.SubSequence, key: Data) -> Data {
        var out = Data(count: payload.count)
        let keyBytes = Array(key)
        let keyCount = keyBytes.count
        var i = 0
        out.withUnsafeMutableBytes { dst in
            guard let d = dst.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            for byte in payload {
                d[i] = byte ^ keyBytes[i % keyCount]
                i += 1
            }
        }
        return out
    }

    private static func findROMKey(near url: URL) -> Data? {
        let candidates = [
            url.deletingLastPathComponent().appendingPathComponent("rom.key"),
            url.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("rom.key")
        ]
        for candidate in candidates where FileManager.default.fileExists(atPath: candidate.path) {
            if let data = try? Data(contentsOf: candidate), !data.isEmpty {
                return data
            }
        }
        return nil
    }

    private static func splitROMHint(for fileName: String) -> String? {
        let lower = fileName.lowercased()
        let hints: [(String, String)] = [
            ("rom0", "A3000 ROM0"),
            ("rom1", "A3000 ROM1"),
            ("u6a", "HI/U6A chip"),
            ("u6b", "LO/U6B chip"),
            ("u34", "U34 chip"),
            ("u35", "U35 chip"),
            (".hi", "High byte/word"),
            (".lo", "Low byte/word"),
            ("-hi", "High byte/word"),
            ("-lo", "Low byte/word")
        ]
        return hints.first { lower.contains($0.0) }?.1
    }

    @inline(__always)
    private static func readUInt16BE(_ raw: UnsafeRawBufferPointer, offset: Int) -> UInt16 {
        (UInt16(raw[offset]) << 8) | UInt16(raw[offset + 1])
    }

    @inline(__always)
    private static func readUInt32BE(_ raw: UnsafeRawBufferPointer, offset: Int) -> UInt32 {
        (UInt32(raw[offset]) << 24)
            | (UInt32(raw[offset + 1]) << 16)
            | (UInt32(raw[offset + 2]) << 8)
            | UInt32(raw[offset + 3])
    }
}
