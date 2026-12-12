import SwiftUI

enum ModuleKind: String, CaseIterable, Identifiable, Codable {
    case lulu
    case blockblock
    case ransomwhere
    case oversight
    case knockknock
    case whatsyoursign
    case clamd
    case firewall

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lulu: return "LuLu"
        case .blockblock: return "BlockBlock"
        case .ransomwhere: return "RansomWhere?"
        case .oversight: return "OverSight"
        case .knockknock: return "KnockKnock"
        case .whatsyoursign: return "WhatsYourSign"
        case .clamd: return "ClamAV Engine"
        case .firewall: return "macOS Firewall"
        }
    }

    var role: String {
        switch self {
        case .lulu: return "Outgoing firewall"
        case .blockblock: return "Persistence protection"
        case .ransomwhere: return "Ransomware protection"
        case .oversight: return "Camera and microphone"
        case .knockknock: return "Startup item scanner"
        case .whatsyoursign: return "Code signature check"
        case .clamd: return "Signature scanning"
        case .firewall: return "Built-in network filter"
        }
    }

    var summary: String {
        switch self {
        case .lulu: return "Blocks unwanted outbound connections."
        case .blockblock: return "Warns when software installs itself to run at login or boot."
        case .ransomwhere: return "Stops new processes that encrypt your files."
        case .oversight: return "Alerts when an app uses the camera or microphone."
        case .knockknock: return "Lists software that starts at login or boot, on demand."
        case .whatsyoursign: return "Shows who signed a file, from the Finder menu, on demand."
        case .clamd: return "Scans files with the ClamAV virus database."
        case .firewall: return "Filters incoming connections for all apps."
        }
    }

    var symbol: String {
        switch self {
        case .lulu: return "network"
        case .blockblock: return "lock.shield.fill"
        case .ransomwhere: return "lock.doc.fill"
        case .oversight: return "video.fill"
        case .knockknock: return "door.left.hand.open"
        case .whatsyoursign: return "signature"
        case .clamd: return "ant.fill"
        case .firewall: return "flame.fill"
        }
    }

    var tint: Color {
        switch self {
        case .lulu: return Color(red: 0.0, green: 0.53, blue: 1.0)
        case .blockblock: return Color(red: 0.38, green: 0.33, blue: 0.96)
        case .ransomwhere: return Color(red: 1.0, green: 0.55, blue: 0.16)
        case .oversight: return Color(red: 1.0, green: 0.18, blue: 0.33)
        case .knockknock: return Color(red: 0.35, green: 0.62, blue: 0.98)
        case .whatsyoursign: return Color(red: 0.58, green: 0.40, blue: 0.95)
        case .clamd: return Color(red: 0.0, green: 0.78, blue: 0.70)
        case .firewall: return Color(red: 1.0, green: 0.45, blue: 0.13)
        }
    }

    var appName: String? {
        switch self {
        case .lulu: return "LuLu"
        case .blockblock: return "BlockBlock"
        case .ransomwhere: return "RansomWhere"
        case .oversight: return "OverSight"
        case .knockknock: return "KnockKnock"
        case .whatsyoursign: return "WhatsYourSign"
        case .clamd, .firewall: return nil
        }
    }

    var brewCask: String? {
        switch self {
        case .lulu: return "lulu"
        case .blockblock: return "blockblock"
        case .ransomwhere: return "ransomwhere"
        case .oversight: return "oversight"
        case .knockknock: return "knockknock"
        case .whatsyoursign: return "whatsyoursign"
        case .clamd: return nil
        case .firewall: return nil
        }
    }

    /// These tools scan on demand and are of no use running all the time.
    var onDemand: Bool {
        switch self {
        case .knockknock, .whatsyoursign: return true
        default: return false
        }
    }

    /// Vendor installers that handle authorization and setup in their own UI.
    var vendorInstaller: (appName: String, bundleID: String)? {
        switch self {
        case .blockblock: return ("BlockBlock Installer", "com.objective-see.blockblock.installer")
        case .ransomwhere: return ("RansomWhere Installer", "com.objective-see.ransomwhere.installer")
        case .whatsyoursign: return ("WhatsYourSign Installer", "com.objective-see.WhatsYourSign")
        default: return nil
        }
    }
}

enum ModuleStatus: String {
    case active
    case ready
    case inactive
    case notInstalled

    var isProtected: Bool { self == .active || self == .ready }

    var label: String {
        switch self {
        case .active: return "Active"
        case .ready: return "Ready"
        case .inactive: return "Off"
        case .notInstalled: return "Not Installed"
        }
    }

    var color: Color {
        switch self {
        case .active, .ready: return Color(red: 0.20, green: 0.78, blue: 0.35)
        case .inactive: return Color(red: 1.0, green: 0.62, blue: 0.04)
        case .notInstalled: return Color(nsColor: .tertiaryLabelColor)
        }
    }

    var symbol: String {
        switch self {
        case .active: return "checkmark.circle.fill"
        case .ready: return "checkmark.circle"
        case .inactive: return "pause.circle.fill"
        case .notInstalled: return "circle.dashed"
        }
    }
}

struct ProtectionModule: Identifiable, Hashable {
    let kind: ModuleKind
    var status: ModuleStatus
    var detail: String
    var canStart = false
    var canStop = false
    var canOpen = false
    var needsSetup = false

    var id: String { kind.rawValue }

    static let placeholders: [ProtectionModule] = ModuleKind.allCases.map {
        ProtectionModule(kind: $0, status: .inactive, detail: "Checking…")
    }
}
