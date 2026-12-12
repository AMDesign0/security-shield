import SwiftUI
import AppKit

final class AppState: ObservableObject {
    static let shared = AppState()

    struct EngineNotice {
        let title: String
        let message: String
    }

    @Published private(set) var modules: [ProtectionModule] = ProtectionModule.placeholders
    @Published private(set) var quarantine: [QuarantineItem] = []
    @Published private(set) var events: [AuditEntry] = []
    @Published var scanResults: [ScanOutcome]? = nil
    @Published private(set) var scanActivity: String? = nil
    @Published private(set) var lastCheck = Date()
    @Published private(set) var isRefreshing = false
    @Published private(set) var installerBusy = false
    @Published private(set) var installerOutput: [String] = []
    @Published private var busyEngines: Set<ModuleKind> = []
    @Published var showInstallerSheet = false
    @Published var showClamAVDetails = false
    @Published var engineNotice: EngineNotice?
    @Published var setupHint: String? = nil

    let settings = Settings()
    let audit = AuditLog()
    let quarantineStore = QuarantineStore()
    let installer = Installer()

    private let detector = ProtectionDetector()
    private let watcher = FolderWatcher()
    private let notifier = Notifier()
    private let scanQueue = DispatchQueue(label: "shield.scan", qos: .utility)
    private var timer: Timer?
    private var updateTimer: Timer?
    private var installerAction: String?
    private var refreshPending = false
    private var started = false
    private var pendingAutomaticScans: Set<URL> = []
    private var automaticScanInProgress = false

    // MARK: - Derived state

    var activeCount: Int { modules.filter { $0.status.isProtected }.count }
    var allActive: Bool { !modules.isEmpty && activeCount == modules.count }
    var missingModules: [ProtectionModule] { modules.filter { $0.status == .notInstalled } }

    var shieldSymbol: String {
        if allActive { return "checkmark.shield.fill" }
        return "exclamationmark.shield.fill"
    }

    var statusHeadline: String {
        if allActive { return "All layers active" }
        if activeCount == 0 { return "Protection is off" }
        return "\(modules.count - activeCount) layer\(modules.count - activeCount == 1 ? "" : "s") need attention"
    }

    var statusColor: Color {
        allActive ? ModuleStatus.active.color : ModuleStatus.inactive.color
    }

    // MARK: - Lifecycle

    func start() {
        guard !started else { return }
        started = true

        Seed.prepare()
        notifier.register()
        notifier.onAction = { [weak self] action, id in
            self?.handleNotificationAction(action, id: id)
        }
        audit.onChange = { [weak self] entries in
            self?.events = entries
        }
        settings.onChange = { [weak self] in
            self?.applyWatchers()
        }
        installer.onOutput = { [weak self] text in
            guard let self, !text.isEmpty else { return }
            self.installerOutput.append(contentsOf: text.split(separator: "\n").map(String.init))
            if self.installerOutput.count > 400 {
                self.installerOutput.removeFirst(self.installerOutput.count - 400)
            }
        }
        installer.onFinish = { [weak self] success in
            guard let self else { return }
            self.installerBusy = false
            if success && self.installerAction == "update" {
                self.settings.lastSignatureUpdate = Date()
                self.audit.add(.update, "ClamAV signatures updated.")
            } else if success && self.installerAction == "stop" {
                self.settings.clamAVPaused = true
                self.audit.add(.system, "ClamAV stopped.")
            } else if success && (self.installerAction == "start" || self.installerAction == "setup") {
                self.settings.clamAVPaused = false
                self.audit.add(.system, "ClamAV started.")
            } else if success {
                self.audit.add(.system, "Install or setup finished.")
            } else if self.installerAction == "start" || self.installerAction == "stop" {
                self.audit.add(.system, "Could not \(self.installerAction == "start" ? "start" : "stop") ClamAV. Check the service output.")
            } else {
                self.audit.add(.system, "Install or setup did not finish.")
            }
            self.installerAction = nil
            self.refresh()
        }

        events = audit.entries
        quarantine = quarantineStore.all()

        watcher.onNewFiles = { [weak self] urls in
            self?.scan(urls: urls, automated: true)
        }
        watcher.onError = { [weak self] message in self?.audit.add(.system, message) }
        applyWatchers()
        refresh()

        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        if let timer { RunLoop.main.add(timer, forMode: .common) }

        updateTimer = Timer.scheduledTimer(withTimeInterval: 21_600, repeats: true) { [weak self] _ in
            self?.runScheduledUpdateIfNeeded()
        }
        if let updateTimer { RunLoop.main.add(updateTimer, forMode: .common) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 120) { [weak self] in
            self?.runScheduledUpdateIfNeeded()
        }
    }

