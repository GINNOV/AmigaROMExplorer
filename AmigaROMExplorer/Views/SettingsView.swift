import AppKit
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case library = "Library"
    case ollama = "Ollama AI"
    case mcp = "MCP Server"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .library: "books.vertical"
        case .ollama: "brain"
        case .mcp: "network"
        }
    }
}

struct SettingsView: View {
    @Environment(ExplorerViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: SettingsTab = .library
    @State private var copiedTarget: String?
    @State private var isTestingMCP = false
    @State private var mcpTestMessage: String?
    @State private var mcpTestSucceeded = false

    var body: some View {
        ZStack {
            AmigaBackground()

            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 24)
                    .padding(.top, 20)
                    .padding(.bottom, 14)

                Divider().opacity(0.4)

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        switch selectedTab {
                        case .library:
                            libraryTab
                        case .ollama:
                            ollamaTab
                        case .mcp:
                            mcpTab
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .frame(maxHeight: .infinity)

                Divider().opacity(0.4)

                footerBar
                    .padding(.horizontal, 24)
                    .padding(.vertical, 14)
            }
        }
        .frame(width: 680, height: 560)
        .onDisappear { viewModel.persistSettings() }
    }

    // MARK: - Header & Footer

    private var header: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(AmigaTheme.heroGradient)
                    .frame(width: 40, height: 40)
                    .background(AmigaTheme.cardFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(AmigaTheme.cardStroke, lineWidth: 1)
                    )

                Text("Settings")
                    .font(.title2.weight(.bold))

