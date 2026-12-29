import Foundation
import Testing
@testable import AmigaROMExplorer

struct ROMBinaryInspectorTests {
    private func appendUInt16BE(_ data: inout Data, _ value: UInt16) {
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8(value & 0xFF))
    }

    private func appendUInt32BE(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8((value >> 24) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8(value & 0xFF))
    }

    private func writeUInt32BE(_ data: inout Data, at offset: Int, _ value: UInt32) {
        data[offset] = UInt8((value >> 24) & 0xFF)
        data[offset + 1] = UInt8((value >> 16) & 0xFF)
        data[offset + 2] = UInt8((value >> 8) & 0xFF)
        data[offset + 3] = UInt8(value & 0xFF)
    }

    private func writeUInt16BE(_ data: inout Data, at offset: Int, _ value: UInt16) {
        data[offset] = UInt8((value >> 8) & 0xFF)
        data[offset + 1] = UInt8(value & 0xFF)
    }

    private func buildSyntheticKickstart(romVersion: UInt16 = 34, romRevision: UInt16 = 5, execVersion: UInt16 = 34, execRevision: UInt16 = 2) -> Data {
        let size = 65_536
        let romBase: UInt32 = 0x00FC_0000
        var data = Data(count: size)

        // Kickstart 256 KB magic $1111 + initial PC + version/revision
        writeUInt16BE(&data, at: 0, 0x1111)
        writeUInt32BE(&data, at: 4, romBase + 0x00D2)
        writeUInt16BE(&data, at: 12, romVersion)
        writeUInt16BE(&data, at: 14, romRevision)
        writeUInt16BE(&data, at: 16, execVersion)
        writeUInt16BE(&data, at: 18, execRevision)

        // Embed a Resident ($4AFC) struct for exec.library at offset 0x0100
        let resOffset = 0x0100
        let nameOffset = 0x0180
        let idOffset = 0x01A0
        writeUInt16BE(&data, at: resOffset, 0x4AFC)
        writeUInt32BE(&data, at: resOffset + 2, romBase + UInt32(resOffset))
        writeUInt32BE(&data, at: resOffset + 6, romBase + UInt32(resOffset + 0x200))
        data[resOffset + 10] = 0x80 // RTF_AUTOINIT
        data[resOffset + 11] = UInt8(execVersion)
        data[resOffset + 12] = 9 // NT_LIBRARY
        data[resOffset + 13] = UInt8(bitPattern: Int8(100))
        writeUInt32BE(&data, at: resOffset + 14, romBase + UInt32(nameOffset))
        writeUInt32BE(&data, at: resOffset + 18, romBase + UInt32(idOffset))

        let nameBytes = Array("exec.library\0".utf8)
        data.replaceSubrange(nameOffset..<(nameOffset + nameBytes.count), with: nameBytes)
        let idBytes = Array("exec \(execVersion).\(execRevision) (01 Jan 1987)\r\n\0".utf8)
        data.replaceSubrange(idOffset..<(idOffset + idBytes.count), with: idBytes)

        // Compute and store native Amiga checksum at size - 0x18 so total end-around-carry sum == 0xFFFFFFFF
        let checksumOffset = size - 0x18
        writeUInt32BE(&data, at: checksumOffset, 0)
        var sum: UInt32 = 0
        data.withUnsafeBytes { raw in
            for off in stride(from: 0, to: size, by: 4) {
                let word = (UInt32(raw[off]) << 24) | (UInt32(raw[off + 1]) << 16) | (UInt32(raw[off + 2]) << 8) | UInt32(raw[off + 3])
                let (p, o) = sum.addingReportingOverflow(word)
                sum = p &+ (o ? 1 : 0)
            }
        }
        writeUInt32BE(&data, at: checksumOffset, ~sum)
        return data
    }

    @Test func parsesHeaderValidChecksumAndResidentModules() throws {
        let rom = buildSyntheticKickstart()
        let inspection = ROMBinaryInspector.inspect(data: rom, fileName: "kick13.rom")

        #expect(inspection.encoding == .standard)
        #expect(inspection.isAmigaROM)
        #expect(inspection.header?.versionString == "v34.5")
        #expect(inspection.header?.execVersion == 34)
        #expect(inspection.checksum?.isValid == true)
        #expect(inspection.residents.count == 1)
        let exec = try #require(inspection.residents.first)
        #expect(exec.name == "exec.library")
        #expect(exec.type == .library)
        #expect(exec.version == 34)
        #expect(inspection.crc32.count == 8)
        #expect(inspection.sha1.count == 40)
        #expect(inspection.md5.count == 32)
    }

    @Test func detectsCorruptedChecksum() {
        var rom = buildSyntheticKickstart()
        rom[0x0040] ^= 0xFF
        let inspection = ROMBinaryInspector.inspect(data: rom, fileName: "bad.rom")

        #expect(inspection.header?.versionString == "v34.5")
        #expect(inspection.checksum?.isValid == false)
    }

    @Test func detectsByteSwappedROM() {
        let rom = buildSyntheticKickstart(romVersion: 40, romRevision: 68, execVersion: 40, execRevision: 10)
        let swapped = ROMBinaryInspector.byteSwap16(rom)
        let inspection = ROMBinaryInspector.inspect(data: swapped, fileName: "swapped.rom")

        #expect(inspection.encoding == .byteSwapped)
        #expect(inspection.header?.versionString == "v40.68")
        #expect(inspection.checksum?.isValid == true)
        #expect(inspection.residents.first?.name == "exec.library")
    }

    @Test func detectsAndDecryptsCloantoROMWithKey() {
        let plain = buildSyntheticKickstart(romVersion: 34, romRevision: 5)
        let key = Data([0x5A, 0xA5, 0x3C, 0xC3])
        var encrypted = Data("AMIROMTYPE1".utf8)
        for (idx, byte) in plain.enumerated() {
            encrypted.append(byte ^ key[idx % key.count])
        }

        let locked = ROMBinaryInspector.inspect(data: encrypted, fileName: "amiga-os-130.rom", romKeyData: nil)
        #expect(locked.encoding == .cloantoEncrypted(decrypted: false))
        #expect(locked.header == nil)

        let unlocked = ROMBinaryInspector.inspect(data: encrypted, fileName: "amiga-os-130.rom", romKeyData: key)
        #expect(unlocked.encoding == .cloantoEncrypted(decrypted: true))
        #expect(unlocked.header?.versionString == "v34.5")
        #expect(unlocked.checksum?.isValid == true)
    }

    @Test func detectsSplitROMHint() {
        let halfChip = Data(repeating: 0x00, count: 1024)
        let inspection = ROMBinaryInspector.inspect(data: halfChip, fileName: "kick31-a1200-u6a.rom")
        if case .splitROM(let hint) = inspection.encoding {
            #expect(hint.contains("U6A"))
        } else {
            Issue.record("Expected splitROM encoding hint")
        }
    }

    @Test func computesStandardCRC32() {
        let sample = Data("123456789".utf8)
        #expect(ROMBinaryInspector.crc32(sample) == 0xCBF4_3926)
    }
}
