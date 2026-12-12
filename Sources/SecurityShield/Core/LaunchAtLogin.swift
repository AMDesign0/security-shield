import Foundation
import ServiceManagement

/// Starts the app when the user logs in.
///
/// macOS 13 and later use `SMAppService`, which shows the app under Login Items.
/// Ad-hoc signed builds can be refused there, so a user LaunchAgent is the fallback.
enum LaunchAtLogin {
    private static let agentName = "dev.shield.SecurityShield.login.plist"

    private static var agentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(agentName)")
    }

    static var isEnabled: Bool {
        if #available(macOS 13.0, *) {
            if SMAppService.mainApp.status == .enabled { return true }
        }
        return FileManager.default.fileExists(atPath: agentURL.path)
    }

    static func set(_ enabled: Bool) throws {
        if enabled {
            if #available(macOS 13.0, *) {
                if (try? SMAppService.mainApp.register()) != nil {
                    removeAgent()
                    return
                }
            }
            try writeAgent()
        } else {
            if #available(macOS 13.0, *) {
                try? SMAppService.mainApp.unregister()
            }
            removeAgent()
        }
    }

    private static func writeAgent() throws {
        let bundlePath = Bundle.main.bundlePath
        let plist: [String: Any] = [
            "Label": "dev.shield.SecurityShield.login",
            "ProgramArguments": ["/usr/bin/open", "-a", bundlePath],
            "RunAtLoad": true,
            "KeepAlive": false,
            "LimitLoadToSessionType": "Aqua"
        ]
        try FileManager.default.createDirectory(
            at: agentURL.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o755]
        )
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: agentURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: agentURL.path)
    }

    private static func removeAgent() {
        try? FileManager.default.removeItem(at: agentURL)
    }
}
