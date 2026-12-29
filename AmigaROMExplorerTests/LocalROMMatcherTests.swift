import CryptoKit
import Foundation
import Testing
@testable import AmigaROMExplorer

struct LocalROMMatcherTests {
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

    private func makeTempRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("amiga-rom-explorer-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    @Test func checksumIndexLoadsBundledEntries() {
        let index = ROMChecksumIndex.loadBundled()
        #expect(index.md5(for: kick13GoodDestination) == "82a21c1890cae844b3df741f2762d48d")
    }

    @Test func matchesExactStructuredPathWithValidChecksum() throws {
        let tempRoot = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let romBytes = Data(repeating: 0x13, count: 1024)
        let exactURL = tempRoot.appendingPathComponent(kick13GoodDestination)
        try FileManager.default.createDirectory(at: exactURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try romBytes.write(to: exactURL)

        let checksums = ROMChecksumIndex(md5ByDestination: [kick13GoodDestination: md5Hex(romBytes)])
        let localIndex = LocalROMIndex.build(root: tempRoot)
        let matched = LocalROMMatcher.match(
            entry: kick13Entry,
            localRoot: tempRoot,
            index: localIndex,
            checksums: checksums
        )

        #expect(matched?.standardizedFileURL == exactURL.standardizedFileURL)
    }

    @Test func rejectsExactStructuredPathWithWrongChecksum() throws {
        let tempRoot = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let wrongBytes = Data(repeating: 0xAA, count: 1024)
        let exactURL = tempRoot.appendingPathComponent(kick13GoodDestination)
        try FileManager.default.createDirectory(at: exactURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try wrongBytes.write(to: exactURL)

        let expectedMD5 = md5Hex(Data(repeating: 0x13, count: 1024))
        let checksums = ROMChecksumIndex(md5ByDestination: [kick13GoodDestination: expectedMD5])
        let localIndex = LocalROMIndex.build(root: tempRoot)
        let matched = LocalROMMatcher.match(
            entry: kick13Entry,
            localRoot: tempRoot,
            index: localIndex,
            checksums: checksums
        )

        #expect(matched == nil)
    }

    @Test func matchesFlatFolderByChecksum() throws {
        let tempRoot = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let romBytes = Data(repeating: 0x42, count: 512)
        let flatROM = tempRoot.appendingPathComponent("kick13.rom")
        try romBytes.write(to: flatROM)

        let checksums = ROMChecksumIndex(md5ByDestination: [kick13GoodDestination: md5Hex(romBytes)])
        let localIndex = LocalROMIndex.build(root: tempRoot)
        #expect(localIndex.files.count == 1)
        #expect(localIndex.files.first?.md5 == checksums.md5(for: kick13GoodDestination))

        let matched = LocalROMMatcher.match(
            entry: kick13Entry,
            localRoot: tempRoot,
            index: localIndex,
            checksums: checksums
        )

        #expect(matched?.standardizedFileURL == flatROM.standardizedFileURL)
    }

    @Test func matchesTOSECStyleFilenameByChecksum() throws {
        let tempRoot = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let romBytes = Data(repeating: 0x77, count: 512)
        let flatROM = tempRoot.appendingPathComponent(
            "Kickstart - 315093-02 (USA, Europe) (v1.3 Rev 34.005) (A500, A2000).rom"
        )
        try romBytes.write(to: flatROM)

        let checksums = ROMChecksumIndex(md5ByDestination: [kick13GoodDestination: md5Hex(romBytes)])
        let localIndex = LocalROMIndex.build(root: tempRoot)
        let matched = LocalROMMatcher.match(
            entry: kick13Entry,
            localRoot: tempRoot,
            index: localIndex,
            checksums: checksums
        )

        #expect(matched?.standardizedFileURL == flatROM.standardizedFileURL)
    }

    @Test func shortFilenamesDoNotFalselyMatchAliases() throws {
        let tempRoot = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        try Data(repeating: 0x01, count: 64).write(to: tempRoot.appendingPathComponent("kick.rom"))
        try Data(repeating: 0x02, count: 64).write(to: tempRoot.appendingPathComponent("1.rom"))

        let localIndex = LocalROMIndex.build(root: tempRoot)
        let checksums = ROMChecksumIndex(md5ByDestination: [:])

        let matched = LocalROMMatcher.match(
            entry: kick13Entry,
            localRoot: tempRoot,
            index: localIndex,
            checksums: checksums
        )

        #expect(matched == nil)
    }

    @Test func normalizeNameStripsNoIntroTags() {
        let normalized = LocalROMIndex.normalizeName(
            "Kickstart v1.3 r34.005 (1987-12)(Commodore)(A500-A1000-A2000-CDTV)[!].zip"
        )
        #expect(normalized.contains("kickstart"))
        #expect(!normalized.contains("["))
    }
}
