import Combine
import Foundation
import Sparkle

enum AppVersion {
    static let display: String = {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.7"
        let channel = Bundle.main.object(forInfoDictionaryKey: "ShieldReleaseChannel") as? String ?? "Beta"
        return channel.isEmpty ? version : "\(version) (\(channel))"
    }()
}

@MainActor
final class AppUpdater: ObservableObject {
    static let shared = AppUpdater()

    let isConfigured: Bool
    @Published private(set) var canCheck = false
    @Published private(set) var automaticUpdates = false

    private var controller: SPUStandardUpdaterController?

    private init() {
        let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String
        let url = feed.flatMap { URLComponents(string: $0) }
        isConfigured = url?.scheme == "https"
            && url?.host == "raw.githubusercontent.com"
            && key.flatMap { Data(base64Encoded: $0) }?.count == 32
    }

    func start() {
        guard isConfigured, controller == nil else { return }
        let controller = SPUStandardUpdaterController(
            startingUpdater: false,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        self.controller = controller
        let updater = controller.updater
        updater.publisher(for: \.canCheckForUpdates, options: [.initial, .new])
            .assign(to: &$canCheck)
        updater.publisher(for: \.automaticallyChecksForUpdates, options: [.initial, .new])
            .combineLatest(updater.publisher(for: \.automaticallyDownloadsUpdates, options: [.initial, .new]))
            .map { $0 && $1 }
            .assign(to: &$automaticUpdates)
        controller.startUpdater()
    }

    func check() {
        guard canCheck else { return }
        controller?.checkForUpdates(nil)
    }

    func setAutomaticUpdates(_ enabled: Bool) {
        guard let updater = controller?.updater else { return }
        if enabled {
            updater.automaticallyChecksForUpdates = true
            updater.automaticallyDownloadsUpdates = true
        } else {
            updater.automaticallyDownloadsUpdates = false
            updater.automaticallyChecksForUpdates = false
        }
    }
}
