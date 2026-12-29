import CryptoKit
import Foundation
import Testing
@testable import AmigaROMExplorer

@MainActor
struct ROMCatalogStoreTests {
    private func md5Hex(_ data: Data) -> String {
        Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    @Test func flatFolderIncreasesInstalledCount() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("amiga-rom-explorer-catalog-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let fixtures: [(entry: ManifestEntry, alias: String, byte: UInt8)] = [
            (
                ManifestEntry(
                    source: "Kickstart v1.2 r33.180 (1986-10)(Commodore)(A500-A1000-A2000)[!].zip",
                    destination: "kickstart/v1-2-r33-180/a500-a1000-a2000/good/kickstart-v1-2-r33-180-1986-10-commodore-a500-a1000-a2000-good.rom",
                    status: .moved
                ),
                "kick12.rom",
                0x12
            ),
            (
                ManifestEntry(
                    source: "Kickstart v1.3 r34.005 (1987-12)(Commodore)(A500-A1000-A2000-CDTV)[!].zip",
                    destination: "kickstart/v1-3-r34-005/a500-a1000-a2000-cdtv/good/kickstart-v1-3-r34-005-1987-12-commodore-a500-a1000-a2000-cdtv-good.rom",
                    status: .moved
                ),
                "kick13.rom",
                0x13
            ),
            (
                ManifestEntry(
                    source: "Amiga 1000 ROM Bootstrap (1985)(Commodore)(A1000)[!].zip",
                    destination: "bootstrap/a1000/good/amiga-1000-rom-bootstrap-1985-commodore-a1000-good.rom",
                    status: .moved
                ),
                "Kickstart Bootstrap (1985)(Commodore)(A1000).rom",
                0xA1
            )
        ]

        var md5Map: [String: String] = [:]
        for fixture in fixtures {
            let data = Data(repeating: fixture.byte, count: 256)
            try data.write(to: tempRoot.appendingPathComponent(fixture.alias))
            md5Map[fixture.entry.destination] = md5Hex(data)
        }

        let entries = fixtures.map(\.entry)
        let checksumMap = md5Map
        let store = ROMCatalogStore(
            localFirmwareDirectory: tempRoot,
            manifestLoader: { entries },
            checksumLoader: { ROMChecksumIndex(md5ByDestination: checksumMap) }
        )
        await store.reloadAsync()

        #expect(store.installedCount == 3)
        let report = try #require(store.localScanReport)
        #expect(report.scannedFirmwareFiles == 3)
        #expect(report.matchedCatalogEntries == 3)
        #expect(report.summaryLine.contains("matched catalog"))
    }

    @Test func deduplicatesSameContentEntriesAndPreservesUniqueIDs() async {
        let dest = "kickstart/v1-3-r34-005/a500-a1000-a2000-cdtv/good/kickstart-v1-3-r34-005-1987-12-commodore-a500-a1000-a2000-cdtv-good.rom"
        let duplicate = ManifestEntry(source: "dup.rom", destination: dest, status: .duplicateSameContent)
        let primary = ManifestEntry(source: "primary.zip", destination: dest, status: .moved)

        let store = ROMCatalogStore(
            localFirmwareDirectory: nil,
            manifestLoader: { [duplicate, primary] },
            checksumLoader: { ROMChecksumIndex(md5ByDestination: [:]) }
        )
        await store.reloadAsync()

        #expect(store.items.count == 1)
        #expect(store.items.first?.manifest.status == .moved)
        #expect(store.items.first?.manifest.source == "primary.zip")
    }

    @Test func synchronousReloadCompletesWithoutSelfCancellation() async {
        let entry = ManifestEntry(
            source: "Kickstart v1.3 r34.005 (1987-12)(Commodore)(A500)[!].zip",
            destination: "kickstart/v1-3-r34-005/a500/good/kickstart.rom",
            status: .moved
        )
        let store = ROMCatalogStore(
            localFirmwareDirectory: nil,
            manifestLoader: { [entry] },
            checksumLoader: { ROMChecksumIndex(md5ByDestination: [:]) }
        )

        store.reload()

        let deadline = Date().addingTimeInterval(3)
        while store.isLoading && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }

        #expect(!store.isLoading)
        #expect(store.items.count == 1)
    }
}
