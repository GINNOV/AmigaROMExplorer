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

    @Test func extractsADFAndWHDLoadMachineExtensionsFromZip() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let adfContent = Data(repeating: 0x41, count: 512)
        let whdContent = Data(repeating: 0x42, count: 512)
        try adfContent.write(to: dir.appendingPathComponent("beta.adf"))
        try whdContent.write(to: dir.appendingPathComponent("kick34005.A500"))
        try Data("skip".utf8).write(to: dir.appendingPathComponent("notes.txt"))

        let zipURL = dir.appendingPathComponent("bundle.zip")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        proc.currentDirectoryURL = dir
        proc.arguments = ["-q", zipURL.lastPathComponent, "beta.adf", "kick34005.A500", "notes.txt"]
        try proc.run()
        proc.waitUntilExit()
        #expect(proc.terminationStatus == 0)

        let entries = ZIPArchiveReader.extractFirmwareEntries(from: zipURL)
        let names = Set(entries.map(\.name))
        #expect(names == ["beta.adf", "kick34005.A500"])
        #expect(entries.first(where: { $0.name == "beta.adf" })?.data == adfContent)
        #expect(entries.first(where: { $0.name == "kick34005.A500" })?.data == whdContent)
    }

    @Test func returnsEmptyForCorruptOrNonROMZip() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let dummyZip = dir.appendingPathComponent("dummy.zip")
        try Data([0x50, 0x4B, 0x03, 0x04, 0x00]).write(to: dummyZip)
        #expect(ZIPArchiveReader.extractFirmwareEntries(from: dummyZip).isEmpty)
    }
}