                Spacer()
            }

            Picker("Settings Section", selection: $selectedTab) {
                ForEach(SettingsTab.allCases) { tab in
                    Label(tab.rawValue, systemImage: tab.symbolName)
                        .tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    private var footerBar: some View {
        HStack {
            Text("Changes save automatically")
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            Button("Done") {
                viewModel.persistSettings()
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .tint(AmigaTheme.accentOrange)
            .keyboardShortcut(.defaultAction)
        }
    }

    // MARK: - Tab 1: Library

    private var libraryTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            GlassCard {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Catalog Mode")
                        .font(.headline)
                        .foregroundStyle(AmigaTheme.accentCyan)

                    HStack(spacing: 12) {
                        modeOption(
                            title: "Reference catalog",
                            subtitle: "No local ROMs required",
                            symbol: "books.vertical",
                            isSelected: viewModel.catalogMode == .referenceOnly
                        ) {
                            viewModel.catalogMode = .referenceOnly
                            viewModel.setLocalFirmwareDirectory(nil)
                        }

                        modeOption(
                            title: "Local library",
                            subtitle: "Match files on disk",
                            symbol: "externaldrive",
                            isSelected: viewModel.catalogMode == .localLibrary
                        ) {
                            viewModel.catalogMode = .localLibrary
                        }
                    }

                    if viewModel.catalogMode == .localLibrary {
                        Divider().opacity(0.3)
                        localLibraryControls
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        StatPill(
                            title: "Catalog entries",
                            value: "\(viewModel.catalog.items.count)",
                            symbol: "number"
                        )
                        StatPill(
                            title: "On disk",
                            value: "\(viewModel.catalog.installedCount)",
                            symbol: "checkmark.circle"
                        )
                        StatPill(
                            title: "Cached research",
                            value: "\(viewModel.research.completedCount)",
                            symbol: "checkmark.seal"
                        )
                    }

                    HStack(spacing: 10) {
                        Button("Reload Catalog", systemImage: "arrow.clockwise") {
                            viewModel.reloadCatalog()
                        }
                        .buttonStyle(.bordered)

                        Button("Show Setup Wizard", systemImage: "wand.and.stars") {
                            viewModel.persistSettings()
                            dismiss()
                            viewModel.showOnboarding = true
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var localLibraryControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            if viewModel.firmwareDirectoryPaths.isEmpty {
                Text("No ROM folders selected yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(viewModel.firmwareDirectoryPaths, id: \.self) { path in
                        HStack {
                            Text(path)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button("Remove folder", systemImage: "minus.circle.fill") {
                                viewModel.removeLocalFirmwareDirectory(path)
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                        }
                        .padding(10)
                        .background(AmigaTheme.cardFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }

                if let report = viewModel.catalog.localScanReport {
                    LocalROMScanSummaryView(report: report) { url in
                        viewModel.persistSettings()
                        dismiss()
                        viewModel.openIdentifier(with: [url])
                    }
                } else if viewModel.catalog.isLoading {
                    Text("Scanning ROM folders…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text("\(viewModel.catalog.installedCount) of \(viewModel.catalog.items.count) reference entries found on disk")
                        .font(.subheadline)
                        .foregroundStyle(AmigaTheme.accentOrange)
                }
            }

            HStack(spacing: 10) {
                Button("Add Folder…", systemImage: "folder.badge.plus") {
                    chooseDirectory(append: true)
                }
                .buttonStyle(.borderedProminent)
                .tint(AmigaTheme.accentOrange)

                if !viewModel.firmwareDirectoryPaths.isEmpty {
                    Button("Clear All") {
                        viewModel.setLocalFirmwareDirectory(nil)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    // MARK: - Tab 2: Ollama AI

    private var ollamaTab: some View {
        @Bindable var viewModel = viewModel

        return GlassCard {
            VStack(alignment: .leading, spacing: 16) {
                Label("Local Ollama Enrichment", systemImage: "brain")
                    .font(.headline)
                    .foregroundStyle(AmigaTheme.accentCyan)

                Toggle("Enable LLM sub-agents (Ollama)", isOn: $viewModel.enableSubAgents)
                    .toggleStyle(.switch)

                Toggle("Prefetch missing research on launch", isOn: $viewModel.prefetchResearch)
                    .toggleStyle(.switch)

                if viewModel.enableSubAgents {
                    Divider().opacity(0.3)

                    settingsField("Ollama base URL", text: $viewModel.ollamaBaseURL)
                    ollamaModelControl

                    HStack(spacing: 12) {
                        Button("Use recommended model (\(AppSettings.defaultOllamaModel))") {
                            viewModel.ollamaBaseURL = AppSettings.defaultOllamaBaseURL
                            viewModel.ollamaModel = AppSettings.defaultOllamaModel
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(AmigaTheme.accentCyan)
                    }

                    Text("qwen2.5:1.5b (~986 MB) · gemma3:1b (~815 MB) · qwen2.5:3b (~1.9 GB)")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 12) {
                        Button("Test Ollama Connection") {
                            viewModel.testOllamaConnection()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AmigaTheme.accentOrange)
                        .disabled(viewModel.isTestingOllama)

                        if viewModel.isTestingOllama {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(viewModel.ollamaStatusMessage)
                                .font(.caption)
                                .foregroundStyle(ollamaStatusColor)
                        }
                    }
                } else {
                    Text("The bundled research cache works offline. Enable Ollama here or connect an external agent on the MCP Server tab.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var ollamaModelControl: some View {
        @Bindable var viewModel = viewModel

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Ollama model")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !viewModel.availableOllamaModels.isEmpty {
                    let installed = viewModel.availableOllamaModels.contains(viewModel.ollamaModel)
                    Text(installed ? "Installed" : "Not pulled")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(installed ? .green : .orange)
                }
                Button("Refresh Models", systemImage: "arrow.clockwise") {
                    viewModel.fetchOllamaModels()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .disabled(viewModel.isLoadingOllamaModels)
            }

            if viewModel.availableOllamaModels.isEmpty {
                TextField("Ollama model", text: $viewModel.ollamaModel)
                    .textFieldStyle(.plain)
                    .font(.body.monospaced())
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(AmigaTheme.cardFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(AmigaTheme.cardStroke, lineWidth: 1)
                    )
            } else {
                Picker("Ollama model", selection: $viewModel.ollamaModel) {
                    ForEach(viewModel.availableOllamaModels, id: \.self) { name in
                        Text(name).tag(name)
                    }
                    if !viewModel.availableOllamaModels.contains(viewModel.ollamaModel) {
                        Text("\(viewModel.ollamaModel) (missing)").tag(viewModel.ollamaModel)
                    }
                }
                .labelsHidden()
            }
        }
    }

    // MARK: - Tab 3: MCP Server

    private var mcpTab: some View {
        let jsonConfig = AmigaROMMCPServer.standardMCPConfigJSON()
        let codexCmd = AmigaROMMCPServer.codexCLICommand()

        return VStack(alignment: .leading, spacing: 14) {
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("Built-In MCP Server", systemImage: "network")
                            .font(.headline)
                            .foregroundStyle(AmigaTheme.accentCyan)
                        Spacer()
                        Button("Test MCP Server") {
                            testMCPServer()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AmigaTheme.accentOrange)
                        .controlSize(.small)
                        .disabled(isTestingMCP)
                    }

                    Text("Connect Claude Desktop, Cursor, Codex, or Antigravity over stdio MCP instead of running Ollama locally. Runs headless with zero Dock icon.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if isTestingMCP {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Verifying stdio handshake…").font(.caption).foregroundStyle(.secondary)
                        }
                    } else if let mcpTestMessage {
                        Label(mcpTestMessage, systemImage: mcpTestSucceeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(mcpTestSucceeded ? .green : .orange)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Claude Desktop / Cursor / Windsurf JSON")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            copyButton(label: "Copy JSON", id: "json", text: jsonConfig)
                        }

                        Text(jsonConfig)
                            .font(.caption2.monospaced())
                            .textSelection(.enabled)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Codex CLI")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            copyButton(label: "Copy Command", id: "codex", text: codexCmd)
                        }

                        Text(codexCmd)
                            .font(.caption2.monospaced())
                            .textSelection(.enabled)
                            .lineLimit(2)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Available Tools (\(AmigaROMMCPServer.toolSummaries.count))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 8) {
                        ForEach(AmigaROMMCPServer.toolSummaries, id: \.name) { tool in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tool.name)
                                    .font(.caption.monospaced().weight(.semibold))
                                    .foregroundStyle(AmigaTheme.accentCyan)
                                Text(tool.summary)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func copyButton(label: String, id: String, text: String) -> some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copiedTarget = id
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                if copiedTarget == id { copiedTarget = nil }
            }
        } label: {
            Label(copiedTarget == id ? "Copied" : label, systemImage: copiedTarget == id ? "checkmark" : "doc.on.doc")
                .font(.caption2)
        }
        .buttonStyle(.bordered)
        .controlSize(.mini)
    }

    private func testMCPServer() {
        let executable = AmigaROMMCPServer.serverExecutablePath
        guard FileManager.default.isExecutableFile(atPath: executable) else {
            mcpTestSucceeded = false
            mcpTestMessage = "Executable not found at \(executable). Install or run the built .app first."
            return
        }

        isTestingMCP = true
        mcpTestMessage = nil

        Task.detached(priority: .userInitiated) {
            let result: (Bool, String)
            do {
                let proc = Process()
                let stdinPipe = Pipe()
                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                proc.executableURL = URL(fileURLWithPath: executable)
                proc.arguments = ["--mcp-server"]
                proc.standardInput = stdinPipe
                proc.standardOutput = stdoutPipe
                proc.standardError = stderrPipe
                try proc.run()

                let requests = [
                    #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"settings-test","version":"1.0"}}}"#,
                    #"{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}"#
                ].joined(separator: "\n") + "\n"
                stdinPipe.fileHandleForWriting.write(Data(requests.utf8))
                try? stdinPipe.fileHandleForWriting.close()

                let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()

                let lines = (String(data: outData, encoding: .utf8) ?? "")
                    .split(whereSeparator: \.isNewline)
                if proc.terminationStatus == 0, lines.count >= 2,
                   let listData = String(lines[1]).data(using: .utf8),
                   let obj = try? JSONSerialization.jsonObject(with: listData) as? [String: Any],
                   let res = obj["result"] as? [String: Any],
                   let tools = res["tools"] as? [[String: Any]] {
                    result = (true, "Connected · \(tools.count) tools ready")
                } else {
                    let errStr = String(data: stderrPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    result = (false, "Handshake failed (exit \(proc.terminationStatus)) \(errStr)".trimmingCharacters(in: .whitespaces))
                }
            } catch {
                result = (false, "Launch failed: \(error.localizedDescription)")
            }

            await MainActor.run {
                mcpTestSucceeded = result.0
                mcpTestMessage = result.1
                isTestingMCP = false
            }
        }
    }

    // MARK: - Helpers

    private var ollamaStatusColor: Color {
        switch viewModel.ollamaStatus {
        case .reachable: .green
        case .unreachable: .orange
        case .notTested, .testing: .secondary
        }
    }

    private func settingsField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            TextField(title, text: text)
                .textFieldStyle(.plain)
                .font(.body.monospaced())
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(AmigaTheme.cardFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(AmigaTheme.cardStroke, lineWidth: 1)
                )
        }
    }

    private func modeOption(
        title: String,
        subtitle: String,
        symbol: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(isSelected ? AmigaTheme.accentOrange : .secondary)

                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(
                isSelected ? AmigaTheme.accentOrange.opacity(0.14) : AmigaTheme.cardFill,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(
                        isSelected ? AmigaTheme.accentOrange.opacity(0.55) : AmigaTheme.cardStroke,
                        lineWidth: isSelected ? 1.5 : 1
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func chooseDirectory(append: Bool = false) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = "Select your local Amiga firmware folder"

        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            viewModel.catalogMode = .localLibrary
            if append {
                viewModel.addLocalFirmwareDirectory(url.path)
            } else {
                viewModel.setLocalFirmwareDirectory(url.path)
            }
        }
    }
}
