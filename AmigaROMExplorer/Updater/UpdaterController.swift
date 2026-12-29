import Combine
import Sparkle

@MainActor
final class UpdaterController: ObservableObject {
    private let updaterController: SPUStandardUpdaterController
    @Published private(set) var canCheckForUpdates = false

    init(startingUpdater: Bool = true) {
        updaterController = SPUStandardUpdaterController(
            startingUpdater: startingUpdater,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        updaterController.updater.publisher(for: \.canCheckForUpdates)
            .assign(to: &$canCheckForUpdates)
    }

    func checkForUpdates() {
        updaterController.checkForUpdates(nil)
    }
}