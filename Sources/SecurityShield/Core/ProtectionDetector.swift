import Foundation

final class ProtectionDetector {
    private let queue = DispatchQueue(label: "shield.detect", qos: .utility)

    func snapshot(clamAVPaused: Bool, completion: @escaping ([ProtectionModule]) -> Void) {
        queue.async {
            completion(ModuleKind.allCases.map { kind in
                switch kind {
                case .clamd: return Self.clamAVModule(paused: clamAVPaused)
                case .firewall: return Self.firewallModule()
                default: return Self.vendorModule(kind)
                }
            })
        }
    }

    private static func clamAVModule(paused: Bool) -> ProtectionModule {
        let service = ClamAVService.status()
        guard service.isInstalled else {
            return ProtectionModule(kind: .clamd, status: .notInstalled, detail: "ClamAV is not installed.")
        }

        let detail: String
        if paused {
            detail = "ClamAV scanning is stopped in Security Shield."
        } else if ClamAVService.ransomWhereBlockPath != nil {
            detail = "RansomWhere has a Block rule for ClamAV. Open ClamAV for details."
        } else if service.isResponding {
            detail = "Daemon running with signature database."
        } else if !service.hasConfiguration {
            detail = "ClamAV needs a daemon configuration."
        } else if !service.hasDatabase {
            detail = "Signature database is missing."
        } else if service.isLoaded || service.hasDaemonProcess {
            detail = "The daemon is starting or not responding. Open ClamAV to see the log."
        } else {
            detail = "Daemon is off. ClamAV scans on demand."
        }
        return ProtectionModule(
            kind: .clamd,
            status: service.isResponding && !paused ? .active : .inactive,
            detail: detail,
            canStart: paused || (service.hasDatabase && !service.isResponding),
            canStop: service.isResponding || service.isLoaded || service.hasDaemonProcess || (!paused && service.hasDatabase),
            canOpen: true,
            needsSetup: !service.isResponding && (!service.hasConfiguration || !service.hasDatabase)
        )
    }

    private static func firewallModule() -> ProtectionModule {
        let enabled = FirewallProtection.isEnabled()
        let detail = enabled.map { $0 ? "Firewall is enabled." : "Firewall is turned off." }
        return ProtectionModule(
            kind: .firewall,
            status: enabled == true ? .active : .inactive,
            detail: detail ?? "macOS did not report the firewall state.",
            canStart: enabled != true,
            canStop: enabled != false,
            canOpen: true
        )
    }

    private static func vendorModule(_ kind: ModuleKind) -> ProtectionModule {
        let state = VendorProtection.snapshot(for: kind)
        guard state.installed else {
            return ProtectionModule(kind: kind, status: .notInstalled, detail: "Not installed.")
        }

        let status: ModuleStatus
        let detail: String
        switch kind {
        case .knockknock:
            status = state.running ? .active : .ready
            detail = state.running ? "App is running." : "Ready to scan startup items on demand."
        case .whatsyoursign:
            status = state.running ? .active : .inactive
            detail = state.running ? "Finder extension is enabled." : "Finder extension is turned off."
        case .lulu:
            status = state.running ? .active : .inactive
            detail = state.running ? "Network filter is enabled." : "Network filter is turned off."
        default:
            status = state.running ? .active : .inactive
            detail = state.running ? "Running." : "Installed, not running."
        }
        return ProtectionModule(
            kind: kind, status: status, detail: detail,
            canStart: !state.running, canStop: state.running, canOpen: true
        )
    }
}
