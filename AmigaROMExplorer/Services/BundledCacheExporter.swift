import Foundation

enum BundledCacheExporter {
    static func export(from manifestSource: URL, to outputDirectory: URL) async throws {
        let contents = try String(contentsOf: manifestSource, encoding: .utf8)
        let entries = ROMCatalogStore.deduplicate(ManifestParser.parse(contents: contents))

        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        let manifestDest = outputDirectory.appendingPathComponent("manifest.tsv")
        if manifestSource.standardizedFileURL != manifestDest.standardizedFileURL {
            try contents.write(to: manifestDest, atomically: true, encoding: .utf8)
        }

        let items = entries.map { entry -> ROMCatalogItem in
            let parsed = ROMPathParser.parse(manifest: entry)
            return ROMCatalogItem(manifest: entry, parsed: parsed, fileInfo: nil)
        }

        try await ResearchCache.shared.exportBundledResearch(for: items, to: outputDirectory)
        print("Exported \(items.count) research profiles to \(outputDirectory.path)")
    }
}