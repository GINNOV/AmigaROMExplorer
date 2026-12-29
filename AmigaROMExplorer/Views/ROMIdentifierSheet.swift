import AppKit
import SwiftUI

struct IdentifiedROMEntry: Identifiable, Sendable {
    let id = UUID()
    let displayName: String
    let sourceURL: URL
    let archiveEntryName: String?
    let inspection: ROMBinaryInspection
    let matchedCatalogID: String?
}

struct ROMIdentifierSheet: View {
    @Environment(ExplorerViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss

    let urls: [URL]

    @State private var entries: [IdentifiedROMEntry] = []
    @State private var selectedEntryID: UUID?
    @State private var isInspecting = true
    @State private var moduleQuery = ""
    @State private var errorMessage: String?

    private var selectedEntry: IdentifiedROMEntry? {
        if let selectedEntryID, let match = entries.first(where: { $0.id == selectedEntryID }) {
            return match
        }
        return entries.first
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            if isInspecting {
                ProgressView("Inspecting binary…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage {
                ContentUnavailableView("Could Not Inspect File", systemImage: "exclamationmark.triangle", description: Text(errorMessage))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let entry = selectedEntry {
                HStack(spacing: 0) {
                    if entries.count > 1 {
                        List(entries, selection: $selectedEntryID) { item in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.displayName)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                Text(item.inspection.detectedSummary)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .tag(item.id)
                        }
                        .frame(width: 220)
                        Divider()
                    }

                    ScrollView {
                        entryDetail(entry)
                            .padding(20)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                ContentUnavailableView("No Firmware Found", systemImage: "opticaldisc", description: Text("Drop a .rom, .bin, .adf, or .zip archive containing firmware."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 740, minHeight: 540)
        .background(AmigaBackground())
        .preferredColorScheme(.dark)
        .task(id: urls) {
            await inspectDroppedURLs()
        }
    }

    private var header: some View {
        HStack {
            Label("ROM Inspector", systemImage: "magnifyingglass.circle.fill")
                .font(.title3.weight(.bold))
                .foregroundStyle(AmigaTheme.heroGradient)
            Spacer()
            Button("Done") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private func entryDetail(_ entry: IdentifiedROMEntry) -> some View {
        let info = entry.inspection
        let matchedItem = entry.matchedCatalogID.flatMap { viewModel.catalog.item(withID: $0) }

        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.displayName)
                    .font(.title2.weight(.bold))
                Text(info.detectedSummary)
                    .font(.subheadline)
                    .foregroundStyle(AmigaTheme.accentCyan)
            }

            if let matchedItem {
                GlassCard {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("Catalog Match", systemImage: "checkmark.seal.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.green)
                            Text(matchedItem.displayTitle)
                                .font(.headline)
                            Text(matchedItem.manifest.destination)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Show in Catalog") {
                            viewModel.revealItemInCatalog(matchedItem)
                            dismiss()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AmigaTheme.accentOrange)
                    }
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Header & Checksums", systemImage: "cpu")
                        .font(.headline)
                        .foregroundStyle(AmigaTheme.accentOrange)

                    LabeledContent("Encoding") { Text(info.encoding.label) }
                    LabeledContent("Size") {
                        Text(ByteCountFormatter.string(fromByteCount: Int64(info.byteCount), countStyle: .file) + " (\(info.byteCount) B)")
                    }
                    if let header = info.header {
                        LabeledContent("Kickstart Version") { Text(header.versionString) }
                        LabeledContent("Exec Version") { Text("v\(header.execVersion).\(header.execRevision)") }
                        LabeledContent("ROM Layout") { Text(header.romSizeLabel) }
                    }
                    if let checksum = info.checksum {
                        LabeledContent("Native Checksum") {
                            HStack(spacing: 6) {
                                Image(systemName: checksum.isValid ? "checkmark.circle.fill" : "xmark.octagon.fill")
                                    .foregroundStyle(checksum.isValid ? .green : .red)
                                Text(checksum.isValid ? "Valid ($\(checksum.storedHex))" : "Invalid (stored $\(checksum.storedHex))")
                                    .font(.caption.monospaced())
                            }
                        }
                    }

                    Divider()

                    copyableHashRow("MD5", value: info.md5)
                    copyableHashRow("SHA-1", value: info.sha1)
                    copyableHashRow("CRC32", value: info.crc32)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !info.residents.isEmpty {
                GlassCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("Resident Modules (\(info.residents.count))", systemImage: "memorychip")
                                .font(.headline)
                                .foregroundStyle(AmigaTheme.accentMagenta)
                            Spacer()
                            TextField("Filter modules", text: $moduleQuery)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 180)
                        }

                        let filtered = filteredResidents(info.residents)
                        ForEach(filtered) { mod in
                            HStack(spacing: 10) {
                                Text(mod.addressHex)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 66, alignment: .leading)
                                Text(mod.name)
                                    .font(.caption.weight(.semibold).monospaced())
                                Text("v\(mod.version)")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(AmigaTheme.accentCyan)
                                Spacer()
                                Text(mod.type.label)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func filteredResidents(_ residents: [ROMResidentModule]) -> [ROMResidentModule] {
        let q = moduleQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return residents }
        return residents.filter {
            $0.name.lowercased().contains(q)
                || $0.idString.lowercased().contains(q)
                || $0.type.label.lowercased().contains(q)
        }
    }

    private func copyableHashRow(_ label: String, value: String) -> some View {
        LabeledContent(label) {
            HStack(spacing: 8) {
                Text(value)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                Button("Copy \(label)", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(value, forType: .string)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
            }
        }
    }

    private func inspectDroppedURLs() async {
        isInspecting = true
        errorMessage = nil
        let targetURLs = urls
        let catalogItems = viewModel.catalog.items

        let result = await Task.detached(priority: .userInitiated) { () -> ([IdentifiedROMEntry], String?) in
            let checksums = ROMChecksumIndex.loadBundled()
            var md5ToItemID: [String: String] = [:]
            for item in catalogItems {
                if let md5 = item.fileInfo?.md5 ?? checksums.md5(for: item.manifest.destination) {
                    md5ToItemID[md5.lowercased()] = item.id
                }
            }

            var found: [IdentifiedROMEntry] = []
            var firstError: String?

            for url in targetURLs {
                if url.pathExtension.lowercased() == "zip" {
                    let zipEntries = ZIPArchiveReader.extractFirmwareEntries(from: url)
                    for zipEntry in zipEntries {
                        let inspection = ROMBinaryInspector.inspect(data: zipEntry.data, fileName: zipEntry.name)
                        let matchedID = md5ToItemID[inspection.md5.lowercased()]
                        found.append(
                            IdentifiedROMEntry(
                                displayName: "\(url.lastPathComponent) → \((zipEntry.name as NSString).lastPathComponent)",
                                sourceURL: url,
                                archiveEntryName: zipEntry.name,
                                inspection: inspection,
                                matchedCatalogID: matchedID
                            )
                        )
                    }
                } else {
                    do {
                        let inspection = try ROMBinaryInspector.inspect(url: url)
                        let matchedID = md5ToItemID[inspection.md5.lowercased()]
                        found.append(
                            IdentifiedROMEntry(
                                displayName: url.lastPathComponent,
                                sourceURL: url,
                                archiveEntryName: nil,
                                inspection: inspection,
                                matchedCatalogID: matchedID
                            )
                        )
                    } catch {
                        firstError = firstError ?? error.localizedDescription
                    }
                }
            }

            return (found, found.isEmpty ? firstError : nil)
        }.value

        entries = result.0
        selectedEntryID = result.0.first?.id
        errorMessage = result.1
        isInspecting = false
    }
}
