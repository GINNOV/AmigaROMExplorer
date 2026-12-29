import Foundation
import Testing
@testable import AmigaROMExplorer

struct AmigaHunkRelocatorAndBuilderTests {
    private func appendUInt32BE(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8((value >> 24) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8(value & 0xFF))
    }

    private func writeUInt16BE(_ data: inout Data, at offset: Int, _ value: UInt16) {
        data[offset] = UInt8((value >> 8) & 0xFF)
        data[offset + 1] = UInt8(value & 0xFF)
    }

    private func writeUInt32BE(_ data: inout Data, at offset: Int, _ value: UInt32) {
        data[offset] = UInt8((value >> 24) & 0xFF)
        data[offset + 1] = UInt8((value >> 16) & 0xFF)
        data[offset + 2] = UInt8((value >> 8) & 0xFF)
        data[offset + 3] = UInt8(value & 0xFF)
    }

    /// Creates a minimal valid AmigaDOS Hunk file containing a $4AFC Resident struct
    /// whose pointers are relocated via HUNK_RELOC32.
    private func buildSyntheticHunkResident(name: String = "custom.device", version: UInt8 = 45) -> Data {
        var code = Data(count: 128)
        let nameOffset = 64
        let idOffset = 96

        writeUInt16BE(&code, at: 0, 0x4AFC)
        writeUInt32BE(&code, at: 2, 0)                      // rt_MatchTag -> relocated to base + 0
        writeUInt32BE(&code, at: 6, UInt32(code.count))     // rt_EndSkip  -> relocated to base + 128
        code[10] = 0x80
        code[11] = version
        code[12] = 3                                        // NT_DEVICE
        code[13] = 0
        writeUInt32BE(&code, at: 14, UInt32(nameOffset))    // rt_Name     -> relocated to base + nameOffset
        writeUInt32BE(&code, at: 18, UInt32(idOffset))      // rt_IdString -> relocated to base + idOffset

        let nameBytes = Array((name + "\0").utf8)
        code.replaceSubrange(nameOffset..<(nameOffset + nameBytes.count), with: nameBytes)
        let idBytes = Array("\(name) \(version).1\r\n\0".utf8)
        code.replaceSubrange(idOffset..<(idOffset + idBytes.count), with: idBytes)

        var hunk = Data()
        appendUInt32BE(&hunk, 0x0000_03F3)                  // HUNK_HEADER
        appendUInt32BE(&hunk, 0)                            // no resident lib names
        appendUInt32BE(&hunk, 1)                            // table size
        appendUInt32BE(&hunk, 0)                            // first hunk
        appendUInt32BE(&hunk, 0)                            // last hunk
        appendUInt32BE(&hunk, UInt32(code.count / 4))       // size in longwords

        appendUInt32BE(&hunk, 0x0000_03E9)                  // HUNK_CODE
        appendUInt32BE(&hunk, UInt32(code.count / 4))
        hunk.append(code)

        appendUInt32BE(&hunk, 0x0000_03EC)                  // HUNK_RELOC32
        appendUInt32BE(&hunk, 4)                            // 4 relocations
        appendUInt32BE(&hunk, 0)                            // target segment 0
        appendUInt32BE(&hunk, 2)                            // rt_MatchTag
        appendUInt32BE(&hunk, 6)                            // rt_EndSkip
        appendUInt32BE(&hunk, 14)                           // rt_Name
        appendUInt32BE(&hunk, 18)                           // rt_IdString
        appendUInt32BE(&hunk, 0)                            // end reloc table

        appendUInt32BE(&hunk, 0x0000_03F2)                  // HUNK_END
        return hunk
    }

    @Test func relocatesHunkResidentToTargetBaseAddress() throws {
        let hunk = buildSyntheticHunkResident(name: "compactflash.device", version: 45)
        let targetBase: UInt32 = 0x00F8_1000
        let result = try AmigaHunkRelocator.relocate(hunkData: hunk, toBaseAddress: targetBase)

        #expect(result.relocationCount == 4)
        #expect(result.segmentCount == 1)
        #expect(result.residents.count == 1)
        let mod = try #require(result.residents.first)
        #expect(mod.name == "compactflash.device")
        #expect(mod.version == 45)
        #expect(mod.type == .device)
        #expect(mod.address == targetBase)
    }

    @Test func builds512KBAnd1MBExtendedCustomROMsWithValidChecksums() throws {
        let moduleHunk = buildSyntheticHunkResident(name: "pfs3.handler", version: 53)
        let input = BuilderModuleInput(name: "pfs3.handler", hunkData: moduleHunk)

        // 1. Scratch 512 KB build
        let built512 = try ROMBuilderEngine.build(
            baseROM: nil,
            layout: .kickstart512KB,
            addedModules: [input],
            romVersion: 40,
            romRevision: 68
        )
        #expect(built512.romData.count == 524_288)
        #expect(built512.inspection.checksum?.isValid == true)
        #expect(built512.inspection.header?.versionString == "v40.68")
        #expect(built512.injectedModules.first?.name == "pfs3.handler")

        // 2. Extract resident module back out cleanly
        let injected = try #require(built512.injectedModules.first)
        let extracted = try ROMBuilderEngine.extractResident(module: injected, from: built512.romData)
        #expect(extracted.count == 128)
        #expect(extracted[0] == 0x4A && extracted[1] == 0xFC)

        // 3. 1 MB Extended ($E00000 + $F80000) build from 512 KB base ROM
        let built1MB = try ROMBuilderEngine.build(
            baseROM: built512.romData,
            layout: .extended1MB,
            addedModules: [input],
            romVersion: 47,
            romRevision: 111
        )
        #expect(built1MB.romData.count == 1_048_576)
        let extHalf = try #require(built1MB.extendedHalfData)
        let stdHalf = try #require(built1MB.standardHalfData)
        #expect(extHalf.count == 524_288)
        #expect(stdHalf.count == 524_288)
        #expect(ROMBinaryInspector.computeAmigaChecksum(extHalf)?.isValid == true)
        #expect(ROMBinaryInspector.computeAmigaChecksum(stdHalf)?.isValid == true)
        #expect(built1MB.injectedModules.first?.address == 0x00E0_0100)
    }

    @Test func validatesCapacityOverflow() {
        let tinyBase = Data(repeating: 0xAA, count: 524_288)
        let bigModule = BuilderModuleInput(name: "huge.library", hunkData: Data(count: 1024))
        let issues = ROMBuilderEngine.validate(
            baseROM: tinyBase,
            layout: .kickstart512KB,
            removedResidentOffsets: [],
            addedModules: [bigModule]
        )
        #expect(issues.contains { $0.severity == .error })
    }
}
