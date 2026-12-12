import Darwin
import Foundation

enum ClamAVService {
    struct Status {
        let isInstalled: Bool
        let isResponding: Bool
        let isLoaded: Bool
        let hasDaemonProcess: Bool
        let hasConfiguration: Bool
        let hasDatabase: Bool
    }

    static let launchLabels = ["sh.brew.clamav", "homebrew.mxcl.clamav"]

    private static var daemon: String? { Shell.findTool("clamd") }
    static var scanner: String? { Shell.findTool("clamdscan") }

    static var prefix: String? {
        guard let tool = scanner ?? daemon else { return nil }
        return URL(fileURLWithPath: tool).deletingLastPathComponent().deletingLastPathComponent().path
    }

    static var configPath: String? {
        guard let prefix else { return nil }
        return "\(prefix)/etc/clamav/clamd.conf"
    }

    static var configurationArguments: [String] {
        guard let configPath, FileManager.default.isReadableFile(atPath: configPath) else { return [] }
        return ["--config-file=\(configPath)"]
    }

    static var logPath: String? {
        if let path = configurationValue("LogFile"), path.hasPrefix("/") { return path }
        return prefix.map { "\($0)/var/log/clamav.log" }
    }

    static var ransomWhereBlockPath: String? {
        guard let daemon else { return nil }
        let canonicalPath = URL(fileURLWithPath: daemon).standardizedFileURL.resolvingSymlinksInPath().path
        let rulesURL = URL(fileURLWithPath: "/Library/Objective-See/RansomWhere/rules.plist")
        guard let rulesData = try? Data(contentsOf: rulesURL),
              let rules = try? PropertyListSerialization.propertyList(from: rulesData, format: nil) as? [String: Any],
              let action = rules[canonicalPath] as? NSNumber, !action.boolValue else { return nil }
        return canonicalPath
    }

    static func recentLog() -> String {
        guard let logPath, FileManager.default.isReadableFile(atPath: logPath) else { return "" }
        let result = Shell.run("/usr/bin/tail", ["-c", "16384", logPath], timeout: 2)
        guard result.status == 0 else { return "" }
        return result.output.split(separator: "\n").suffix(24).joined(separator: "\n")
    }

    static func status() -> Status {
        let installed = daemon != nil || scanner != nil
        let responding = installed && ping()
        return Status(
            isInstalled: installed,
            isResponding: responding,
            isLoaded: installed && isLoaded(),
            hasDaemonProcess: responding || (installed && Shell.run("/usr/bin/pgrep", ["-x", "clamd"], timeout: 2).status == 0),
            hasConfiguration: !configurationArguments.isEmpty,
            hasDatabase: responding || hasDatabase()
        )
    }

    static func isLoaded() -> Bool {
        let domains = ["gui/\(getuid())", "user/\(getuid())", "system"]
        return domains.contains { domain in
            launchLabels.contains { label in
                Shell.run("/bin/launchctl", ["print", "\(domain)/\(label)"], timeout: 1).status == 0
            }
        }
    }

    private static func ping() -> Bool {
        if let socket = configurationValue("LocalSocket"), socket.hasPrefix("/") {
            let result = Shell.run("/bin/sh", [
                "-c", "printf 'nPING\\n' | /usr/bin/nc -U -w 1 \"$1\"", "clamd-ping", socket
            ], timeout: 2)
            return result.status == 0 && result.output.trimmingCharacters(in: .whitespacesAndNewlines) == "PONG"
        }
        guard let scanner else { return false }
        let result = Shell.run(scanner, configurationArguments + ["--ping=1"], timeout: 2)
        return result.status == 0 && result.output.split(whereSeparator: \.isNewline).contains("PONG")
    }

    private static func hasDatabase() -> Bool {
        guard let prefix else { return false }
        let paths: [String]
        if let directory = configurationValue("DatabaseDirectory") {
            paths = [directory]
        } else {
            paths = ["\(prefix)/var/lib/clamav", "\(prefix)/share/clamav"]
        }
        return paths.contains { path in
            ["cvd", "cld"].contains { FileManager.default.isReadableFile(atPath: "\(path)/main.\($0)") }
        }
    }

    private static func configurationValue(_ option: String) -> String? {
        guard let configPath,
              (try? URL(fileURLWithPath: configPath).resolvingSymlinksInPath()
                  .resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              let configuration = try? String(contentsOfFile: configPath, encoding: .utf8) else { return nil }
        for line in configuration.split(whereSeparator: \.isNewline) {
            let fields = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
            if fields.count == 2, fields[0] == option {
                return fields[1].trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }
}
