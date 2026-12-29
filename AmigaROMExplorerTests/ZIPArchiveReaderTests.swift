import Foundation
import Testing
@testable import AmigaROMExplorer

struct ZIPArchiveReaderTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("amiga-rom-zip-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func extractsStoredAndDeflatedROMEntries() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let romContent = Data((0..<2048).map { UInt8($0 & 0xFF) })
        let romFile = dir.appendingPathComponent("kick13.rom")
        try romContent.write(to: romFile)

        let readmeFile = dir.appendingPathComponent("readme.txt")
        try Data("ignore me".utf8).write(to: readmeFile)

        let zipURL = dir.appendingPathComponent("kick13.zip")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        proc.currentDirectoryURL = dir
        proc.arguments = ["-q", zipURL.lastPathComponent, "kick13.rom", "readme.txt"]
        try proc.run()
        proc.waitUntilExit()
        #expect(proc.terminationStatus == 0)

        let entries = ZIPArchiveReader.extractFirmwareEntries(from: zipURL)
        #expect(entries.count == 1)
        #expect(entries.first?.name == "kick13.rom")
        #expect(entries.first?.data == romContent)
    }

    @Test func returnsEmptyForCorruptOrNonROMZip() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let dummyZip = dir.appendingPathComponent("dummy.zip")
        try Data([0x50, 0x4B, 0x03, 0x04, 0x00]).write(to: dummyZip)
        #expect(ZIPArchiveReader.extractFirmwareEntries(from: dummyZip).isEmpty)
    }
}
