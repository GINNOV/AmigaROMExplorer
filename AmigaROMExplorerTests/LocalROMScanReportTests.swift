import CryptoKit
import Foundation
import Testing
@testable import AmigaROMExplorer

struct LocalROMScanReportTests {
    private let kick13GoodDestination =
        "kickstart/v1-3-r34-005/a500-a1000-a2000-cdtv/good/kickstart-v1-3-r34-005-1987-12-commodore-a500-a1000-a2000-cdtv-good.rom"

    private let kick13Entry = ManifestEntry(
        source: "Kickstart v1.3 r34.005 (1987-12)(Commodore)(A500-A1000-A2000-CDTV)[!].zip",
        destination: "kickstart/v1-3-r34-005/a500-a1000-a2000-cdtv/good/kickstart-v1-3-r34-005-1987-12-commodore-a500-a1000-a2000-cdtv-good.rom",
        status: .moved
    )

    private func md5Hex(_ data: Data) -> String {
        Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    @Test @MainActor func summaryIncludesSkippedArchiveAndUnrecognizedFiles() async throws {
        let tempRoot = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let goodBytes = Data(repeating: 0x13, count: 512)
        try goodBytes.write(to: tempRoot.appendingPathComponent("kick13.rom"))
        try Data([0x00, 0x01, 0x02, 0x03]).write(to: tempRoot.appendingPathComponent("aros.rom.bin"))
        try Data([0x50, 0x4B, 0x03, 0x04]).write(to: tempRoot.appendingPathComponent("kick13.rom.zip"))

        let report = try await scanReport(
            at: tempRoot,
            entries: [kick13Entry],
            checksums: ROMChecksumIndex(md5ByDestination: [kick13GoodDestination: md5Hex(goodBytes)])
        )

        #expect(report.scannedFirmwareFiles == 2)
        #expect(report.matchedCatalogEntries == 1)
        #expect(report.skippedArchiveFiles.count == 1)
        #expect(report.unrecognizedFiles.count == 1)
        #expect(report.summaryLine.contains("skipped archive"))
        #expect(report.summaryLine.contains("unrecognized"))
    }

    @Test @MainActor func wrongKickstartDumpReportedAsChecksumMismatch() async throws {
        let tempRoot = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        try Data(repeating: 0xFF, count: 1024).write(to: tempRoot.appendingPathComponent("kick13.rom"))

        let report = try await scanReport(
            at: tempRoot,
            entries: [kick13Entry],
            checksums: ROMChecksumIndex(md5ByDestination: [kick13GoodDestination: md5Hex(Data(repeating: 0x13, count: 1024))])
        )

        #expect(report.checksumMismatches.count == 1)
        #expect(report.checksumMismatches.first?.file.displayName == "kick13.rom")
        #expect(report.checksumMismatches.first?.hint.localizedCaseInsensitiveContains("kickstart v1.3") == true)
        #expect(report.summaryLine.contains("checksum mismatch"))
    }

    @Test func summaryLineFormatsCounts() {
        let report = LocalROMScanReport(
            scannedFirmwareFiles: 18,
            matchedCatalogEntries: 9,
            skippedArchiveFiles: [
                ScannedROMFileSummary(url: URL(fileURLWithPath: "/tmp/a.7z"), displayName: "a.7z", md5: "", byteCount: 0)
            ],
            unrecognizedFiles: [
                ScannedROMFileSummary(url: URL(fileURLWithPath: "/tmp/aros.bin"), displayName: "aros.bin", md5: "abc", byteCount: 10),
                ScannedROMFileSummary(url: URL(fileURLWithPath: "/tmp/v314.rom"), displayName: "v314.rom", md5: "def", byteCount: 10)
            ],
            checksumMismatches: [
                ChecksumMismatchSummary(
                    file: ScannedROMFileSummary(url: URL(fileURLWithPath: "/tmp/kick13.rom"), displayName: "kick13.rom", md5: "111", byteCount: 10),
                    hint: "Looks like Kickstart v1.3",
                    expectedMD5: "222",
                    catalogDestination: kick13GoodDestination
                ),
                ChecksumMismatchSummary(
                    file: ScannedROMFileSummary(url: URL(fileURLWithPath: "/tmp/kick12.rom"), displayName: "kick12.rom", md5: "333", byteCount: 10),
                    hint: "Looks like Kickstart v1.2",
                    expectedMD5: "444",
                    catalogDestination: nil
                )
            ]
        )

        #expect(report.summaryLine == "Scanned 18 files · 9 matched catalog entries · 2 checksum mismatches · 2 unrecognized · 1 skipped archive")
    }

    @MainActor
    @Test func duplicateLooseAndZippedCopiesPreferLooseWithoutFalseIssues() async throws {
        let root = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: root) }

        let romBytes = Data(repeating: 0x5A, count: 256)
        let looseURL = root.appendingPathComponent("kick13.rom")
        try romBytes.write(to: looseURL)

        let zipURL = root.appendingPathComponent("kick13.zip")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        proc.currentDirectoryURL = root
        proc.arguments = ["-q", zipURL.lastPathComponent, "kick13.rom"]
        try proc.run()
        proc.waitUntilExit()
        #expect(proc.terminationStatus == 0)

