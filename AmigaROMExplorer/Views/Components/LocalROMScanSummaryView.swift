import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct LocalROMScanSummaryView: View {
    let report: LocalROMScanReport
    var showMatchedCount: Bool = true
    var onInspect: ((URL) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(report.summaryLine)
                    .font(.subheadline)
                    .foregroundStyle(AmigaTheme.accentOrange)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Menu("Export Report", systemImage: "square.and.arrow.up") {
                    Button("Markdown (.md)") { export(content: report.exportMarkdown(), ext: "md") }
                    Button("CSV (.csv)") { export(content: report.exportCSV(), ext: "csv") }
                    Button("JSON (.json)") { export(content: report.exportJSON(), ext: "json") }
                }
                .menuStyle(.borderlessButton)
                .font(.caption)
            }

            if showMatchedCount {
                Text("\(report.matchedCatalogEntries) catalog \(report.matchedCatalogEntries == 1 ? "entry" : "entries") linked to files on disk")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if report.hasIssues {
                issueSections
            } else if report.scannedFirmwareFiles > 0 {
                Label("All scanned ROM files matched the reference catalog.", systemImage: "checkmark.seal")
                    .font(.caption)
                    .foregroundStyle(.green)
            }
        }
    }

    @ViewBuilder
    private var issueSections: some View {
        if !report.checksumMismatches.isEmpty {
            issueSection(
                title: "Checksum mismatches",
                symbol: "exclamationmark.triangle.fill",
                tint: .orange
            ) {
                ForEach(report.checksumMismatches) { mismatch in
                    mismatchRow(mismatch)
                }
            }
        }

        if !report.validUnlistedFiles.isEmpty {
            issueSection(
                title: "Valid ROMs not in catalog",
                symbol: "checkmark.circle.fill",
                tint: .green
            ) {
                ForEach(report.validUnlistedFiles) { file in
                    fileRow(file, detail: file.detail ?? "Valid ROM image not listed in the reference catalog")
                }
            }
        }

        if !report.unrecognizedFiles.isEmpty {
            issueSection(
                title: "Unrecognized files",
                symbol: "questionmark.folder.fill",
                tint: AmigaTheme.accentCyan
            ) {
                ForEach(report.unrecognizedFiles) { file in
                    fileRow(file, detail: file.detail ?? "Not in the reference catalog")
                }
            }
        }

        if !report.skippedArchiveFiles.isEmpty {
            issueSection(
                title: "Skipped archives",
                symbol: "doc.zipper",
                tint: .secondary
            ) {
                ForEach(report.skippedArchiveFiles) { file in
                    fileRow(file, detail: "Extract before scanning")
                }
            }
        }
    }

    private func issueSection<Content: View>(
        title: String,
        symbol: String,
        tint: Color,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .padding(.top, 6)
        } label: {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
        }
    }

    private func mismatchRow(_ mismatch: ChecksumMismatchSummary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(mismatch.file.displayName)
                .font(.caption.weight(.semibold))
                .textSelection(.enabled)

            Text(mismatch.hint)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let expected = mismatch.expectedMD5 {
                Text("Expected MD5: \(expected)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            Text("Found MD5: \(mismatch.file.md5)")
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(AmigaTheme.cardFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func fileRow(_ file: ScannedROMFileSummary, detail: String) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(file.displayName)
                    .font(.caption.weight(.semibold))
                    .textSelection(.enabled)

                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if !file.md5.isEmpty {
                    Text("MD5: \(file.md5)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            Spacer(minLength: 0)
            if let onInspect {
                Button("Inspect") {
                    onInspect(file.url)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(AmigaTheme.cardFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func export(content: String, ext: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "amiga-rom-scan-audit.\(ext)"
        panel.allowedContentTypes = [UTType(filenameExtension: ext) ?? .plainText]
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            try? content.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}