import Foundation
import Testing
@testable import AmigaROMExplorer

struct KickstartBootScreenEngineTests {
    private func makeSyntheticKS13ROM(
        palette: [UInt16] = [0x0113, 0x0000, 0x0EEF, 0x038F],
        vectorBytes: [UInt8] = [],
        bitmapBytes: [UInt8] = [],
        doubled: Bool = false
    ) throws -> Data {
        var rom = Data(count: KickstartBootScreenLayout.singleROMSize)
        // Standard Kickstart 1.3 r34.005 header ($1111, version 34, revision 5)
        rom[0] = 0x11; rom[1] = 0x11
        rom[12] = 0x00; rom[13] = 34
        rom[14] = 0x00; rom[15] = 5

        for (i, word) in palette.prefix(4).enumerated() {
            let offset = KickstartBootScreenLayout.paletteOffset + i * 2
            rom[offset] = UInt8((word >> 8) & 0xFF)
            rom[offset + 1] = UInt8(word & 0xFF)
        }

        if !vectorBytes.isEmpty {
            rom.replaceSubrange(
                KickstartBootScreenLayout.vectorOffset..<(KickstartBootScreenLayout.vectorOffset + vectorBytes.count),
                with: vectorBytes
            )
        } else {
            rom[KickstartBootScreenLayout.vectorOffset] = 0xFF
            rom[KickstartBootScreenLayout.vectorOffset + 1] = 0xFF
        }

        if !bitmapBytes.isEmpty {
            rom.replaceSubrange(
                KickstartBootScreenLayout.bitmapOffset..<(KickstartBootScreenLayout.bitmapOffset + bitmapBytes.count),
                with: bitmapBytes
            )
        } else {
            rom[KickstartBootScreenLayout.bitmapOffset] = 0xFF
            rom[KickstartBootScreenLayout.bitmapOffset + 1] = 0xFF
        }

        let validHalf = try ROMWorkshopEngine.repairAmigaChecksum(rom)
        if doubled {
            var full = Data(capacity: KickstartBootScreenLayout.doubledROMSize)
            full.append(validHalf)
            full.append(validHalf)
            return full
        }
        return validHalf
    }

    @Test func amigaColor12RoundTripsWordAnd8BitRGB() {
        let white = AmigaColor12(word16: 0x0FFF)
        #expect(white.r == 15 && white.g == 15 && white.b == 15)
        #expect(white.rgb8 == (255, 255, 255))
        #expect(white.hexWord == "0FFF")
        #expect(white.cssHex == "#FFFFFF")

        let black = AmigaColor12(word16: 0x0000)
        #expect(black.rgb8 == (0, 0, 0))
        #expect(black.cssHex == "#000000")

        let blue = AmigaColor12(word16: 0x077C)
        #expect(blue.word16 == 0x077C)
        #expect(blue.rgb8 == (119, 119, 204))
        #expect(AmigaColor12(r8: 119, g8: 119, b8: 204) == blue)

        #expect(AmigaColor12.fromCSSHex("#0F8") == AmigaColor12(word16: 0x00F8))
        #expect(AmigaColor12.fromCSSHex("#1122FF") == AmigaColor12(word16: 0x012F))
        #expect(AmigaColor12.fromCSSHex("rgb(255, 0, 170)") == AmigaColor12(word16: 0x0F0A))
        #expect(AmigaColor12.fromCSSHex("none") == nil)
    }