        let md5 = ROMBinaryInspector.md5Hex(romBytes)
        let destination = "kickstart/v1-3-r34-005/a500/good/kick13.rom"
        let entry = ManifestEntry(source: "kick13.zip", destination: destination, status: .moved)
        let checksums = ROMChecksumIndex(md5ByDestination: [destination: md5])

        let store = ROMCatalogStore(
            localFirmwareDirectory: root,
            manifestLoader: { [entry] },
            checksumLoader: { checksums }
        )
        await store.reloadAsync()

        let report = try #require(store.localScanReport)
        #expect(report.matchedCatalogEntries == 1)
        #expect(report.unrecognizedFiles.isEmpty)
        #expect(report.checksumMismatches.isEmpty)
        #expect(report.skippedArchiveFiles.isEmpty)
        #expect(store.items.first?.fileInfo?.archiveEntryName == nil)
        #expect(store.items.first?.fileInfo.map { URL(fileURLWithPath: $0.absolutePath).lastPathComponent } == "kick13.rom")
    }

    @MainActor
    @Test func pairsEvenAndOddSplitChipsToMatchCombinedCatalogEntry() async throws {
        let root = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: root) }

        var combined = Data(count: 524_288)
        combined[0] = 0x11; combined[1] = 0x14
        combined[12] = 0x00; combined[13] = 40
        combined[14] = 0x00; combined[15] = 55
        combined[0x100] = 0x5A
        let validCombined = try ROMWorkshopEngine.repairAmigaChecksum(combined)
        let pair = try ROMWorkshopEngine.split32BitToHILO(validCombined)

        try pair.hi.write(to: root.appendingPathComponent("Kickstart - EVEN (USA, Europe) (v3.1 Rev 40.055) (Beta) (A3000).rom"))
        try pair.lo.write(to: root.appendingPathComponent("Kickstart - ODD (USA, Europe) (v3.1 Rev 40.055) (Beta) (A3000).rom"))

        let destination = "kickstart/v3-1-r40-055/a3000/beta/kick31.rom"
        let entry = ManifestEntry(source: "kick31.zip", destination: destination, status: .moved)
        let checksums = ROMChecksumIndex(md5ByDestination: [destination: md5Hex(validCombined)])

        let report = try await scanReport(at: root, entries: [entry], checksums: checksums)
        #expect(report.matchedCatalogEntries == 1)
        #expect(report.validUnlistedFiles.isEmpty)
        #expect(report.unrecognizedFiles.isEmpty)
        #expect(report.checksumMismatches.isEmpty)
    }

    @MainActor
    @Test func matchesByteSwappedROMViaAlternateMD5() async throws {
        let root = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: root) }

        var rom = Data(count: 524_288)
        rom[0] = 0x11; rom[1] = 0x14
        rom[12] = 0x00; rom[13] = 40
        rom[14] = 0x00; rom[15] = 68
        let validROM = try ROMWorkshopEngine.repairAmigaChecksum(rom)
        let swappedROM = ROMWorkshopEngine.byteSwap16(validROM)
        try swappedROM.write(to: root.appendingPathComponent("kick31-swapped.rom"))

        let destination = "kickstart/v3-1-r40-068/a1200/good/kick31.rom"
        let entry = ManifestEntry(source: "kick31.zip", destination: destination, status: .moved)
        let checksums = ROMChecksumIndex(md5ByDestination: [destination: md5Hex(validROM)])

        let report = try await scanReport(at: root, entries: [entry], checksums: checksums)
        #expect(report.matchedCatalogEntries == 1)
        #expect(report.validUnlistedFiles.isEmpty)
        #expect(report.unrecognizedFiles.isEmpty)
        #expect(report.checksumMismatches.isEmpty)
    }

    @MainActor
    @Test func classifiesValidUnlistedKickstartInsteadOfChecksumMismatch() async throws {
        let root = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: root) }

        var rom = Data(count: 524_288)
        rom[0] = 0x11; rom[1] = 0x14
        rom[12] = 0x00; rom[13] = 46
        rom[14] = 0x00; rom[15] = 143
        let validUnlisted = try ROMWorkshopEngine.repairAmigaChecksum(rom)
        try validUnlisted.write(to: root.appendingPathComponent("kick314-custom.rom"))

        let report = try await scanReport(
            at: root,
            entries: [kick13Entry],
            checksums: ROMChecksumIndex(md5ByDestination: [kick13GoodDestination: md5Hex(Data(repeating: 0x13, count: 1024))])
        )
        #expect(report.matchedCatalogEntries == 0)
        #expect(report.checksumMismatches.isEmpty)
        #expect(report.unrecognizedFiles.isEmpty)
        #expect(report.validUnlistedFiles.count == 1)
        #expect(report.validUnlistedFiles.first?.detail?.contains("v46.143") == true)
    }

    private func makeTempFolder() throws -> URL {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("amiga-rom-explorer-scan-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        return tempRoot
    }

    @MainActor
    private func scanReport(
        at root: URL,
        entries: [ManifestEntry],
        checksums: ROMChecksumIndex
    ) async throws -> LocalROMScanReport {
        let store = ROMCatalogStore(
            localFirmwareDirectory: root,
            manifestLoader: { entries },
            checksumLoader: { checksums }
        )
        await store.reloadAsync()
        return try #require(store.localScanReport)
    }
}
