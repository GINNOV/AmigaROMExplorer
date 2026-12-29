import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
enum AmigaROMExplorerMain {
    static func main() {
        if CommandLine.arguments.contains("--mcp-server") {
            AmigaROMMCPServer.runStdio()
        }
        #if DEBUG
        if CommandLine.arguments.contains("--export-bundled-cache") {
            runBundledCacheExport()
            return
        }
        #endif
        AmigaROMExplorerApp.main()
    }

    #if DEBUG
    private static func runBundledCacheExport() {
        let args = CommandLine.arguments
        guard let outputIndex = args.firstIndex(of: "--export-bundled-cache"),
              args.count > outputIndex + 1 else {
            fputs("Usage: AmigaROMExplorer --export-bundled-cache <output-directory> [--manifest <manifest.tsv>]\n", stderr)
            exit(1)
        }

        let output = URL(fileURLWithPath: args[outputIndex + 1], isDirectory: true)
        let manifestPath: String?
        if let manifestIndex = args.firstIndex(of: "--manifest"), args.count > manifestIndex + 1 {
            manifestPath = args[manifestIndex + 1]
        } else {
            manifestPath = ProcessInfo.processInfo.environment["MANIFEST_PATH"]
        }

        guard let manifestPath, !manifestPath.isEmpty else {
            fputs("Error: Specify --manifest <manifest.tsv> or set MANIFEST_PATH.\n", stderr)
            exit(1)
        }

        let manifestSource = URL(fileURLWithPath: manifestPath, isDirectory: false)
        Task {
            do {
                try await BundledCacheExporter.export(from: manifestSource, to: output)
                exit(0)
            } catch {
                fputs("Export failed: \(error.localizedDescription)\n", stderr)
                exit(1)
            }
        }
        dispatchMain()
    }
    #endif
}

struct AmigaROMExplorerApp: App {
    @Environment(\.openWindow) private var openWindow
    @State private var viewModel = ExplorerViewModel()
    @StateObject private var updaterController = UpdaterController(startingUpdater: !UITestingSupport.isActive)

    var body: some Scene {
        WindowGroup {
            rootView
                .environment(viewModel)
                .preferredColorScheme(.dark)
                .sheet(isPresented: $viewModel.showSettingsSheet) {
                    SettingsView()
                        .environment(viewModel)
                        .preferredColorScheme(.dark)
                }
        }
        .defaultSize(width: 1280, height: 820)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Amiga ROM Explorer") {
                    openWindow(id: "about")
                }
            }

            UpdaterCommands(updaterController: updaterController)

            CommandGroup(replacing: .newItem) {
                Button("Identify ROM File…") {
                    openIdentifyPanel()
                }
                .keyboardShortcut("i", modifiers: .command)

                Button("Open ROM Workshop…") {
                    viewModel.openWorkshop(for: viewModel.selectedItem)
                }
                .keyboardShortcut("e", modifiers: .command)

                Button("Compare ROMs…") {
                    viewModel.openCompare(with: viewModel.selectedItem)
                }

                Button("Export for Emulator…") {
                    viewModel.showEmulatorExporter = true
                }
            }

            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    viewModel.showSettingsSheet = true
                }
                .keyboardShortcut(",", modifiers: .command)
            }

            CommandGroup(after: .appSettings) {
                Button("Show Setup Wizard") {
                    viewModel.showOnboarding = true
                }
            }

            CommandGroup(replacing: .help) {
                Button("User Guide & Practical Recipes") {
                    if let url = URL(string: "https://ginnov.github.io/littlethings/amiga/amigaromexplorer_guide.html") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        }

        Window("About Amiga ROM Explorer", id: "about") {
            AboutView()
                .preferredColorScheme(.dark)
        }
        .windowResizability(.contentSize)
    }

    @ViewBuilder
    private var rootView: some View {
        if viewModel.showOnboarding {
            OnboardingWizardView()
        } else {
            ContentView()
        }
    }

    private func openIdentifyPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [
            UTType(filenameExtension: "rom") ?? .data,
            UTType(filenameExtension: "bin") ?? .data,
            UTType(filenameExtension: "adf") ?? .data,
            .zip
        ]
        panel.begin { response in
            guard response == .OK, !panel.urls.isEmpty else { return }
            viewModel.openIdentifier(with: panel.urls)
        }
    }
}