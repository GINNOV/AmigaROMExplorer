import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(ExplorerViewModel.self) private var viewModel

    var body: some View {
        @Bindable var viewModel = viewModel

        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 240, ideal: 270, max: 320)
        } content: {
            ROMListView()
                .navigationSplitViewColumnWidth(min: 300, ideal: 360, max: 440)
        } detail: {
            if viewModel.showHardwareReadiness {
                MachineReadinessView()
            } else {
                ROMDetailView()
            }
        }
        .background {
            AmigaBackground()
        }
        .searchable(text: $viewModel.searchText, prompt: "Search ROMs, machines, versions…")
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            handleDrop(providers: providers)
        }
        .sheet(isPresented: $viewModel.showIdentifierSheet) {
            ROMIdentifierSheet(urls: viewModel.identifiedDropURLs)
                .environment(viewModel)
        }
        .sheet(isPresented: $viewModel.showCompareSheet) {
            ROMCompareView(initialLeft: viewModel.compareBaseItem, catalog: viewModel.catalog.items)
                .environment(viewModel)
        }
        .sheet(isPresented: $viewModel.showEmulatorExporter) {
            EmulatorExportSheet()
                .environment(viewModel)
        }
        .sheet(isPresented: $viewModel.showROMWorkshop) {
            ROMWorkshopView()
                .environment(viewModel)
                .preferredColorScheme(.dark)
        }
        .onChange(of: viewModel.selectedItemID) { _, newID in
            if newID != nil, viewModel.showHardwareReadiness {
                viewModel.showHardwareReadiness = false
            }
        }
        .task {
            if viewModel.catalog.items.isEmpty && !viewModel.catalog.isLoading {
                await viewModel.catalog.reloadAsync()
            }
            viewModel.prefetchIfEnabled()
        }
        .accessibilityIdentifier(UITestingSupport.AccessibilityID.explorerRoot)
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []

        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                if let data = item as? Data,
                   let url = URL(dataRepresentation: data, relativeTo: nil) {
                    lock.lock()
                    urls.append(url)
                    lock.unlock()
                } else if let url = item as? URL {
                    lock.lock()
                    urls.append(url)
                    lock.unlock()
                }
            }
        }

        group.notify(queue: .main) {
            if !urls.isEmpty {
                viewModel.openIdentifier(with: urls)
            }
        }
        return true
    }
}
