import AppKit
import SwiftUI

struct EmulatorExportSheet: View {
    @Environment(ExplorerViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss

    @State private var preset: EmulatorPreset = .vAmiga
    @State private var linkMode: ExportLinkMode = .copy
    @State private var resultMessage: String?

    private var plan: [EmulatorExportPlanItem] {
        EmulatorExporter.planExport(items: viewModel.catalog.items, preset: preset)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Export for Emulator", systemImage: "square.and.arrow.up.on.square.fill")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(AmigaTheme.heroGradient)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 16) {
                    Picker("Preset", selection: $preset) {
                        ForEach(EmulatorPreset.allCases) { p in
                            Text(p.title).tag(p)
                        }
                    }
                    .frame(maxWidth: 280)

                    Picker("Method", selection: $linkMode) {
                        ForEach(ExportLinkMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 240)
                }

                Text(preset.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if plan.isEmpty {
                    ContentUnavailableView(
                        "No Matching ROMs On Disk",
                        systemImage: "externaldrive.badge.questionmark",
                        description: Text("Add a local ROM folder in Settings to export files for \(preset.title).")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(plan) { entry in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.targetFilename)
                                    .font(.callout.weight(.semibold).monospaced())
                                    .foregroundStyle(AmigaTheme.accentCyan)
                                Text(entry.note)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(entry.sourceItem.displayTitle)
                                    .font(.caption)
                                if entry.archiveEntryName != nil {
                                    Text("Extracted from .zip")
                                        .font(.caption2)
                                        .foregroundStyle(AmigaTheme.accentOrange)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .listStyle(.inset)
                }

                HStack {
                    if let resultMessage {
                        Text(resultMessage)
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                    Spacer()
                    Button("Export \(plan.count) ROM\(plan.count == 1 ? "" : "s")…") {
                        exportToFolder()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AmigaTheme.accentOrange)
                    .disabled(plan.isEmpty)
                }
            }
            .padding(20)
        }
        .frame(minWidth: 680, minHeight: 480)
        .background(AmigaBackground())
        .preferredColorScheme(.dark)
    }

    private func exportToFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Export Here"

        let currentPlan = plan
        let currentMode = linkMode
        panel.begin { response in
            guard response == .OK, let destination = panel.url else { return }
            do {
                let count = try EmulatorExporter.execute(plan: currentPlan, destination: destination, mode: currentMode)
                resultMessage = "Exported \(count) ROM\(count == 1 ? "" : "s") to \(destination.lastPathComponent)."
            } catch {
                resultMessage = "Export failed: \(error.localizedDescription)"
            }
        }
    }
}