    @Test func detectsKickstart13Both256KBAndDoubled512KBAndRejectsOthers() throws {
        let ks256 = try makeSyntheticKS13ROM(doubled: false)
        let layout256 = KickstartBootScreenEngine.detect(in: ks256)
        #expect(layout256?.isDoubled512KB == false)
        #expect(layout256?.romVersion == 34)
        #expect(layout256?.romRevision == 5)

        let ks512 = try makeSyntheticKS13ROM(doubled: true)
        let layout512 = KickstartBootScreenEngine.detect(in: ks512)
        #expect(layout512?.isDoubled512KB == true)

        // Reject KS 3.1 r40.068 512 KB ROM
        var ks31 = Data(count: 524_288)
        ks31[0] = 0x11; ks31[1] = 0x14
        ks31[12] = 0x00; ks31[13] = 40
        ks31[14] = 0x00; ks31[15] = 68
        #expect(KickstartBootScreenEngine.detect(in: ks31) == nil)
        #expect(throws: KickstartBootScreenError.unsupportedROM) {
            _ = try KickstartBootScreenEngine.extract(from: ks31)
        }
    }

    @Test func extractsEditsAndAppliesPaletteVectorsAndBitmapsWithValidChecksum() throws {
        // Rectangle polyline (10,10)-(30,10)-(30,30)-(10,30)-(10,10) in pen 2
        // Flood fill seed (20,20) in pen 3
        let vectors: [UInt8] = [
            0xFF, 0x02,
            10, 10, 30, 10, 30, 30, 10, 30, 10, 10,
            0xFE, 0x03,
            20, 20,
            0xFF, 0xFF
        ]
        // Single 16×1 bitmap at relative (50, 50) in pen 1 with MSB + bit 15 set
        let bitmaps: [UInt8] = [
            0x00, 0x01, // pen 1
            0x01, 0x01, // width=1 word, height=1 row
            50, 50,     // rel (x, y)
            0x80, 0x01, // leftmost and rightmost pixels
            0xFF, 0xFF  // end
        ]

        let rom = try makeSyntheticKS13ROM(
            palette: [0x0113, 0x0000, 0x0EEF, 0x038F],
            vectorBytes: vectors,
            bitmapBytes: bitmaps
        )

        var doc = try KickstartBootScreenEngine.extract(from: rom)
        #expect(doc.palette.map(\.word16) == [0x0113, 0x0000, 0x0EEF, 0x038F])
        #expect(doc.vectorOps.count == 2)
        #expect(doc.vectorOps[0].kind == .polyline && doc.vectorOps[0].pen == 2 && doc.vectorOps[0].points.count == 5)
        #expect(doc.vectorOps[1].kind == .floodFill && doc.vectorOps[1].pen == 3 && doc.vectorOps[1].points == [BootPoint(x: 20, y: 20)])
        #expect(doc.bitmaps.count == 1)

        // Verify software renderer pixels (origin 70, 40)
        let pixels = KickstartBootScreenEngine.renderIndexedPixels(doc)
        let w = KickstartBootScreenLayout.screenWidth
        #expect(pixels[0] == 0)                                     // background
        #expect(pixels[(40 + 10) * w + (70 + 10)] == 2)             // rectangle corner
        #expect(pixels[(40 + 10) * w + (70 + 20)] == 2)             // top edge
        #expect(pixels[(40 + 20) * w + (70 + 20)] == 3)             // flood-filled interior
        #expect(pixels[(40 + 50) * w + (70 + 50)] == 1)             // bitmap first bit
        #expect(pixels[(40 + 50) * w + (70 + 50 + 15)] == 1)        // bitmap last bit
        #expect(KickstartBootScreenEngine.renderCGImage(doc) != nil)

        // Apply palette change + check checksum validity + IPS round-trip
        doc.palette[0] = AmigaColor12(word16: 0x0100)
        let patched = try KickstartBootScreenEngine.apply(doc, to: rom, repairChecksum: true)
        #expect(ROMBinaryInspector.computeAmigaChecksum(patched)?.isValid == true)
        let reExtracted = try KickstartBootScreenEngine.extract(from: patched)
        #expect(reExtracted.palette[0].word16 == 0x0100)

        let ips = try ROMWorkshopEngine.createIPS(from: rom, to: patched)
        let ipsApplied = try ROMWorkshopEngine.applyIPS(patch: ips, to: rom)
        #expect(ipsApplied == patched)
    }

    @Test func mirrorsEditsAcrossBothHalvesOfDoubled512KBROM() throws {
        let rom512 = try makeSyntheticKS13ROM(doubled: true)
        var doc = try KickstartBootScreenEngine.extract(from: rom512)
        doc.palette = BootScreenPalettePreset.presets[1].colors // Amber CRT

        let patched = try KickstartBootScreenEngine.apply(doc, to: rom512, repairChecksum: true)
        #expect(patched.count == KickstartBootScreenLayout.doubledROMSize)
        let first = Data(patched.prefix(KickstartBootScreenLayout.singleROMSize))
        let second = Data(patched.suffix(KickstartBootScreenLayout.singleROMSize))
        #expect(first == second)
        #expect(ROMBinaryInspector.computeAmigaChecksum(first)?.isValid == true)
        #expect(KickstartBootScreenEngine.detect(in: patched)?.isDoubled512KB == true)
    }

    @Test func rejectsVectorStreamExceeding412ByteBudget() {
        // 1 op header (2 B) + 205 points (410 B) + FF FF terminator (2 B) = 414 B > 412 B
        let points = (0..<205).map { BootPoint(clampingX: $0 % 200, y: ($0 / 2) % 150) }
        let ops = [BootScreenVectorOp(kind: .polyline, pen: 2, points: points)]
        #expect(throws: KickstartBootScreenError.vectorOverflow(actual: 414, max: 412)) {
            _ = try KickstartBootScreenEngine.encodeVectors(ops)
        }
    }

    @Test func exportsAndReimportsSVGLosslessly() throws {
        let rom = try makeSyntheticKS13ROM(
            palette: [0x0113, 0x0000, 0x0EEF, 0x038F],
            vectorBytes: [
                0xFF, 0x02, 10, 10, 40, 10, 40, 40, 10, 40, 10, 10,
                0xFE, 0x03, 25, 25,
                0xFF, 0xFF
            ]
        )
        let originalDoc = try KickstartBootScreenEngine.extract(from: rom)
        let svgString = KickstartBootScreenEngine.exportSVG(originalDoc)
        let svgData = Data(svgString.utf8)

        var targetDoc = originalDoc
        targetDoc.vectorOps = []
        let reimported = try KickstartBootScreenEngine.importSVG(svgData, into: targetDoc)

        #expect(reimported.palette == originalDoc.palette)
        #expect(reimported.vectorOps.count == 2)
        #expect(reimported.vectorOps[0].kind == .polyline)
        #expect(reimported.vectorOps[0].points == originalDoc.vectorOps[0].points)
        #expect(reimported.vectorOps[1].kind == .floodFill)
        #expect(reimported.vectorOps[1].points == originalDoc.vectorOps[1].points)
        #expect(
            KickstartBootScreenEngine.renderIndexedPixels(reimported, includeBitmaps: false)
                == KickstartBootScreenEngine.renderIndexedPixels(originalDoc, includeBitmaps: false)
        )
    }
}
