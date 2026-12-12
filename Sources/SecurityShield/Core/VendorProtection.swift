import AppKit
import Foundation

enum VendorProtection {
    enum Failure: LocalizedError {
        case message(String)
        case actionRequired(String)

        var errorDescription: String? {
            switch self {
            case let .message(message), let .actionRequired(message):
                return message
            }
        }
    }

    private struct App {
        let name: String
        let bundleID: String
        var daemon: String? = nil
    }

    private typealias Change = () -> Result<Void, Error>
    private static let queue = DispatchQueue(label: "shield.vendor-controls", qos: .userInitiated)
    private static let finderExtensionID = "com.objective-see.WYS.FinderSync"

    static func snapshot(for kind: ModuleKind) -> (installed: Bool, running: Bool) {
        guard let app = app(for: kind) else { return (false, false) }
        if let daemon = app.daemon {
            let installed = FileManager.default.fileExists(atPath: daemonPlist(daemon))
            let running = installed && daemonIsRunning(daemon) && !vendorPaused(kind)
            return (installed, running)
        }

        let installed = bundleURL(for: app) != nil
        guard installed else { return (false, false) }
        switch kind {
        case .lulu:
            return (true, !runningApps(for: app).isEmpty && !vendorPaused(kind) && luluExtensionIsActive())
        case .whatsyoursign:
            return (true, finderExtensionElection() == true)
        case .oversight:
            return (true, !vendorPaused(kind) && !runningApps(for: app).isEmpty)
        default:
            return (true, !runningApps(for: app).isEmpty)
        }
    }

    static func start(_ kind: ModuleKind, completion: @escaping (Result<Void, Error>) -> Void) {
        guard let app = app(for: kind) else { return completion(unavailable(kind)) }
        if kind == .whatsyoursign {
            return perform({ changeFinderExtension(enabled: true) }, completion: completion)
        }
        if let daemon = app.daemon {
            return perform({ changeDaemon(daemon, enabled: true) }) { result in
                guard case .success = result else { return completion(result) }
                if vendorPaused(kind) {
                    return showToggle(for: kind, enabled: true, completion: completion)
                }
                launch(kind, activate: false, completion: completion)
            }
        }
        let canShowMenu = kind == .oversight || (kind == .lulu && !runningApps(for: app).isEmpty)
        if canShowMenu && vendorPaused(kind) {
            return showToggle(for: kind, enabled: true, completion: completion)
        }
        launch(kind, activate: false, completion: completion)
    }

    static func stop(_ kind: ModuleKind, completion: @escaping (Result<Void, Error>) -> Void) {
        guard let app = app(for: kind) else { return completion(unavailable(kind)) }
        if kind == .lulu {
            return showToggle(for: kind, enabled: false, completion: completion)
        }
        if kind == .whatsyoursign {
            return perform({ changeFinderExtension(enabled: false) }, completion: completion)
        }
        if let daemon = app.daemon {
            return perform({ changeDaemon(daemon, enabled: false) }, completion: completion)
        }

        let running = runningApps(for: app)
        guard !running.isEmpty else { return completion(.success(())) }
        for application in running where !application.isTerminated {
            guard application.terminate() else {
                return completion(.failure(Failure.message("Could not quit \(kind.title).")))
            }
        }
        perform({
            guard waitForState({ runningApps(for: app).isEmpty }) else {
                return .failure(Failure.message("\(kind.title) is still running. Check its window for a quit confirmation."))
            }
            return .success(())
        }, completion: completion)
    }

    static func open(_ kind: ModuleKind, completion: @escaping (Result<Void, Error>) -> Void) {
        launch(kind, activate: true, completion: completion)
    }

    private static func app(for kind: ModuleKind) -> App? {
        switch kind {
        case .lulu: return App(name: "LuLu", bundleID: "com.objective-see.lulu.app")
        case .blockblock: return App(name: "BlockBlock Helper", bundleID: "com.objective-see.blockblock.helper", daemon: "com.objective-see.blockblock")
        case .ransomwhere: return App(name: "RansomWhere Helper", bundleID: "com.objective-see.ransomwhere.helper", daemon: "com.objective-see.ransomwhere")
        case .oversight: return App(name: "OverSight", bundleID: "com.objective-see.oversight")
        case .knockknock: return App(name: "KnockKnock", bundleID: "com.objective-see.KnockKnock")
        case .whatsyoursign: return App(name: "WhatsYourSign", bundleID: "com.objective-see.WYS")
        case .clamd, .firewall: return nil
        }
    }

