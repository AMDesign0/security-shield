import Foundation

enum FirewallProtection {
    private static let executable = "/usr/libexec/ApplicationFirewall/socketfilterfw"
    private static let queue = DispatchQueue(label: "shield.firewall", qos: .userInitiated)

    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension?Firewall")!

    static func isEnabled() -> Bool? {
        let result = Shell.run(executable, ["--getglobalstate"], timeout: 3)
        guard result.status == 0 else { return nil }
        if result.output.contains("State = 0") { return false }
        if result.output.contains("State = 1") || result.output.contains("State = 2") { return true }
        return nil
    }

    static func setEnabled(_ enabled: Bool, completion: @escaping (String?) -> Void) {
        let setting = enabled ? "on" : "off"
        let script = "do shell script \"\(executable) --setglobalstate \(setting)\" with administrator privileges"
        queue.async {
            let result = Shell.run("/usr/bin/osascript", ["-e", script], timeout: 120)
            let detail = result.combined.trimmingCharacters(in: .whitespacesAndNewlines)
            let error: String?
            if result.status == 0, isEnabled() == enabled {
                error = nil
            } else if detail.contains("(-128)") {
                error = "The authorization request was canceled."
            } else {
                error = detail.isEmpty ? "macOS did not confirm the requested firewall state." : detail
            }
            DispatchQueue.main.async { completion(error) }
        }
    }
}
