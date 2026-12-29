import Foundation
import Testing
@testable import AmigaROMExplorer

struct ROMWorkshopEngineTests {
    private func makeBPSVarInt(_ value: Int) -> Data {
        var out = Data()
        var v = value
        while true {
            let x = v & 0x7F
            v >>= 7
            if v == 0 {
                out.append(UInt8(0x80 | x))
                break
            }
            out.append(UInt8(x))
            v -= 1
        }
        return out
    }

    private func appendUInt32LE(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }

    @Test func repairsCorruptedAmigaChecksum() throws {
        var rom = Data(repeating: 0x00, count: 65_536)
        rom[0] = 0x11; rom[1] = 0x11
        rom[12] = 0x00; rom[13] = 34
        rom[14] = 0x00; rom[15] = 5
        rom[0x100] = 0xAB

        #expect(ROMBinaryInspector.computeAmigaChecksum(rom)?.isValid == false)

        let repaired = try ROMWorkshopEngine.repairAmigaChecksum(rom)
        #expect(ROMBinaryInspector.computeAmigaChecksum(repaired)?.isValid == true)
    }

    @Test func doubles256KBTo512KB() throws {
        var rom256 = Data(count: 262_144)
        rom256[0] = 0x11; rom256[1] = 0x11; rom256[100] = 0x5A
        let doubled = try ROMWorkshopEngine.double256To512(rom256)
        #expect(doubled.count == 524_288)
        #expect(doubled.prefix(262_144) == rom256)
        #expect(doubled.suffix(262_144) == rom256)

        #expect(throws: ROMWorkshopError.self) {
            _ = try ROMWorkshopEngine.double256To512(Data(count: 1024))
        }
    }

    @Test func splitsAndJoinsHILOByteForByte() throws {
        var original = Data(count: 256)
        for i in 0..<original.count {
            original[i] = UInt8((i * 37) & 0xFF)
        }

        let pair = try ROMWorkshopEngine.split32BitToHILO(original)
        #expect(pair.hi.count == 128)
        #expect(pair.lo.count == 128)
        #expect(pair.hi[0] == original[0])
        #expect(pair.hi[1] == original[1])
        #expect(pair.lo[0] == original[2])
        #expect(pair.lo[1] == original[3])

        let joined = try ROMWorkshopEngine.joinHILO(hi: pair.hi, lo: pair.lo)
        #expect(joined == original)
    }

    @Test func byteSwapsAndRoundTrips() {
        let data = Data([0x11, 0x14, 0x4E, 0xF9, 0x00, 0xF8])
        let swapped = ROMWorkshopEngine.byteSwap16(data)
        #expect(swapped == Data([0x14, 0x11, 0xF9, 0x4E, 0xF8, 0x00]))
        #expect(ROMWorkshopEngine.byteSwap16(swapped) == data)
    }

    @Test func decryptsCloantoPayload() throws {
        let plain = Data("Kickstart test payload!".utf8)
        let key = Data([0x12, 0x34, 0x56])
        var encrypted = Data("AMIROMTYPE1".utf8)
        for (idx, byte) in plain.enumerated() {
            encrypted.append(byte ^ key[idx % key.count])
        }

        let decrypted = try ROMWorkshopEngine.decryptCloanto(encrypted, romKey: key)
        #expect(decrypted == plain)

        #expect(throws: ROMWorkshopError.self) {
            _ = try ROMWorkshopEngine.decryptCloanto(plain, romKey: key)
        }
    }

    @Test func createsAndAppliesIPSPatchIncludingRLE() throws {
        let original = Data(repeating: 0x00, count: 128)
        var modified = original
        modified[10] = 0xDE
        modified[11] = 0xAD
        modified[12] = 0xBE
        modified[13] = 0xEF
        modified[90] = 0x42

        let ips = try ROMWorkshopEngine.createIPS(from: original, to: modified)
        let patched = try ROMWorkshopEngine.applyIPS(patch: ips, to: original)
        #expect(patched == modified)

        // Manual RLE record: fill offset 20 with 8 bytes of 0xAA
        var rlePatch = Data("PATCH".utf8)
        rlePatch.append(contentsOf: [0x00, 0x00, 0x14, 0x00, 0x00, 0x00, 0x08, 0xAA])
        rlePatch.append(contentsOf: Data("EOF".utf8))
        let rleResult = try ROMWorkshopEngine.applyIPS(patch: rlePatch, to: original)
        #expect(rleResult.subdata(in: 20..<28) == Data(repeating: 0xAA, count: 8))
    }

    @Test func appliesValidBPSPatchAndRejectsCorruptCRC() throws {
        let source = Data("HELLO AMIGA ROM!".utf8)
        var target = source
        target.replaceSubrange(6..<11, with: Data("V3.0!".utf8))

        var patch = Data("BPS1".utf8)
        patch.append(makeBPSVarInt(source.count))
        patch.append(makeBPSVarInt(target.count))
        patch.append(makeBPSVarInt(0)) // metadata size

        // SourceRead 6 bytes ("HELLO ")
        patch.append(makeBPSVarInt((5 << 2) | 0))
        // TargetRead 5 bytes ("V3.0!")
        patch.append(makeBPSVarInt((4 << 2) | 1))
        patch.append(Data("V3.0!".utf8))
        // SourceRead 5 bytes (" ROM!")
        patch.append(makeBPSVarInt((4 << 2) | 0))

        appendUInt32LE(&patch, ROMBinaryInspector.crc32(source))
        appendUInt32LE(&patch, ROMBinaryInspector.crc32(target))
        let patchCRC = ROMBinaryInspector.crc32(patch)
        appendUInt32LE(&patch, patchCRC)

        let result = try ROMWorkshopEngine.applyBPS(patch: patch, to: source)
        #expect(result == target)

        // Flip a byte in patch and ensure verification fails
        patch[patch.count - 1] ^= 0xFF
        #expect(throws: ROMWorkshopError.self) {
            _ = try ROMWorkshopEngine.applyBPS(patch: patch, to: source)
        }
    }

    @Test func searchesAndReplacesStringWithinBounds() throws {
        var rom = Data(count: 64)
        let banner = Data("Kickstart 3.1\0".utf8)
        rom.replaceSubrange(16..<(16 + banner.count), with: banner)

        let hits = ROMWorkshopEngine.searchStrings(in: rom, query: "kickstart")
        #expect(hits.count == 1)
        let hit = try #require(hits.first)
        #expect(hit.offset == 16)
        #expect(hit.maxByteLength == 13)

        let edited = try ROMWorkshopEngine.replaceString(in: rom, at: hit.offset, maxByteLength: hit.maxByteLength, with: "Custom ROM!")
        #expect(ROMWorkshopEngine.searchStrings(in: edited, query: "Custom ROM!").count == 1)

        #expect(throws: ROMWorkshopError.self) {
            _ = try ROMWorkshopEngine.replaceString(in: rom, at: hit.offset, maxByteLength: hit.maxByteLength, with: "Way Too Long Replacement String")
        }
    }

    @Test func writesHexBytesAndRejectsOutOfBounds() throws {
        let rom = Data(repeating: 0x00, count: 32)
        let patched = try ROMWorkshopEngine.writeHexBytes(in: rom, at: 4, hexString: "4E 71, 4E71")
        #expect(patched.subdata(in: 4..<8) == Data([0x4E, 0x71, 0x4E, 0x71]))

        #expect(throws: ROMWorkshopError.self) {
            _ = try ROMWorkshopEngine.writeHexBytes(in: rom, at: 30, hexString: "AA BB CC DD")
        }
    }
}
