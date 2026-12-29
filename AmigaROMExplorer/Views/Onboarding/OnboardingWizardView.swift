import AppKit
import SwiftUI

struct OnboardingWizardView: View {
    @Environment(ExplorerViewModel.self) private var viewModel
    @State private var step = 0
    @State private var wantsReferenceOnly = true
    @State private var wantsOllama = false

    private let steps = ["Welcome", "Reference", "ROMs", "Scan", "Ollama", "Ready"]

    var body: some View {
        ZStack {
            AmigaBackground()

            VStack(spacing: 0) {
                progressHeader

                ScrollView {
                    Group {
                        switch step {
                        case 0: welcomeStep
                        case 1: referenceStep
                        case 2: getROMsStep
                        case 3: scanStep
                        case 4: ollamaStep
                        default: readyStep
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .frame(maxHeight: .infinity)

                footer
            }
            .padding(28)
        }
        .frame(minWidth: 760, minHeight: 620)
        .onAppear {
            wantsReferenceOnly = viewModel.catalogMode == .referenceOnly && viewModel.firmwareDirectoryPath.isEmpty
            wantsOllama = viewModel.enableSubAgents
        }
    }

    private var progressHeader: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                Image("AppLogo")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Amiga ROM Explorer")
                        .font(.title.weight(.bold))
                    Text("Setup wizard")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            HStack(spacing: 8) {
                ForEach(steps.indices, id: \.self) { index in
                    Capsule()
                        .fill(index <= step ? AnyShapeStyle(AmigaTheme.heroGradient) : AnyShapeStyle(Color.white.opacity(0.15)))
                        .frame(height: 4)
                }
            }
        }
        .padding(.bottom, 20)
    }

    private var welcomeStep: some View {
        OnboardingCard(
            title: "Welcome to Amiga ROM Explorer",
            subtitle: "Your native macOS Kickstart workbench, firmware atlas, binary inspector, Boot Screen editor, and custom ROM builder.",
            symbol: "sparkles"
        ) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 12) {
                capabilityCard(
                    "books.vertical",
                    tint: AmigaTheme.accentCyan,
                    title: "148 Researched Profiles",
                    detail: "Kickstart 0.7–3.2.2, DiagROM, AROS, EmuTOS, Extended ROMs, and cartridges with Hardware Readiness across 13 models."
                )
                capabilityCard(
                    "magnifyingglass.circle",
                    tint: AmigaTheme.accentCyan,
                    title: "68k Binary Inspector & Quick Look",
                    detail: "Drag-and-drop .rom/.zip inspection, checksums, Resident tables, and Spacebar previews in Finder."
                )
                capabilityCard(
                    "cpu",
                    tint: AmigaTheme.accentOrange,
                    title: "EPROM Prep & Cloanto Decrypt",
                    detail: "27C400 doubling, A1200 HI/LO U6A/U6B split/join, 16-bit byte-swap, and rom.key decryption."
                )
                capabilityCard(
                    "paintpalette",
                    tint: AmigaTheme.accentOrange,
                    title: "Kickstart 1.3 Boot Screen Editor",
                    detail: "Visual 320×200 hand-and-disk palette picker, presets, interactive vector canvas, and SVG round-trip."
                )
                capabilityCard(
                    "bandage",
                    tint: AmigaTheme.accentMagenta,
                    title: "Patcher & Custom 1 MB Builder",
                    detail: "IPS/BPS patching, safe in-place string/hex editing, AmigaDOS hunk relocation, and test launch in vAmiga/FS-UAE."
                )
                capabilityCard(
                    "square.and.arrow.up",
                    tint: .green,
                    title: "Emulator Export & Local Ollama",
                    detail: "One-click WHDLoad, vAmiga, FS-UAE, and RetroArch export plus optional local AI enrichment."
                )
            }
        }
    }

    private func capabilityCard(_ symbol: String, tint: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AmigaTheme.cardFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var referenceStep: some View {
        OnboardingCard(
            title: "Start without downloading ROMs",
            subtitle: "The app ships a folder-agnostic reference catalog and pre-researched profiles so you can learn which ROM is which immediately.",
            symbol: "books.vertical"
        ) {
            VStack(alignment: .leading, spacing: 14) {
                Toggle("Use reference catalog only for now", isOn: $wantsReferenceOnly)
                    .toggleStyle(.switch)

                Text("Reference mode shows manifest entries, hardware mapping, history, and technical notes. It does not require Kickstart files on disk.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                StatPill(title: "Bundled entries", value: "\(viewModel.catalog.items.count)", symbol: "number")
            }
        }
    }

    private var getROMsStep: some View {
        OnboardingCard(
            title: "Getting ROMs legally",
            subtitle: "Amiga ROMs are copyrighted. The app never ships Kickstart or cartridge images.",
            symbol: "checkmark.shield"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                bullet("Purchase ROMs from legal sources such as Amiga Forever or hardware you own.")
                bullet("Extract firmware into the suggested folder layout from the reference readme.")
                bullet("Keep a local manifest.tsv mapping source archives to normalized paths.")
                bullet("Do not redistribute ROM files with this app.")

                Text("Suggested layout: kickstart/<version>/<machine>/<variant>/<name>.rom")
                    .font(.caption.monospaced())
                    .foregroundStyle(AmigaTheme.accentCyan)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AmigaTheme.cardFill, in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    private var scanStep: some View {
        OnboardingCard(
            title: "Scan your ROM folder",
            subtitle: "Optional. Point the app at a flat or organized ROM folder — files (including .zip archives scanned in memory) are matched by checksum, filename, and common aliases like kick13.rom.",
            symbol: "folder.badge.gearshape"
        ) {
            VStack(alignment: .leading, spacing: 14) {
                if viewModel.firmwareDirectoryPath.isEmpty {
                    Text("No folder selected yet.")
                        .foregroundStyle(.secondary)
                } else {
                    Text(viewModel.firmwareDirectoryPath)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                    if let report = viewModel.catalog.localScanReport {
                        LocalROMScanSummaryView(report: report)
                    } else if viewModel.catalog.isLoading {
                        Text("Scanning ROM folder…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("\(viewModel.catalog.installedCount) of \(viewModel.catalog.items.count) reference entries found on disk")
                            .font(.subheadline)
                            .foregroundStyle(AmigaTheme.accentOrange)
                    }
                }

                HStack {
                    Button("Choose ROM Folder…") {
                        chooseFolder()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AmigaTheme.accentOrange)

                    if !viewModel.firmwareDirectoryPath.isEmpty {
                        Button("Clear Selection") {
                            viewModel.setLocalFirmwareDirectory(nil)
                            wantsReferenceOnly = true
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
    }

    private var ollamaStep: some View {
        @Bindable var viewModel = viewModel

        return OnboardingCard(
            title: "Optional: Ollama sub-agents",
            subtitle: "Deep LLM research runs locally on your Mac. The bundled reference cache already works offline — Ollama only enriches entries that are not cached yet.",
            symbol: "brain"
        ) {
            VStack(alignment: .leading, spacing: 16) {
                ollamaSetupInstructions

                Toggle("Enable Ollama sub-agents", isOn: $wantsOllama)
                    .toggleStyle(.switch)
                    .onChange(of: wantsOllama) { _, enabled in
                        viewModel.enableSubAgents = enabled
                    }

                if wantsOllama {
                    VStack(alignment: .leading, spacing: 12) {
                        TextField("Ollama base URL", text: $viewModel.ollamaBaseURL)
                        if viewModel.availableOllamaModels.isEmpty {
                            TextField("Model name", text: $viewModel.ollamaModel)
                        } else {
                            Picker("Model", selection: $viewModel.ollamaModel) {
                                ForEach(viewModel.availableOllamaModels, id: \.self) { name in
                                    Text(name).tag(name)
                                }
                                if !viewModel.availableOllamaModels.contains(viewModel.ollamaModel) {
                                    Text("\(viewModel.ollamaModel) (missing)").tag(viewModel.ollamaModel)
                                }
                            }
                        }

                        Button("Use recommended model (\(AppSettings.defaultOllamaModel))") {
                            viewModel.ollamaBaseURL = AppSettings.defaultOllamaBaseURL
                            viewModel.ollamaModel = AppSettings.defaultOllamaModel
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(AmigaTheme.accentCyan)

                        HStack(alignment: .center, spacing: 12) {
                            Button("Test Connection") {
                                viewModel.testOllamaConnection()
                            }
                            .disabled(viewModel.isTestingOllama)

                            if viewModel.isTestingOllama {
                                ProgressView().controlSize(.small)
                            } else {
                                Text(viewModel.ollamaStatusMessage)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Text("If the test fails, confirm Ollama is running in the menu bar and that you ran `ollama pull \(viewModel.ollamaModel)`.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("You can enable Ollama later from Settings. The app works fully without it.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var ollamaSetupInstructions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How to set up Ollama")
                .font(.subheadline.weight(.semibold))

            VStack(alignment: .leading, spacing: 4) {
                setupStep(
                    number: 1,
                    title: "Download and install Ollama",
                    detail: "Install the macOS app, launch it, and keep it running. Ollama lives in the menu bar and serves models at http://127.0.0.1:11434."
                )
                if let downloadURL = URL(string: "https://ollama.com/download") {
                    Link("Download from ollama.com", destination: downloadURL)
                        .font(.caption)
                        .padding(.leading, 30)
                }
            }

            setupStep(
                number: 2,
                title: "Pull a compact local model",
                detail: "Open Terminal and download a space-efficient model suited for structured JSON research. We recommend qwen2.5:1.5b (~986 MB) — under 1 GB on disk, fast on Apple Silicon, and reliable at concise technical JSON."
            )

            Text("ollama pull \(AppSettings.defaultOllamaModel)")
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .foregroundStyle(AmigaTheme.accentCyan)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AmigaTheme.cardFill, in: RoundedRectangle(cornerRadius: 10))

            setupStep(
                number: 3,
                title: "Keep Ollama running",
                detail: "Leave the Ollama app open in the background while you research ROMs. You can switch to a different model later, but the name here must match what `ollama list` shows."
            )

            Text("Even smaller: gemma3:1b (~815 MB). Richer detail when space allows: qwen2.5:3b (~1.9 GB) or gemma3:4b (~3.3 GB).")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(AmigaTheme.cardFill.opacity(0.65), in: RoundedRectangle(cornerRadius: 12))
    }

    private func setupStep(number: Int, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.caption.weight(.bold))
                .foregroundStyle(AmigaTheme.accentOrange)
                .frame(width: 20, height: 20)
                .background(AmigaTheme.accentOrange.opacity(0.18), in: Circle())

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var readyStep: some View {
        OnboardingCard(
            title: "You're ready to explore",
            subtitle: summaryText,
            symbol: "flag.checkered"
        ) {
            VStack(alignment: .leading, spacing: 10) {
                featureRow("books.vertical", "\(viewModel.catalog.items.count) reference ROM profiles available")
                featureRow("sparkles", "\(viewModel.research.completedCount) research profiles loaded from cache")
                if !viewModel.firmwareDirectoryPath.isEmpty {
                    featureRow("externaldrive", "\(viewModel.catalog.installedCount) ROM files detected locally")
                }
                Divider().opacity(0.35).padding(.vertical, 2)
                featureRow("wrench.and.screwdriver", "Press ⌘E for ROM Workshop (EPROM Prep, Boot Screen, Patcher & Builder)")
                featureRow("desktopcomputer", "Check Hardware Readiness across all 13 Amiga models")
                featureRow("arrow.left.arrow.right", "Press ⌘D to compare any two ROMs side by side")
                featureRow("book", "Open Help → User Guide & Practical Recipes for 9 walkthroughs")
            }
        }
    }

    private var summaryText: String {
        if wantsReferenceOnly || viewModel.firmwareDirectoryPath.isEmpty {
            "Reference catalog mode — explore firmware identities without local ROM files."
        } else {
            "Local library mode — reference catalog enriched with your scanned ROM folder."
        }
    }

    private var footer: some View {
        HStack {
            if step > 0 {
                Button("Back") { step -= 1 }
                    .buttonStyle(.bordered)
            }

            Spacer()

            if step < steps.count - 1 {
                Button("Continue") { step += 1 }
                    .buttonStyle(.borderedProminent)
                    .tint(AmigaTheme.accentOrange)
            } else {
                Button("Start Exploring") {
                    viewModel.enableSubAgents = wantsOllama
                    viewModel.completeOnboarding(referenceOnly: wantsReferenceOnly || viewModel.firmwareDirectoryPath.isEmpty)
                }
                .buttonStyle(.borderedProminent)
                .tint(AmigaTheme.accentOrange)
            }
        }
        .padding(.top, 18)
    }

    private func featureRow(_ symbol: String, _ text: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.subheadline)
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("•")
            Text(text)
                .font(.subheadline)
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = "Select your local Amiga firmware folder"

        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            wantsReferenceOnly = false
            viewModel.setLocalFirmwareDirectory(url.path)
        }
    }
}

struct OnboardingCard<Content: View>: View {
    let title: String
    let subtitle: String
    let symbol: String
    @ViewBuilder let content: Content

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 18) {
                Label(title, systemImage: symbol)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(AmigaTheme.heroGradient)

                Text(subtitle)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                content
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}