import Compression
import Foundation

struct ZIPFirmwareEntry: Sendable {
    let name: String
    let data: Data
}

enum ZIPArchiveReader {
    private static let eocdSignature: UInt32 = 0x0605_4B50
    private static let centralDirSignature: UInt32 = 0x0201_4B50
    private static let localHeaderSignature: UInt32 = 0x0403_4B50

    static let defaultFirmwareExtensions: Set<String> = LocalROMIndex.firmwareExtensions

    static func extractFirmwareEntries(
        from zipURL: URL,
        allowedExtensions: Set<String> = defaultFirmwareExtensions,
        maxArchiveBytes: Int = 64 * 1024 * 1024,
        maxEntryBytes: Int = 4 * 1024 * 1024,
        maxEntries: Int = 64
    ) -> [ZIPFirmwareEntry] {
        guard let values = try? zipURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
              values.isRegularFile != false,
              let size = values.fileSize,
              size >= 22,
              size <= maxArchiveBytes,
              let archiveData = try? Data(contentsOf: zipURL, options: [.mappedIfSafe]) else {
            return []
        }
        return extractFirmwareEntries(
            from: archiveData,
            allowedExtensions: allowedExtensions,
            maxEntryBytes: maxEntryBytes,
            maxEntries: maxEntries
        )
    }

    static func extractFirmwareEntries(
        from archiveData: Data,
        allowedExtensions: Set<String> = defaultFirmwareExtensions,
        maxEntryBytes: Int = 4 * 1024 * 1024,
        maxEntries: Int = 64
    ) -> [ZIPFirmwareEntry] {
        guard archiveData.count >= 22 else { return [] }

        return archiveData.withUnsafeBytes { raw -> [ZIPFirmwareEntry] in
            guard let eocdOffset = findEndOfCentralDirectory(raw) else { return [] }
            let totalEntries = Int(readUInt16LE(raw, offset: eocdOffset + 10))
            let cdOffset = Int(readUInt32LE(raw, offset: eocdOffset + 16))
            guard cdOffset >= 0, cdOffset < raw.count else { return [] }

            var results: [ZIPFirmwareEntry] = []
            var cursor = cdOffset

            for _ in 0..<min(totalEntries, 4096) {
                if results.count >= maxEntries { break }
                guard cursor + 46 <= raw.count else { break }
                guard readUInt32LE(raw, offset: cursor) == centralDirSignature else { break }

                let method = readUInt16LE(raw, offset: cursor + 10)
                let compressedSize = Int(readUInt32LE(raw, offset: cursor + 20))
                let uncompressedSize = Int(readUInt32LE(raw, offset: cursor + 24))
                let fileNameLen = Int(readUInt16LE(raw, offset: cursor + 28))
                let extraLen = Int(readUInt16LE(raw, offset: cursor + 30))
                let commentLen = Int(readUInt16LE(raw, offset: cursor + 32))
                let localHeaderOffset = Int(readUInt32LE(raw, offset: cursor + 42))

                let nameStart = cursor + 46
                guard nameStart + fileNameLen <= raw.count else { break }
                let nameBytes = UnsafeRawBufferPointer(rebasing: raw[nameStart..<(nameStart + fileNameLen)])
                let name = String(bytes: nameBytes, encoding: .utf8) ?? String(bytes: nameBytes, encoding: .isoLatin1) ?? ""

                cursor = nameStart + fileNameLen + extraLen + commentLen

                if name.isEmpty || name.hasSuffix("/") || name.contains("__MACOSX/") { continue }
                let ext = (name as NSString).pathExtension.lowercased()
                guard allowedExtensions.contains(ext) else { continue }
                guard uncompressedSize > 0, uncompressedSize <= maxEntryBytes, compressedSize >= 0 else { continue }

                guard localHeaderOffset >= 0, localHeaderOffset + 30 <= raw.count else { continue }
                guard readUInt32LE(raw, offset: localHeaderOffset) == localHeaderSignature else { continue }

                let localNameLen = Int(readUInt16LE(raw, offset: localHeaderOffset + 26))
                let localExtraLen = Int(readUInt16LE(raw, offset: localHeaderOffset + 28))
                let dataStart = localHeaderOffset + 30 + localNameLen + localExtraLen
                guard dataStart + compressedSize <= raw.count else { continue }

                let payloadSlice = archiveData.subdata(in: dataStart..<(dataStart + compressedSize))
                if let extracted = decompress(payload: payloadSlice, method: method, expectedSize: uncompressedSize) {
                    results.append(ZIPFirmwareEntry(name: name, data: extracted))
                }
            }

            return results
        }
    }

    static func extractEntry(named entryName: String, from zipURL: URL) -> Data? {
        extractFirmwareEntries(from: zipURL, allowedExtensions: defaultFirmwareExtensions)
            .first { $0.name == entryName }?.data
    }

    private static func findEndOfCentralDirectory(_ raw: UnsafeRawBufferPointer) -> Int? {
        let minOffset = max(0, raw.count - 65_557)
        let start = raw.count - 22
        guard start >= minOffset else { return nil }
        for offset in stride(from: start, through: minOffset, by: -1) {
            if readUInt32LE(raw, offset: offset) == eocdSignature {
                return offset
            }
        }
        return nil
    }

    private static func decompress(payload: Data, method: UInt16, expectedSize: Int) -> Data? {
        switch method {
        case 0:
            guard payload.count == expectedSize else { return nil }
            return payload
        case 8:
            guard expectedSize > 0 else { return nil }
            var output = Data(count: expectedSize)
            let decodedCount = payload.withUnsafeBytes { src in
                output.withUnsafeMutableBytes { dst -> Int in
                    guard let srcPtr = src.baseAddress?.assumingMemoryBound(to: UInt8.self),
                          let dstPtr = dst.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                        return 0
                    }
                    return compression_decode_buffer(
                        dstPtr,
                        expectedSize,
                        srcPtr,
                        payload.count,
                        nil,
                        COMPRESSION_ZLIB
                    )
                }
            }
            guard decodedCount == expectedSize else { return nil }
            return output
        default:
            return nil
        }
    }

    @inline(__always)
    private static func readUInt16LE(_ raw: UnsafeRawBufferPointer, offset: Int) -> UInt16 {
        UInt16(raw[offset]) | (UInt16(raw[offset + 1]) << 8)
    }

    @inline(__always)
    private static func readUInt32LE(_ raw: UnsafeRawBufferPointer, offset: Int) -> UInt32 {
        UInt32(raw[offset])
            | (UInt32(raw[offset + 1]) << 8)
            | (UInt32(raw[offset + 2]) << 16)
            | (UInt32(raw[offset + 3]) << 24)
    }
}
