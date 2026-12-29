import SwiftUI

struct MachineReadinessView: View {
    @Environment(ExplorerViewModel.self) private var viewModel

    var body: some View {
        let summaries = viewModel.machineReadiness

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Hardware Readiness")
                            .font(.largeTitle.weight(.bold))
                        Text(
                            viewModel.isReferenceOnlyMode
                                ? "Canonical recommended ROMs for every classic Amiga system."
                                : "ROM readiness status computed from your scanned folders."
                        )
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !viewModel.isReferenceOnlyMode {
                        let readyCount = summaries.filter { $0.status == .ready }.count
                        StatPill(title: "Ready", value: "\(readyCount)/\(summaries.count)", symbol: "checkmark.shield.fill")
                    }
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 16)], spacing: 16) {
                    ForEach(summaries) { summary in
                        readinessCard(summary)
                    }
                }
            }
            .padding(24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AmigaTheme.backgroundBottom.opacity(0.2))
    }

    private func readinessCard(_ summary: MachineReadinessSummary) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 12) {
                    if let nsImage = NSImage(named: summary.model.imageAssetName) {
                        Image(nsImage: nsImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 72, height: 52)
                            .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    } else {
                        Image(systemName: summary.model.symbolName)
                            .font(.title2)
                            .foregroundStyle(AmigaTheme.accentOrange)
                            .frame(width: 72, height: 52)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(summary.model.name)
                            .font(.headline)
                        Text(summary.model.chipset)
                            .font(.caption)
                            .foregroundStyle(AmigaTheme.accentCyan)
                    }

                    Spacer()

                    statusBadge(summary.status)
                }

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(summary.requirements) { req in
                        HStack(spacing: 8) {
                            Image(systemName: reqIcon(for: req, status: summary.status))
                                .foregroundStyle(reqColor(for: req, status: summary.status))
                                .font(.caption)
                            Text(req.label)
                                .font(.caption)
                                .foregroundStyle(.primary.opacity(0.9))
                            Spacer()
                            if let matched = req.matchedItem, req.isSatisfied {
                                Text("Found")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.green)
                                    .help(matched.displayTitle)
                            }
                        }
                    }
                }

                HStack {
                    Text(
                        viewModel.isReferenceOnlyMode
                            ? "\(summary.totalMatchingROMs) catalog entries"
                            : "\(summary.installedMatchingROMs) of \(summary.totalMatchingROMs) on disk"
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    Spacer()
                    Button("Browse ROMs") {
                        viewModel.selectHardwareModel(summary.model)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(AmigaTheme.accentOrange)
                    .font(.caption.weight(.semibold))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func statusBadge(_ status: MachineReadinessStatus) -> some View {
        let color: Color = switch status {
        case .ready: .green
        case .partial: .orange
        case .missing: .red
        case .referenceOnly: AmigaTheme.accentCyan
        }
        return Text(status.label)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.22), in: Capsule())
            .foregroundStyle(color)
    }

    private func reqIcon(for req: MachineRequirementStatus, status: MachineReadinessStatus) -> String {
        if status == .referenceOnly { return "star.fill" }
        return req.isSatisfied ? "checkmark.circle.fill" : "circle.dashed"
    }

    private func reqColor(for req: MachineRequirementStatus, status: MachineReadinessStatus) -> Color {
        if status == .referenceOnly { return AmigaTheme.accentOrange }
        return req.isSatisfied ? .green : .secondary
    }
}
