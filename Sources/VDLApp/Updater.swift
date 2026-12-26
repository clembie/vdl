import Foundation
import Sparkle
import SwiftUI

/// Sparkle updates of VDL itself, as in ../hap-cutter. (yt-dlp and deno update
/// separately, through ToolsModel.) Only active in a built .app: `swift run` has
/// no Info.plist with a feed URL and public key, and Sparkle would just report an
/// error at launch.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    private let controller: SPUStandardUpdaterController?
    private let feed = FeedOverride()
    @Published var canCheckForUpdates = false

    private init() {
        guard Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil else {
            controller = nil
            return
        }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: feed, userDriverDelegate: nil)
        self.controller = controller
        controller.updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheckForUpdates)
    }

    var isAvailable: Bool { controller != nil }

    func checkForUpdates() { controller?.checkForUpdates(nil) }
}

/// `VDL_FEED_URL` replaces the Info.plist's feed, for trying an update against a
/// local appcast (`make try-sparkle`). Updates must still be signed with the key
/// whose public half is in the Info.plist.
private final class FeedOverride: NSObject, SPUUpdaterDelegate {
    func feedURLString(for updater: SPUUpdater) -> String? {
        ProcessInfo.processInfo.environment["VDL_FEED_URL"]
    }
}

/// "Check for Updates…" in the app menu.
struct CheckForUpdatesButton: View {
    @ObservedObject var updater: Updater

    var body: some View {
        if updater.isAvailable {
            Button("Check for Updates…") { updater.checkForUpdates() }
                .disabled(!updater.canCheckForUpdates)
        }
    }
}
