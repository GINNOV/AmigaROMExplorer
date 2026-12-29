import SwiftUI

struct ROMCompareView: View {
    @Environment(ExplorerViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss

    @State private var leftID: String
    @State private var rightID: String
    @State private var report: ROMDiffReport?
    @State private var isComparing = false

    init(initialLeft: ROMCatalogItem?, catalog: [ROMCatalogItem]) {
        let left = initialLeft ?? catalog.first
        let right = catalog.first { $0.id != left?.id } ?? left
        _leftID = State(initialValue: left?.id ?? "")
        _rightID = State(initialValue: right?.id ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Compare ROMs", systemImage: "arrow.left.arrow.right.square.fill")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(AmigaTheme.heroGradient)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            HStack(spacing: 12) {
                Picker("Left", selection: $leftID) {
                    ForEach(viewModel.catalog.items) { item in
                        Text(item.displayTitle).tag(item.id)
                    }
                }
                .labelsHidden()

                Image(systemName: "arrow.left.arrow.right")
                    .foregroundStyle(.secondary)

                Picker("Right", selection: $rightID) {
                    ForEach(viewModel.catalog.items) { item in
                        Text(item.displayTitle).tag(item.id)
                    }
                }
                .labelsHidden()
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)

            Divider()

            if isComparing {
                ProgressView("Comparing ROMs…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let report {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        metadataSection(report)
                        if let byteDiff = report.byteDiff {
                            byteDiffSection(byteDiff)
                        }
                        if !report.residentDiffs.isEmpty {
                            residentDiffSection(report.residentDiffs)
                        }
                    }
                    .padding(20)
                }
            } else {
                ContentUnavailableView("Select Two ROMs", systemImage: "arrow.left.arrow.right")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 820, minHeight: 580)
        .background(AmigaBackground())
        .preferredColorScheme(.dark)
        .task(id: "\(leftID)|\(rightID)") {
            await runComparison()
        }
    }

    private func metadataSection(_ report: ROMDiffReport) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                Label("Metadata & Checksums", systemImage: "list.bullet.rectangle")
                    .font(.headline)
                    .foregroundStyle(AmigaTheme.accentCyan)

                ForEach(report.metadataDiffs) { row in
                    HStack(alignment: .top, spacing: 12) {
                        Text(row.field)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 120, alignment: .leading)
                        Text(row.leftValue)
                            .font(.caption.monospaced())
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .foregroundStyle(row.isDifferent ? AmigaTheme.accentOrange : .primary)
                        Text(row.rightValue)
                            .font(.caption.monospaced())
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .foregroundStyle(row.isDifferent ? AmigaTheme.accentCyan : .primary)
                    }
                    .padding(.vertical, 3)
                    .background(row.isDifferent ? Color.white.opacity(0.05) : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func byteDiffSection(_ byteDiff: ByteDiffSummary) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                Label("Binary Diff", systemImage: "waveform.path.ecg")
                    .font(.headline)
                    .foregroundStyle(AmigaTheme.accentOrange)

                Text(
                    byteDiff.differingBytes == 0
                        ? "Binaries are byte-for-byte identical."
                        : String(format: "%d differing bytes (%.2f%%)", byteDiff.differingBytes, byteDiff.percentDifferent)
                )
                .font(.subheadline.weight(.medium))

                if !byteDiff.changedRanges.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(byteDiff.changedRanges.prefix(20)) { range in
                            Text(range.rangeLabel)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        if byteDiff.truncatedRanges || byteDiff.changedRanges.count > 20 {
                            Text("Showing first \(min(20, byteDiff.changedRanges.count)) changed ranges.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func residentDiffSection(_ diffs: [ResidentModuleDiff]) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                Label("Resident Module Changes", systemImage: "memorychip")
                    .font(.headline)
                    .foregroundStyle(AmigaTheme.accentMagenta)

                let changed = diffs.filter {
                    if case .unchanged = $0.status { return false }
                    return true
                }
                if changed.isEmpty {
                    Text("Identical Resident module versions across both ROMs.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(changed) { diff in
                        HStack {
                            Text(diff.name)
                                .font(.caption.weight(.semibold).monospaced())
                            Spacer()
                            switch diff.status {
                            case .added(let version):
                                Text("+ \(version)").font(.caption.monospaced()).foregroundStyle(.green)
                            case .removed(let version):
                                Text("− \(version)").font(.caption.monospaced()).foregroundStyle(.red)
                            case .changed(let from, let to):
                                Text("\(from) → \(to)").font(.caption.monospaced()).foregroundStyle(AmigaTheme.accentOrange)
                            case .unchanged(let version):
                                Text(version).font(.caption.monospaced()).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func runComparison() async {
        guard let left = viewModel.catalog.item(withID: leftID),
              let right = viewModel.catalog.item(withID: rightID) else {
            report = nil
            return
        }
        isComparing = true
        let computed = await Task.detached(priority: .userInitiated) {
            ROMDiffEngine.compare(left: left, right: right)
        }.value
        report = computed
        isComparing = false
    }
}
