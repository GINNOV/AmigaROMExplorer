import Foundation

enum EmulatorPreset: String, CaseIterable, Identifiable, Sendable {
    case vAmiga
    case fsUAE
    case amiberry
    case retroArch
    case whdLoad

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vAmiga: "vAmiga"
        case .fsUAE: "FS-UAE"
        case .amiberry: "Amiberry"
        case .retroArch: "RetroArch (PUAE)"
        case .whdLoad: "WHDLoad (Devs:Kickstarts)"
        }
    }

    var description: String {
        switch self {
        case .vAmiga: "Standard Kickstart & extension naming for vAmiga."
        case .fsUAE: "Clean Kickstart names for FS-UAE Kickstarts folder."
        case .amiberry: "Standard WHDLoad/Amiberry Kickstart filenames."
        case .retroArch: "PUAE core expected filenames for RetroArch system/."
        case .whdLoad: "Exact Devs:Kickstarts names required by WHDLoad slaves."
        }
    }
}

enum ExportLinkMode: String, CaseIterable, Identifiable, Sendable {
    case copy
    case symlink

    var id: String { rawValue }

    var title: String {
        switch self {
        case .copy: "Copy files"
        case .symlink: "Create symlinks"
        }
    }
}

struct EmulatorExportPlanItem: Identifiable, Hashable, Sendable {
    let sourceItem: ROMCatalogItem
    let sourceURL: URL
    let archiveEntryName: String?
    let targetFilename: String
    let note: String

    var id: String { "\(targetFilename)-\(sourceItem.id)" }
}

enum EmulatorExporter {
    private struct MappingRule {
        let targetFilename: String
        let note: String
        let destinationContains: String
        let preferGood: Bool
    }

    static func planExport(items: [ROMCatalogItem], preset: EmulatorPreset) -> [EmulatorExportPlanItem] {
        let onDisk = items.filter(\.isOnDisk)
        var plan: [EmulatorExportPlanItem] = []

        for rule in mappingRules(for: preset) {
            let candidates = onDisk.filter { $0.manifest.destination.lowercased().contains(rule.destinationContains) }
            guard let chosen = (rule.preferGood ? candidates.first(where: { $0.parsed.dumpQuality == .good }) : nil) ?? candidates.first,
                  let info = chosen.fileInfo else {
                continue
            }
            plan.append(
                EmulatorExportPlanItem(
                    sourceItem: chosen,
                    sourceURL: URL(fileURLWithPath: info.absolutePath),
                    archiveEntryName: info.archiveEntryName,
                    targetFilename: rule.targetFilename,
                    note: rule.note
                )
            )
        }

        return plan
    }

    static func execute(plan: [EmulatorExportPlanItem], destination: URL, mode: ExportLinkMode) throws -> Int {
        let manager = FileManager.default
        try manager.createDirectory(at: destination, withIntermediateDirectories: true)

        var exported = 0
        for entry in plan {
            let targetURL = destination.appendingPathComponent(entry.targetFilename)
            if manager.fileExists(atPath: targetURL.path) {
                try manager.removeItem(at: targetURL)
            }

            if let archiveEntryName = entry.archiveEntryName {
                // Always extract & copy when source lives inside a ZIP archive.
                guard let data = ZIPArchiveReader.extractEntry(named: archiveEntryName, from: entry.sourceURL) else {
                    continue
                }
                try data.write(to: targetURL, options: .atomic)
            } else {
                switch mode {
                case .copy:
                    try manager.copyItem(at: entry.sourceURL, to: targetURL)
                case .symlink:
                    try manager.createSymbolicLink(at: targetURL, withDestinationURL: entry.sourceURL)
                }
            }
            exported += 1
        }
        return exported
    }

