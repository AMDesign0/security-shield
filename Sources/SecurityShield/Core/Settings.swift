import Foundation

final class Settings: ObservableObject {
    private enum Key {
        static let watchDownloads = "watch.downloads"
        static let watchDesktop = "watch.desktop"
        static let watchApplications = "watch.applications"
        static let yaraEnabled = "scan.yara"
        static let clamAVPaused = "scan.clamAVPaused"
        static let maxFileSize = "scan.maxFileSizeMB"
        static let unlimitedFileSize = "scan.unlimitedFileSize"
        static let alertsEnabled = "alerts.enabled"
        static let autoUpdate = "update.auto"
        static let lastUpdate = "update.last"
        static let allowlist = "allowlist.paths"
    }

    private let defaults = UserDefaults.standard
    var onChange: (() -> Void)?

    @Published var watchDownloads: Bool {
        didSet { defaults.set(watchDownloads, forKey: Key.watchDownloads); onChange?() }
    }
    @Published var watchDesktop: Bool {
        didSet { defaults.set(watchDesktop, forKey: Key.watchDesktop); onChange?() }
    }
    @Published var watchApplications: Bool {
        didSet { defaults.set(watchApplications, forKey: Key.watchApplications); onChange?() }
    }
    @Published var yaraEnabled: Bool {
        didSet { defaults.set(yaraEnabled, forKey: Key.yaraEnabled) }
    }
    var clamAVPaused: Bool {
        get { defaults.bool(forKey: Key.clamAVPaused) }
        set { defaults.set(newValue, forKey: Key.clamAVPaused) }
    }
    @Published var maxFileSizeMB: Int {
        didSet { defaults.set(maxFileSizeMB, forKey: Key.maxFileSize) }
    }
    @Published var unlimitedFileSize: Bool {
        didSet { defaults.set(unlimitedFileSize, forKey: Key.unlimitedFileSize) }
    }
    @Published var alertsEnabled: Bool {
        didSet { defaults.set(alertsEnabled, forKey: Key.alertsEnabled) }
    }
    @Published var autoUpdateSignatures: Bool {
        didSet { defaults.set(autoUpdateSignatures, forKey: Key.autoUpdate) }
    }
    @Published var lastSignatureUpdate: Date? {
        didSet { defaults.set(lastSignatureUpdate, forKey: Key.lastUpdate) }
    }
    @Published private(set) var allowlist: [String] {
        didSet { defaults.set(allowlist, forKey: Key.allowlist) }
    }

    init() {
        defaults.register(defaults: [
            Key.watchDownloads: true,
            Key.watchDesktop: true,
            Key.watchApplications: false,
            Key.yaraEnabled: true,
            Key.maxFileSize: 200,
            Key.unlimitedFileSize: false,
            Key.alertsEnabled: true,
            Key.autoUpdate: true
        ])
        watchDownloads = defaults.bool(forKey: Key.watchDownloads)
        watchDesktop = defaults.bool(forKey: Key.watchDesktop)
        watchApplications = defaults.bool(forKey: Key.watchApplications)
        yaraEnabled = defaults.bool(forKey: Key.yaraEnabled)
        maxFileSizeMB = defaults.integer(forKey: Key.maxFileSize)
        unlimitedFileSize = defaults.bool(forKey: Key.unlimitedFileSize)
        alertsEnabled = defaults.bool(forKey: Key.alertsEnabled)
        autoUpdateSignatures = defaults.bool(forKey: Key.autoUpdate)
        lastSignatureUpdate = defaults.object(forKey: Key.lastUpdate) as? Date
        allowlist = defaults.stringArray(forKey: Key.allowlist) ?? []
    }

    /// Largest file to scan in bytes. `nil` means no limit.
    var maxFileSizeBytes: Int64? {
        unlimitedFileSize ? nil : Int64(maxFileSizeMB) * 1_048_576
    }

    var yaraRulesFolder: URL {
        Seed.rulesFolder
    }

    var watchedFolders: [URL] {
        var folders: [URL] = []
        let home = FileManager.default.homeDirectoryForCurrentUser
        if watchDownloads { folders.append(home.appendingPathComponent("Downloads", isDirectory: true)) }
        if watchDesktop { folders.append(home.appendingPathComponent("Desktop", isDirectory: true)) }
        if watchApplications { folders.append(URL(fileURLWithPath: "/Applications", isDirectory: true)) }
        return folders
    }

    func addToAllowlist(_ url: URL) {
        let path = url.standardizedFileURL.path
        guard !path.isEmpty, !allowlist.contains(path) else { return }
        allowlist.append(path)
    }

    func removeFromAllowlist(_ path: String) {
        allowlist.removeAll { $0 == path }
    }

    static func isAllowed(_ url: URL, paths: [String]) -> Bool {
        let path = url.standardizedFileURL.path
        return paths.contains { allowed in
            path == allowed || path.hasPrefix(allowed.hasSuffix("/") ? allowed : allowed + "/")
        }
    }
}
