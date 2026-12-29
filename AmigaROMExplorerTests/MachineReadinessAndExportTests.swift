import Foundation
import Testing
@testable import AmigaROMExplorer

struct MachineReadinessAndExportTests {
    private func makeItem(
        destination: String,
        source: String? = nil,
        fileInfo: ROMFileInfo? = nil
    ) -> ROMCatalogItem {
        let entry = ManifestEntry(
            source: source ?? "Kickstart (1987)(Commodore).rom",
            destination: destination,
            status: .moved
        )
        return ROMCatalogItem(
            manifest: entry,
            parsed: ROMPathParser.parse(manifest: entry),
            fileInfo: fileInfo
        )
    }

    @Test func evaluatesMachineReadinessStates() {
        let ks13Dest = "kickstart/v1-3-r34-005/a500-a1000-a2000-cdtv/good/kickstart-v1-3-r34-005-1987-12-commodore-a500-a1000-a2000-cdtv-good.rom"
        let ks13 = makeItem(
            destination: ks13Dest,
            source: "Kickstart v1.3 r34.005 (1987-12)(Commodore)(A500-A1000-A2000-CDTV)[!].zip",
            fileInfo: ROMFileInfo(absolutePath: "/tmp/kick13.rom", byteCount: 262_144, md5: "abc", modifiedAt: nil)
        )
        let a1000Boot = makeItem(
            destination: "bootstrap/a1000/good/amiga-1000-rom-bootstrap-1985-commodore-a1000-good.rom",
            source: "Amiga 1000 ROM Bootstrap (1985)(Commodore)(A1000)[!].zip",
            fileInfo: nil
        )

        #expect(MachineReadinessEvaluator.isCanonicalRecommended(ks13))

        let summaries = MachineReadinessEvaluator.evaluate(items: [ks13, a1000Boot], isReferenceOnlyMode: false)
        let a500 = summaries.first { $0.model.id == "a500" }
        let a1000 = summaries.first { $0.model.id == "a1000" }
        let a1200 = summaries.first { $0.model.id == "a1200" }

        #expect(a500?.status == .ready)
        #expect(a1000?.status == .partial)
        #expect(a1200?.status == .missing)
    }

    @Test func plansAndExecutesEmulatorExportCopyAndSymlink() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("amiga-rom-export-\(UUID().uuidString)", isDirectory: true)
        let outCopy = tempDir.appendingPathComponent("whdload-copy", isDirectory: true)
        let outLink = tempDir.appendingPathComponent("whdload-link", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let src = tempDir.appendingPathComponent("kick13.rom")
        let bytes = Data(repeating: 0x34, count: 256)
        try bytes.write(to: src)

        let item = makeItem(
            destination: "kickstart/v1-3-r34-005/a500-a1000-a2000-cdtv/good/kickstart-v1-3-r34-005-1987-12-commodore-a500-a1000-a2000-cdtv-good.rom",
            source: "Kickstart v1.3 r34.005 (1987-12)(Commodore)(A500-A1000-A2000-CDTV)[!].zip",
            fileInfo: ROMFileInfo(absolutePath: src.path, byteCount: bytes.count, md5: ROMBinaryInspector.md5Hex(bytes), modifiedAt: nil)
        )

        let plan = EmulatorExporter.planExport(items: [item], preset: .whdLoad)
        #expect(plan.count == 1)
        #expect(plan.first?.targetFilename == "kick34005.A500")

        let copied = try EmulatorExporter.execute(plan: plan, destination: outCopy, mode: .copy)
        #expect(copied == 1)
        #expect(FileManager.default.fileExists(atPath: outCopy.appendingPathComponent("kick34005.A500").path))

        let linked = try EmulatorExporter.execute(plan: plan, destination: outLink, mode: .symlink)
        #expect(linked == 1)
        let attrs = try FileManager.default.attributesOfItem(atPath: outLink.appendingPathComponent("kick34005.A500").path)
        #expect(attrs[.type] as? FileAttributeType == .typeSymbolicLink)
    }

    @Test func computesByteDiffRanges() throws {
        let left = Data(repeating: 0x00, count: 64)
        var right = left
        right[10] = 0xAA
        right[11] = 0xBB
        right[40] = 0xCC

        let diff = try #require(ROMDiffEngine.buildByteDiff(left: left, right: right))
        #expect(diff.differingBytes == 3)
        #expect(diff.changedRanges.count == 2)
        #expect(diff.changedRanges[0].startOffset == 10)
        #expect(diff.changedRanges[0].length == 2)
        #expect(diff.changedRanges[1].startOffset == 40)
        #expect(diff.changedRanges[1].length == 1)
    }

    @Test func exportsScanAuditFormats() {
        let report = LocalROMScanReport(
            scannedFirmwareFiles: 3,
            matchedCatalogEntries: 1,
            skippedArchiveFiles: [ScannedROMFileSummary(url: URL(fileURLWithPath: "/tmp/a.7z"), displayName: "a.7z", md5: "", byteCount: 12)],
            unrecognizedFiles: [ScannedROMFileSummary(url: URL(fileURLWithPath: "/tmp/u.rom"), displayName: "u.rom", md5: "deadbeef", byteCount: 64)],
            checksumMismatches: []
        )

        #expect(report.exportMarkdown().contains("# Amiga ROM Explorer Scan Audit"))
        #expect(report.exportCSV().contains("category,file,size_bytes"))
        #expect(report.exportJSON().contains("\"scannedFirmwareFiles\" : 3"))
    }
}
