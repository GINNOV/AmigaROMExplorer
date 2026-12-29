import SwiftUI

struct ROMListView: View {
    @Environment(ExplorerViewModel.self) private var viewModel

    var body: some View {
        @Bindable var viewModel = viewModel

        VStack(spacing: 0) {
            filterBar

            Group {
                if viewModel.catalog.isLoading {
                    ProgressView("Loading manifest…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error = viewModel.catalog.lastError {
                    ContentUnavailableView("Manifest Error", systemImage: "exclamationmark.triangle", description: Text(error))
                } else if viewModel.filteredItems.isEmpty {
                    ContentUnavailableView("No ROMs", systemImage: "opticaldisc", description: Text("Try adjusting your filters or search term."))
                } else {
                    List(viewModel.filteredItems, selection: $viewModel.selectedItemID) { item in
                        ROMListRow(item: item, researchState: viewModel.research.state(for: item))
                            .tag(item.id)
                    }
                    .listStyle(.inset)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AmigaTheme.backgroundBottom.opacity(0.25))
        .navigationTitle(viewModel.listTitle)
        .navigationSubtitle(viewModel.listSubtitle)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Menu("Sort", systemImage: "arrow.up.arrow.down") {
                    Picker("Sort by", selection: $viewModel.sortOrder) {
                        ForEach(ROMSortOrder.allCases) { order in
                            Text(order.rawValue).tag(order)
                        }
                    }
                }

                Button("Reload", systemImage: "arrow.clockwise") {
                    viewModel.reloadCatalog()
                }
            }
        }
    }

    private var filterBar: some View {
        @Bindable var viewModel = viewModel

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    Picker("Status", selection: $viewModel.availabilityFilter) {
                        ForEach(AvailabilityFilter.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                } label: {
                    filterChipLabel(
                        title: viewModel.availabilityFilter == .all ? "Status" : viewModel.availabilityFilter.rawValue,
                        isActive: viewModel.availabilityFilter != .all
                    )
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)

                Menu {
                    Picker("Quality", selection: $viewModel.qualityFilter) {
                        ForEach(QualityFilter.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                } label: {
                    filterChipLabel(
                        title: viewModel.qualityFilter == .all ? "Quality" : viewModel.qualityFilter.rawValue,
                        isActive: viewModel.qualityFilter != .all
                    )
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)

                Menu {
                    Picker("Chipset", selection: $viewModel.chipsetFilter) {
                        ForEach(ChipsetFilter.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                } label: {
                    filterChipLabel(
                        title: viewModel.chipsetFilter == .all ? "Chipset" : viewModel.chipsetFilter.rawValue,
                        isActive: viewModel.chipsetFilter != .all
                    )
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)

                if viewModel.hasActiveFilters {
                    Button("Clear") {
                        viewModel.resetFilters()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AmigaTheme.accentCyan)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(AmigaTheme.backgroundTop.opacity(0.25))
    }

    private func filterChipLabel(title: String, isActive: Bool) -> some View {
        HStack(spacing: 4) {
            Text(title)
            Image(systemName: "chevron.down")
                .font(.caption2)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(
            isActive ? AmigaTheme.accentOrange.opacity(0.24) : AmigaTheme.cardFill,
            in: Capsule()
        )
        .overlay(
            Capsule().stroke(isActive ? AmigaTheme.accentOrange.opacity(0.55) : AmigaTheme.cardStroke, lineWidth: 1)
        )
        .foregroundStyle(isActive ? AmigaTheme.accentOrange : .primary)
    }
}

struct ROMListRow: View {
    let item: ROMCatalogItem
    let researchState: ResearchState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                CategoryBadge(category: item.category)
                DumpQualityBadge(quality: item.parsed.dumpQuality)
                if MachineReadinessEvaluator.isCanonicalRecommended(item) {
                    Label("Recommended", systemImage: "star.fill")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(AmigaTheme.accentOrange.opacity(0.2), in: Capsule())
                        .foregroundStyle(AmigaTheme.accentOrange)
                        .labelStyle(.iconOnly)
                        .help("Canonical recommended ROM")
                        .accessibilityLabel("Recommended ROM")
                }
                Spacer()
                researchIndicator
            }

            Text(item.displayTitle)
                .font(.headline)
                .lineLimit(2)

            if let subtitle = item.displaySubtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(AmigaTheme.accentCyan)
                    .lineLimit(1)
            } else if !item.machines.isEmpty {
                Text(item.machines.map(\.name).joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(AmigaTheme.accentCyan)
                    .lineLimit(1)
            }

            Text(item.manifest.destination)
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var researchIndicator: some View {
        switch researchState {
        case .completed:
            Image(systemName: "sparkles")
                .foregroundStyle(AmigaTheme.accentOrange)
                .help("Research ready")
                .accessibilityLabel("Research ready")
        case .researching:
            ProgressView()
                .controlSize(.small)
                .accessibilityLabel("Researching")
        case .queued:
            Image(systemName: "hourglass")
                .foregroundStyle(.yellow)
                .accessibilityLabel("Queued for research")
        case .failed:
            Image(systemName: "xmark.circle")
                .foregroundStyle(.red)
                .accessibilityLabel("Research failed")
        case .idle:
            Image(systemName: "circle.dashed")
                .foregroundStyle(.secondary)
                .accessibilityLabel("Not researched")
        }
    }
}