    private func runScheduledUpdateIfNeeded() {
        guard settings.autoUpdateSignatures else { return }
        if let last = settings.lastSignatureUpdate, Date().timeIntervalSince(last) < 86_400 { return }
        guard let freshclam = Shell.findTool("freshclam") else { return }

        let configPaths = [
            "/opt/homebrew/etc/clamav/freshclam.conf",
            "/usr/local/etc/clamav/freshclam.conf"
        ]
        let config = configPaths.first { FileManager.default.fileExists(atPath: $0) }
        guard let config else { return }

        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = Shell.run(freshclam, ["--quiet", "--config-file=\(config)"], timeout: 900)
            DispatchQueue.main.async {
                guard let self else { return }
                if result.status == 0 {
                    self.settings.lastSignatureUpdate = Date()
                    self.audit.add(.update, "ClamAV signatures updated in the background.")
                } else {
                    self.audit.add(.system, "Background signature update failed. Check the ClamAV setup.")
                }
            }
        }
    }

    private func applyWatchers() {
        watcher.update(folders: settings.watchedFolders)
    }

    // MARK: - Status

    func refresh() {
        guard !isRefreshing else {
            refreshPending = true
            return
        }
        isRefreshing = true
        detector.snapshot(clamAVPaused: settings.clamAVPaused) { [weak self] modules in
            DispatchQueue.main.async {
                guard let self else { return }
                self.modules = modules
                self.lastCheck = Date()
                self.isRefreshing = false
                if self.refreshPending {
                    self.refreshPending = false
                    self.refresh()
                }
            }
        }
    }

    // MARK: - Scanning

    func scan(urls: [URL], automated: Bool = false) {
        let targets: [URL]
        if automated {
            pendingAutomaticScans.formUnion(urls)
            guard !automaticScanInProgress, !pendingAutomaticScans.isEmpty else { return }
            targets = Array(pendingAutomaticScans)
            pendingAutomaticScans.removeAll()
            automaticScanInProgress = true
        } else {
            targets = urls
        }
        guard !targets.isEmpty else {
            if !automated { scanResults = [] }
            return
        }

        scanActivity = "Preparing scan…"
        let rules = settings.yaraRulesFolder
        let useYARA = settings.yaraEnabled
        let maxBytes = settings.maxFileSizeBytes
        let allowlist = settings.allowlist
        let watchedFolders = automated ? settings.watchedFolders.map(\.standardizedFileURL) : nil

        scanQueue.async { [weak self] in
            guard let self else { return }
            let (files, skipped) = Self.expand(targets, allowlist: allowlist, watchedFolders: watchedFolders)
            var results = skipped

            for (index, file) in files.enumerated() {
                DispatchQueue.main.async {
                    self.scanActivity = files.count == 1
                        ? "Scanning \(file.lastPathComponent)…"
                        : "Scanning \(file.lastPathComponent) (\(index + 1) of \(files.count))"
                }

                var outcome = ScanEngine.scan(
                    file: file, useYARA: useYARA, rulesFolder: rules, maxBytes: maxBytes,
                    useClamAV: !self.settings.clamAVPaused
                )

                if outcome.isThreat {
                    do {
                        let item = try self.quarantineStore.quarantine(url: file, outcome: outcome)
                        outcome.quarantined = true
                        let response = outcome.identity.map { ThreatProcessResponse.stop(executable: item.storedURL, matching: $0) }
                        DispatchQueue.main.async {
                            self.quarantine = self.quarantineStore.all()
                            self.audit.add(.threat, "Blocked \(item.fileName): \(item.detections.joined(separator: ", ")).")
                            if let message = response?.message {
                                self.audit.add(.threat, "\(item.fileName): \(message)")
                            }
                            if self.settings.alertsEnabled {
                                self.notifier.requestAuthorization()
                                self.notifier.notifyThreat(item, processMessage: response?.message)
                            }
                        }
                    } catch {
                        let reason = "Could not quarantine \(file.lastPathComponent): \(error.localizedDescription)"
                        outcome.error = [outcome.error, reason].compactMap { $0 }.joined(separator: " ")
                        DispatchQueue.main.async {
                            self.audit.add(.threat, reason)
                            if self.settings.alertsEnabled {
                                self.notifier.requestAuthorization()
                                self.notifier.notifyScanError(reason)
                            }
                        }
                    }
                }

                results.append(outcome)
            }

            DispatchQueue.main.async {
                self.scanActivity = nil
                if !automated {
                    self.scanResults = results
                }
                self.quarantine = self.quarantineStore.all()

                let threats = results.filter { $0.isThreat }.count
                if results.count > 1 || threats > 0 {
                    self.audit.add(.scan, "Scanned \(results.count) file(s). \(threats) threat(s) found.")
                }
                if let error = results.compactMap({ $0.error }).first {
                    self.audit.add(.system, error)
                }
                if automated {
                    self.automaticScanInProgress = false
                    self.scan(urls: [], automated: true)
                }
            }
        }
    }

    private static func expand(_ urls: [URL], allowlist: [String], watchedFolders: [URL]?) -> ([URL], [ScanOutcome]) {
        let fm = FileManager.default
        var files: [URL] = []
        var skipped: [ScanOutcome] = []
        let limit = watchedFolders == nil ? 5000 : Int.max
        let excluded = allowlist + [Seed.supportFolder.path]
        var seen: Set<URL> = []

        targets: for url in urls {
            let url = url.standardizedFileURL
            let resolvedParent = url.deletingLastPathComponent().resolvingSymlinksInPath()
            let target = resolvedParent.appendingPathComponent(url.lastPathComponent)
            if let watchedFolders {
                guard watchedFolders.contains(where: { FolderWatcher.contains(target, in: $0) }),
                      !FolderWatcher.isPartialDownload(target) else { continue }
            }
            if Settings.isAllowed(url, paths: excluded) || Settings.isAllowed(target, paths: excluded) {
                continue
            }
            guard files.count < limit else {
                skipped.append(.incomplete(target, "Stopped at the \(limit)-file limit."))
                break
            }

            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if values?.isDirectory != true || values?.isSymbolicLink == true {
                if watchedFolders != nil, FileIdentity(at: target) == nil { continue }
                if seen.insert(target).inserted { files.append(target) }
                continue
            }
            var unreadable: URL?
            guard let enumerator = fm.enumerator(
                at: target,
                includingPropertiesForKeys: [.isRegularFileKey],
                errorHandler: { file, _ in
                    unreadable = unreadable ?? file
                    return true
                }
            ) else {
                skipped.append(.incomplete(target, "Could not list directory contents."))
                continue
            }
            for case let file as URL in enumerator {
                if Settings.isAllowed(file, paths: excluded) || (watchedFolders != nil && FolderWatcher.isPartialDownload(file)) {
                    enumerator.skipDescendants()
                    continue
                }
                do {
                    guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
                } catch {
                    unreadable = unreadable ?? file
                    continue
                }
                guard files.count < limit else {
                    skipped.append(.incomplete(target, "Stopped at the \(limit)-file limit."))
                    break targets
                }
                if seen.insert(file.standardizedFileURL).inserted { files.append(file) }
            }
            if let unreadable {
                skipped.append(.incomplete(unreadable, "Could not read some items in \(target.lastPathComponent)."))
            }
        }
        return (files, skipped)
    }

    // MARK: - Quarantine actions

    func restore(_ item: QuarantineItem) {
        do {
            let destination = try quarantineStore.restore(item)
            audit.add(.info, "Restored \(item.fileName).")
            quarantine = quarantineStore.all()
            NSWorkspace.shared.activateFileViewerSelecting([destination])
        } catch {
            audit.add(.system, "Could not restore \(item.fileName): \(error.localizedDescription)")
        }
    }

    func deletePermanently(_ item: QuarantineItem) {
        do {
            try quarantineStore.delete(item)
            audit.add(.info, "Deleted \(item.fileName) from quarantine.")
        } catch {
            audit.add(.system, "Could not delete \(item.fileName): \(error.localizedDescription)")
        }
        quarantine = quarantineStore.all()
    }

    func handleNotificationAction(_ action: String, id: UUID) {
        guard let item = quarantineStore.all().first(where: { $0.id == id }) else { return }
        switch action {
        case "DELETE":
            deletePermanently(item)
        case "RESTORE":
            restore(item)
        case "VIRUSTOTAL":
            if let url = item.virusTotalURL {
                NSWorkspace.shared.open(url)
            }
        default:
            break
        }
    }

    // MARK: - Management actions

    func isEngineBusy(_ kind: ModuleKind) -> Bool {
        busyEngines.contains(kind) || (kind == .clamd && installerBusy)
    }

    func start(_ kind: ModuleKind) { setRunning(true, kind: kind) }

    func stop(_ kind: ModuleKind) { setRunning(false, kind: kind) }

    private func setRunning(_ running: Bool, kind: ModuleKind) {
        guard !isEngineBusy(kind), let module = modules.first(where: { $0.kind == kind }),
              running ? module.canStart : module.canStop else { return }

        if kind == .clamd {
            installerAction = running ? "start" : "stop"
            installerBusy = true
            installerOutput = []
            showInstallerSheet = true
            if running {
                installer.startClamd()
            } else {
                installer.stopClamd()
            }
            return
        }

        busyEngines.insert(kind)
        let completion: (String?) -> Void = { [weak self] error in
            guard let self else { return }
            self.busyEngines.remove(kind)
            if let error {
                self.reportEngineError(running ? "start" : "stop", kind: kind, detail: error)
            } else {
                self.audit.add(.system, "\(kind.title) \(running ? "started" : "stopped").")
            }
            self.refresh()
        }
        if kind == .firewall {
            FirewallProtection.setEnabled(running, completion: completion)
        } else {
            let finished: (Result<Void, Error>) -> Void = { [weak self] result in
                switch result {
                case .success: completion(nil)
                case .failure(VendorProtection.Failure.actionRequired(let instructions)):
                    self?.busyEngines.remove(kind)
                    self?.engineNotice = EngineNotice(title: kind.title, message: instructions)
                    self?.refresh()
                case .failure(let error): completion(error.localizedDescription)
                }
            }
            if running {
                VendorProtection.start(kind, completion: finished)
            } else {
                VendorProtection.stop(kind, completion: finished)
            }
        }
    }

    func install(_ kind: ModuleKind) {
        guard !installerBusy else { return }
        installerAction = "install"
        installerBusy = true
        installerOutput = []
        showInstallerSheet = true
        installer.install([kind])
    }

    func installMissing() {
        let kinds = missingModules.map { $0.kind }
        guard !kinds.isEmpty else {
            setupHint = "Every layer is already installed."
            return
        }
        guard !installerBusy else { return }
        installerAction = "install"
        installerBusy = true
        installerOutput = []
        showInstallerSheet = true
        installer.install(kinds)
    }

    func setupClamAV() {
        guard !installerBusy else { return }
        installerAction = "setup"
        installerBusy = true
        installerOutput = []
        showInstallerSheet = true
        installer.setupClamAV()
    }

    func updateSignatures() {
        guard !installerBusy else { return }
        installerAction = "update"
        installerBusy = true
        installerOutput = []
        showInstallerSheet = true
        installer.updateSignatures()
    }

    func open(_ kind: ModuleKind) {
        switch kind {
        case .clamd:
            showClamAVDetails = true
        case .firewall:
            if !NSWorkspace.shared.open(FirewallProtection.settingsURL) {
                reportEngineError("open", kind: kind, detail: "System Settings could not open the firewall pane.")
            }
        default:
            VendorProtection.open(kind) { [weak self] result in
                if case .failure(let error) = result {
                    self?.reportEngineError("open", kind: kind, detail: error.localizedDescription)
                }
            }
        }
    }

    private func reportEngineError(_ action: String, kind: ModuleKind, detail: String) {
        let message = "Could not \(action) \(kind.title). \(detail)"
        engineNotice = EngineNotice(title: "Engine Action Failed", message: message)
        audit.add(.system, message)
    }

    // MARK: - Alerts

    func enableAlerts(_ enabled: Bool) {
        settings.alertsEnabled = enabled
        if enabled {
            notifier.requestAuthorization { [weak self] granted in
                guard let self else { return }
                if !granted {
                    self.audit.add(.system, "Notification permission was not granted. Threats still move to quarantine.")
                }
            }
        }
    }

    func clearLog() {
        audit.clear()
        events = []
    }

    func revealQuarantineFolder() {
        NSWorkspace.shared.activateFileViewerSelecting([Seed.quarantineFolder])
    }

    func revealRulesFolder() {
        Seed.prepare()
        NSWorkspace.shared.open(Seed.rulesFolder)
    }
}