    private static func bundleURL(for app: App) -> URL? {
        let folders = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        ]
        let candidates = folders.map { $0.appendingPathComponent("\(app.name).app", isDirectory: true) }
        return candidates.first { Bundle(url: $0)?.bundleIdentifier == app.bundleID }
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID)
    }

    private static func runningApps(for app: App) -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).filter { !$0.isTerminated }
    }

    private static func launch(_ kind: ModuleKind, activate: Bool, completion: @escaping (Result<Void, Error>) -> Void) {
        guard let app = app(for: kind), let url = bundleURL(for: app) else {
            return completion(unavailable(kind))
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = activate
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            DispatchQueue.main.async {
                completion(error.map { .failure($0) } ?? .success(()))
            }
        }
    }

    private static func showToggle(for kind: ModuleKind, enabled: Bool, completion: @escaping (Result<Void, Error>) -> Void) {
        open(kind) { result in
            guard case .success = result else { return completion(result) }
            let action = enabled ? "Enable" : "Disable"
            completion(.failure(Failure.actionRequired("Open the \(kind.title) menu in the menu bar and choose \(action).")))
        }
    }

    private static func unavailable(_ kind: ModuleKind) -> Result<Void, Error> {
        .failure(Failure.message("Could not find the \(kind.title) application."))
    }

    private static func vendorPaused(_ kind: ModuleKind) -> Bool {
        if kind == .oversight {
            return UserDefaults.standard.persistentDomain(forName: "com.objective-see.oversight")?["disabled"] as? Bool == true
        }
        guard let name = kind.appName else { return false }
        let url = URL(fileURLWithPath: "/Library/Objective-See/\(name)/preferences.plist")
        guard let data = try? Data(contentsOf: url),
              let values = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
        else { return false }
        return values["disabled"] as? Bool == true
    }

    private static func luluExtensionIsActive() -> Bool {
        let result = Shell.run("/usr/bin/systemextensionsctl", ["list"], timeout: 2)
        return result.output.split(separator: "\n").contains { line in
            line.contains("com.objective-see.lulu.extension") && line.hasSuffix("[activated enabled]")
        }
    }

    private static func finderExtensionElection() -> Bool? {
        let result = Shell.run("/usr/bin/pluginkit", ["-m", "-i", finderExtensionID], timeout: 2)
        guard result.status == 0,
              let line = result.output.split(separator: "\n").first(where: { $0.contains(finderExtensionID) })
        else { return nil }
        return line.first == "+" || line.first == "!"
    }

    private static func changeFinderExtension(enabled: Bool) -> Result<Void, Error> {
        guard finderExtensionElection() != nil else {
            return .failure(Failure.actionRequired("Open WhatsYourSign to configure its Finder extension first."))
        }
        let result = Shell.run("/usr/bin/pluginkit", ["-e", enabled ? "use" : "ignore", "-i", finderExtensionID], timeout: 5)
        guard result.status == 0 else { return .failure(commandFailed(result, "Could not change the WhatsYourSign Finder extension.")) }
        guard waitForState({ finderExtensionElection() == enabled }) else {
            return .failure(Failure.message("Could not confirm the WhatsYourSign Finder extension state."))
        }
        return .success(())
    }

    private static func daemonPlist(_ daemon: String) -> String {
        "/Library/LaunchDaemons/\(daemon).plist"
    }

    private static func daemonIsRunning(_ daemon: String) -> Bool {
        let result = Shell.run("/bin/launchctl", ["print", "system/\(daemon)"], timeout: 2)
        return result.status == 0 && result.output.contains("\n\tstate = running\n")
    }

    private static func changeDaemon(_ daemon: String, enabled: Bool) -> Result<Void, Error> {
        let target = "system/\(daemon)"
        let plist = daemonPlist(daemon)
        let loaded = Shell.run("/bin/launchctl", ["print", target], timeout: 2).status == 0
        if enabled && !FileManager.default.fileExists(atPath: plist) {
            return .failure(Failure.message("The protection service is missing. Reinstall the vendor tool."))
        }
        if !enabled && !loaded { return .success(()) }
        if enabled && loaded && daemonIsRunning(daemon) { return .success(()) }

        // Only app-defined Objective-See labels and plist paths enter this command.
        let command = enabled
            ? (loaded ? "/bin/launchctl kickstart \(target)" : "/bin/launchctl bootstrap system \(plist)")
            : "/bin/launchctl bootout \(target)"
        let script = "do shell script \"\(command)\" with administrator privileges"
        let result = Shell.run("/usr/bin/osascript", ["-e", script], timeout: 120)
        guard result.status == 0 else { return .failure(commandFailed(result, "Could not change the protection service.")) }
        guard waitForState({ daemonIsRunning(daemon) == enabled }) else {
            return .failure(Failure.message("Could not confirm the protection service state."))
        }
        return .success(())
    }

    private static func commandFailed(_ result: ShellResult, _ message: String) -> Failure {
        let detail = result.combined.trimmingCharacters(in: .whitespacesAndNewlines)
        return .message(detail.isEmpty ? message : message + "\n" + detail)
    }

    private static func waitForState(_ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(4)
        repeat {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.2)
        } while Date() < deadline
        return false
    }

    private static func perform(_ work: @escaping Change, completion: @escaping (Result<Void, Error>) -> Void) {
        queue.async {
            let result = work()
            DispatchQueue.main.async { completion(result) }
        }
    }
}
