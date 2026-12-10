import Foundation

/// Reads the state of every protection layer with one lightweight shell call.
final class ProtectionDetector {
    private let queue = DispatchQueue(label: "shield.detect", qos: .utility)

    private static let script = """
    PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin
    A=/Applications
    L=/Library/LaunchDaemons
    check() {
      id="$1"; app="$2"; job="$3"
      if [ -d "$A/$app.app" ] || [ -f "$L/$job.plist" ]; then echo "$id.installed=1"; else echo "$id.installed=0"; fi
      if pgrep -x "$app" >/dev/null 2>&1; then echo "$id.running=1"; else echo "$id.running=0"; fi
    }
    check lulu LuLu com.objective-see.lulu
    check blockblock BlockBlock com.objective-see.blockblock
    check ransomwhere RansomWhere com.objective-see.ransomwhere
    check oversight OverSight com.objective-see.oversight
    check knockknock KnockKnock com.objective-see.knockknock
    check whatsyoursign WhatsYourSign com.objective-see.whatsyoursign
    if command -v clamd >/dev/null 2>&1 || command -v clamdscan >/dev/null 2>&1; then
      echo "clamd.installed=1"
    else
      echo "clamd.installed=0"
    fi
    if clamdscan --ping=1 >/dev/null 2>&1; then echo "clamd.running=1"; else echo "clamd.running=0"; fi
    if ls /opt/homebrew/var/lib/clamav/main.c[v]d >/dev/null 2>&1 \\
       || ls /usr/local/share/clamav/main.c[v]d >/dev/null 2>&1 \\
       || ls /usr/local/var/lib/clamav/main.c[v]d >/dev/null 2>&1; then
      echo "clamd.db=1"
    else
      echo "clamd.db=0"
    fi
    if command -v brew >/dev/null 2>&1; then echo "brew.installed=1"; else echo "brew.installed=0"; fi
    FW=$(/usr/libexec/ApplicationFirewall/socketfilterfw --getglobalstate 2>/dev/null)
    case "$FW" in
      *"State = 1"*|*"State = 2"*) echo "firewall.installed=1"; echo "firewall.running=1" ;;
      *) echo "firewall.installed=1"; echo "firewall.running=0" ;;
    esac
    """

    func snapshot(completion: @escaping ([String: String]) -> Void) {
        queue.async {
            let result = Shell.shell(Self.script, timeout: 12)
            var values: [String: String] = [:]
            for line in result.output.split(separator: "\n") {
                let parts = line.split(separator: "=", maxSplits: 1)
                guard parts.count == 2 else { continue }
                values[String(parts[0])] = String(parts[1])
            }
            completion(values)
        }
    }

    func modules(from values: [String: String]) -> [ProtectionModule] {
        ModuleKind.allCases.map { kind in
            switch kind {
            case .clamd:
                let installed = values["clamd.installed"] == "1"
                let running = values["clamd.running"] == "1"
                let database = values["clamd.db"] == "1"
                let status: ModuleStatus
                if !installed {
                    status = .notInstalled
                } else if running && database {
                    status = .active
                } else {
                    status = .inactive
                }
                var detail: String
                if !installed {
                    detail = "ClamAV is not installed."
                } else if running && database {
                    detail = "Daemon running with signature database."
                } else if !database {
                    detail = "Signature database is missing."
                } else {
                    detail = "The daemon is not responding."
                }
                return ProtectionModule(kind: kind, status: status, detail: detail)
            case .firewall:
                let running = values["firewall.running"] == "1"
                return ProtectionModule(
                    kind: kind,
                    status: running ? .active : .inactive,
                    detail: running ? "Firewall is enabled." : "Firewall is turned off."
                )
            case _ where kind.onDemand:
                let installed = values["\(kind.rawValue).installed"] == "1"
                return ProtectionModule(
                    kind: kind,
                    status: installed ? .active : .notInstalled,
                    detail: installed ? "Installed. Open it to scan." : "Not installed."
                )
            default:
                let installed = values["\(kind.rawValue).installed"] == "1"
                let running = values["\(kind.rawValue).running"] == "1"
                let status: ModuleStatus = !installed ? .notInstalled : (running ? .active : .inactive)
                let detail: String
                if !installed {
                    detail = "Not installed."
                } else if running {
                    detail = "Running."
                } else {
                    detail = "Installed, not running."
                }
                return ProtectionModule(kind: kind, status: status, detail: detail)
            }
        }
    }
}