    private static func mappingRules(for preset: EmulatorPreset) -> [MappingRule] {
        switch preset {
        case .whdLoad:
            return [
                MappingRule(targetFilename: "kick33180.A500", note: "Kickstart 1.2 (OCS)", destinationContains: "kickstart/v1-2-r33-180/", preferGood: true),
                MappingRule(targetFilename: "kick34005.A500", note: "Kickstart 1.3 (OCS)", destinationContains: "kickstart/v1-3-r34-005/", preferGood: true),
                MappingRule(targetFilename: "kick37175.A500", note: "Kickstart 2.04 (A500+)", destinationContains: "kickstart/v2-04-r37-175/a500plus/", preferGood: true),
                MappingRule(targetFilename: "kick40063.A600", note: "Kickstart 3.1 (A500/A600/A2000)", destinationContains: "kickstart/v3-1-r40-063/a500-a600-a2000/", preferGood: true),
                MappingRule(targetFilename: "kick40068.A1200", note: "Kickstart 3.1 (A1200)", destinationContains: "kickstart/v3-1-r40-068/a1200/", preferGood: true),
                MappingRule(targetFilename: "kick40068.A4000", note: "Kickstart 3.1 (A4000)", destinationContains: "kickstart/v3-1-r40-068/a4000/", preferGood: true)
            ]
        case .retroArch:
            return [
                MappingRule(targetFilename: "kick33180.A500", note: "Kickstart 1.2 (A500)", destinationContains: "kickstart/v1-2-r33-180/", preferGood: true),
                MappingRule(targetFilename: "kick34005.A500", note: "Kickstart 1.3 (A500)", destinationContains: "kickstart/v1-3-r34-005/", preferGood: true),
                MappingRule(targetFilename: "kick37175.A500", note: "Kickstart 2.04 (A500+)", destinationContains: "kickstart/v2-04-r37-175/a500plus/", preferGood: true),
                MappingRule(targetFilename: "kick40063.A600", note: "Kickstart 3.1 (A600)", destinationContains: "kickstart/v3-1-r40-063/a500-a600-a2000/", preferGood: true),
                MappingRule(targetFilename: "kick40068.A1200", note: "Kickstart 3.1 (A1200)", destinationContains: "kickstart/v3-1-r40-068/a1200/", preferGood: true),
                MappingRule(targetFilename: "kick40068.A4000", note: "Kickstart 3.1 (A4000)", destinationContains: "kickstart/v3-1-r40-068/a4000/", preferGood: true),
                MappingRule(targetFilename: "kick40060.CD32", note: "Kickstart 3.1 (CD32)", destinationContains: "kickstart/v3-1-r40-060/cd32/", preferGood: true),
                MappingRule(targetFilename: "kick40060.CD32.ext", note: "CD32 Extended ROM", destinationContains: "extended-rom/cd32/r40-60/", preferGood: false)
            ]
        case .vAmiga:
            return [
                MappingRule(targetFilename: "kick12.rom", note: "Kickstart 1.2 (OCS)", destinationContains: "kickstart/v1-2-r33-180/", preferGood: true),
                MappingRule(targetFilename: "kick13.rom", note: "Kickstart 1.3 (OCS)", destinationContains: "kickstart/v1-3-r34-005/", preferGood: true),
                MappingRule(targetFilename: "kick204.rom", note: "Kickstart 2.04 (A500+)", destinationContains: "kickstart/v2-04-r37-175/a500plus/", preferGood: true),
                MappingRule(targetFilename: "kick205.rom", note: "Kickstart 2.05 (A600)", destinationContains: "kickstart/v2-05-r37-350/", preferGood: true),
                MappingRule(targetFilename: "kick31-a500.rom", note: "Kickstart 3.1 (A500/A600/A2000)", destinationContains: "kickstart/v3-1-r40-063/a500-a600-a2000/", preferGood: true),
                MappingRule(targetFilename: "kick31-a1200.rom", note: "Kickstart 3.1 (A1200)", destinationContains: "kickstart/v3-1-r40-068/a1200/", preferGood: true)
            ]
        case .fsUAE, .amiberry:
            return [
                MappingRule(targetFilename: "Kickstart 1.2 (A500).rom", note: "Kickstart 1.2 r33.180", destinationContains: "kickstart/v1-2-r33-180/", preferGood: true),
                MappingRule(targetFilename: "Kickstart 1.3 (A500).rom", note: "Kickstart 1.3 r34.005", destinationContains: "kickstart/v1-3-r34-005/", preferGood: true),
                MappingRule(targetFilename: "Kickstart 2.04 (A500+).rom", note: "Kickstart 2.04 r37.175", destinationContains: "kickstart/v2-04-r37-175/a500plus/", preferGood: true),
                MappingRule(targetFilename: "Kickstart 2.05 (A600).rom", note: "Kickstart 2.05 r37.350", destinationContains: "kickstart/v2-05-r37-350/", preferGood: true),
                MappingRule(targetFilename: "Kickstart 3.1 (A500-A600-A2000).rom", note: "Kickstart 3.1 r40.063", destinationContains: "kickstart/v3-1-r40-063/a500-a600-a2000/", preferGood: true),
                MappingRule(targetFilename: "Kickstart 3.1 (A1200).rom", note: "Kickstart 3.1 r40.068", destinationContains: "kickstart/v3-1-r40-068/a1200/", preferGood: true),
                MappingRule(targetFilename: "Kickstart 3.1 (A3000).rom", note: "Kickstart 3.1 r40.068", destinationContains: "kickstart/v3-1-r40-068/a3000/", preferGood: true),
                MappingRule(targetFilename: "Kickstart 3.1 (A4000).rom", note: "Kickstart 3.1 r40.068", destinationContains: "kickstart/v3-1-r40-068/a4000/", preferGood: true),
                MappingRule(targetFilename: "Kickstart 3.1 (CD32).rom", note: "Kickstart 3.1 r40.060", destinationContains: "kickstart/v3-1-r40-060/cd32/", preferGood: true),
                MappingRule(targetFilename: "CD32 Extended ROM (r40.60).rom", note: "CD32 Extended ROM", destinationContains: "extended-rom/cd32/r40-60/", preferGood: false),
                MappingRule(targetFilename: "CDTV Extended ROM (v1.0).rom", note: "CDTV Extended ROM", destinationContains: "extended-rom/cdtv/v1-0/good/", preferGood: true)
            ]
        }
    }
}
