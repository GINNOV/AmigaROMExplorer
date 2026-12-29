import Cocoa
import Quartz
import SwiftUI

final class PreviewViewController: NSViewController, QLPreviewingController {
    func preparePreviewOfFile(at url: URL) async throws {
        let inspection = try await Task.detached(priority: .userInitiated) {
            try ROMBinaryInspector.inspect(url: url, maxBytes: 16 * 1024 * 1024)
        }.value

        let hostingController = NSHostingController(rootView: ROMQuickLookView(inspection: inspection))
        children.forEach { child in
            child.view.removeFromSuperview()
            child.removeFromParent()
        }
        addChild(hostingController)
        view.addSubview(hostingController.view)
        hostingController.view.frame = view.bounds
        hostingController.view.autoresizingMask = [.width, .height]
        preferredContentSize = NSSize(width: 560, height: 420)
    }
}
