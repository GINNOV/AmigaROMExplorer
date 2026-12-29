import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct WelcomeDashboardView: View {
    @Environment(ExplorerViewModel.self) private var viewModel
    @State private var hoveredTileID: String?

    private var research: ROMResearchService { viewModel.research }

    private struct FeatureTile: Identifiable {
        let id: String
        let title: String
        let detail: String
        let symbol: String
        let tint: Color
        let shortcut: String?
        let action: () -> Void
    }

    private var featureTiles: [FeatureTile] {
        [
            FeatureTile(
                id: "eprom",
                title: "EPROM Prep & Cloanto Decrypt",
                detail: "Repair 32-bit checksums, 16-bit byte-swap, double 256→512 KB (27C400), split/join U6A+U6B chips, and decrypt rom.key ROMs.",
                symbol: "cpu",
                tint: AmigaTheme.accentCyan,
                shortcut: "⌘E"
            ) {
                viewModel.openWorkshop(tab: .eprom)
            },
            FeatureTile(
                id: "bootscreen",
                title: "Kickstart 1.3 Boot Screen Editor",
                detail: "Live 320×200 hand-and-disk preview, 4-color 12-bit palette picker & presets, interactive vector/flood-fill canvas, and SVG import/export.",
                symbol: "paintpalette",
                tint: AmigaTheme.accentOrange,
                shortcut: nil
            ) {
                viewModel.openWorkshop(tab: .bootScreen)
            },
            FeatureTile(
                id: "patch",
                title: "IPS/BPS Patcher & Safe Hex/String",
                detail: "Apply IPS & BPS patches with CRC32 checks, export shareable .ips deltas, edit ASCII strings in-place, and review live byte diffs.",
                symbol: "bandage",
                tint: AmigaTheme.accentMagenta,
                shortcut: nil
            ) {
                viewModel.openWorkshop(tab: .patchHex)
            },
            FeatureTile(
                id: "builder",
                title: "Custom 512 KB / 1 MB ROM Builder",
                detail: "Extract or strip Resident modules, relocate AmigaDOS hunk binaries into $E00000/$F80000 builds, and test in vAmiga, FS-UAE, or Amiberry.",
                symbol: "hammer",
                tint: AmigaTheme.accentCyan,
                shortcut: nil
            ) {
                viewModel.openWorkshop(tab: .builder)
            },
            FeatureTile(
                id: "inspect",
                title: "68k Binary Inspector & Quick Look",
                detail: "Drop any .rom, .bin, .adf, or .zip to inspect headers, checksums, and Resident tables — or press Spacebar in Finder for Quick Look.",
                symbol: "magnifyingglass.circle",
                tint: AmigaTheme.accentCyan,
                shortcut: "⌘I"
            ) {
                openIdentifyPanel()
            },
            FeatureTile(
                id: "readiness",
                title: "Hardware Readiness",
                detail: "Check canonical Kickstart and Extended ROM coverage across all 13 Amiga models from A1000 to A4000T, CDTV, CD32, and A570.",
                symbol: "desktopcomputer",
                tint: .green,
                shortcut: nil
            ) {
                viewModel.selectHardwareReadiness()
            },
            FeatureTile(
                id: "compare",
                title: "Side-by-Side ROM Compare",
                detail: "Diff metadata, checksums, Resident module versions, and patched byte ranges between any two ROMs.",
                symbol: "arrow.left.arrow.right",
                tint: AmigaTheme.accentOrange,
                shortcut: "⌘D"
            ) {
                viewModel.openCompare(with: nil)
            },
            FeatureTile(
                id: "export",
                title: "Emulator & WHDLoad Export",
                detail: "Copy or symlink matched ROMs (extracting .zip archives automatically) for vAmiga, FS-UAE, Amiberry, RetroArch, and WHDLoad.",
                symbol: "square.and.arrow.up",
                tint: AmigaTheme.accentMagenta,
                shortcut: nil
            ) {
                viewModel.showEmulatorExporter = true
            }
        ]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                heroCard

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 14)], spacing: 14) {
                    ForEach(featureTiles) { tile in
                        featureTileCard(tile)
                    }
                }

                dropHintStrip
            }
            .padding(24)
            .frame(maxWidth: 1080, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var heroCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 16) {
                    Image("AppLogo")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 60, height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .shadow(color: .black.opacity(0.35), radius: 8, y: 4)

                    VStack(alignment: .leading, spacing: 5) {
                        Text("Amiga ROM Explorer")
                            .font(.largeTitle.weight(.bold))
                            .foregroundStyle(AmigaTheme.heroGradient)

                        Text("Native macOS Kickstart workbench, 68k binary inspector, EPROM prep tool, Boot Screen editor, and custom ROM builder.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                }

                HStack(spacing: 8) {
                    statusPill("\(viewModel.catalog.items.count) Profiles", symbol: "books.vertical", tint: AmigaTheme.accentCyan)
                    statusPill(
                        viewModel.catalog.installedCount > 0 ? "\(viewModel.catalog.installedCount) On Disk" : "Reference Mode",
                        symbol: viewModel.catalog.installedCount > 0 ? "checkmark.circle.fill" : "sparkles",
                        tint: viewModel.catalog.installedCount > 0 ? .green : AmigaTheme.accentOrange
                    )
                    statusPill("13 Amiga Models", symbol: "desktopcomputer", tint: AmigaTheme.accentMagenta)
                }

                HStack(spacing: 10) {
                    Button("Open ROM Workshop", systemImage: "wrench.and.screwdriver.fill") {
                        viewModel.openWorkshop()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AmigaTheme.accentOrange)

                    Button("Identify ROM File…", systemImage: "magnifyingglass") {
                        openIdentifyPanel()
                    }
                    .buttonStyle(.bordered)

                    if let guideURL = URL(string: "https://ginnov.github.io/littlethings/amiga/amigaromexplorer_guide.html") {
                        Link(destination: guideURL) {
                            Label("Guide & 9 Recipes", systemImage: "book")
                        }
                        .buttonStyle(.bordered)
                    }

                    Spacer(minLength: 0)

                    Button("Research All", systemImage: "sparkles") {
                        viewModel.researchAll(forceRefresh: viewModel.enableSubAgents)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier(UITestingSupport.AccessibilityID.Research.researchAll)
                }

                if let message = research.bulkResearchMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier(UITestingSupport.AccessibilityID.Research.bulkMessageWelcome)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func featureTileCard(_ tile: FeatureTile) -> some View {
        let isHovered = hoveredTileID == tile.id

        return Button(action: tile.action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: tile.symbol)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(tile.tint)
                        .frame(width: 30, height: 30)
                        .background(tile.tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    Spacer()

                    if let shortcut = tile.shortcut {
                        Text(shortcut)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                    }

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isHovered ? .primary : .tertiary)
                }

                Text(tile.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)

                Text(tile.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
            .background(
                Color.white.opacity(isHovered ? 0.11 : 0.06),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isHovered ? tile.tint.opacity(0.55) : AmigaTheme.cardStroke, lineWidth: isHovered ? 1.2 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredTileID = hovering ? tile.id : (hoveredTileID == tile.id ? nil : hoveredTileID)
        }
    }

    private func statusPill(_ text: String, symbol: String, tint: Color) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(tint.opacity(0.14), in: Capsule())
    }

    private var dropHintStrip: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.down.doc")
                .foregroundStyle(AmigaTheme.accentCyan)
            Text("Drop any .rom, .bin, .adf, or .zip file anywhere on this window to identify it, or pick a profile from the list.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AmigaTheme.cardFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(AmigaTheme.cardStroke, lineWidth: 1)
        )
    }

    private func openIdentifyPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.message = "Select one or more .rom, .bin, .adf, or .zip files to inspect"
        panel.begin { response in
            guard response == .OK, !panel.urls.isEmpty else { return }
            viewModel.openIdentifier(with: panel.urls)
        }
    }
}
