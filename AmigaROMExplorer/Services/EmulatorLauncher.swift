import AppKit
import Foundation

struct InstalledEmulator: Identifiable, Hashable, Sendable {
    let name: String
    let appURL: URL
    var id: String { appURL.path }
}

enum EmulatorLauncher {
    private static let candidates: [(name: String, path: String)] = [
        ("vAmiga", "/Applications/vAmiga.app"),
        ("FS-UAE", "/Applications/FS-UAE.app"),
        ("FS-UAE Launcher", "/Applications/FS-UAE Launcher.app"),
        ("Amiberry", "/Applications/Amiberry.app")
    ]

    static func installedEmulators() -> [InstalledEmulator] {
        let manager = FileManager.default
        return candidates.compactMap { candidate in
            guard manager.fileExists(atPath: candidate.path) else { return nil }
            return InstalledEmulator(name: candidate.name, appURL: URL(fileURLWithPath: candidate.path))
        }
    }

    static func stageAndLaunch(romData: Data, fileName: String, emulator: InstalledEmulator? = nil) throws -> String {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AmigaROMExplorer-Test", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let sanitized = fileName.isEmpty ? "custom-kickstart.rom" : fileName
        let testURL = dir.appendingPathComponent(sanitized)
        try romData.write(to: testURL, options: .atomic)

        if let target = emulator ?? installedEmulators().first {
            let config = NSWorkspace.OpenConfiguration()
            NSWorkspace.shared.open([testURL], withApplicationAt: target.appURL, configuration: config)
            return "Launched \(target.name) with \(sanitized)."
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([testURL])
            return "No Amiga emulator found in /Applications — revealed \(sanitized) in Finder."
        }
    }
}
