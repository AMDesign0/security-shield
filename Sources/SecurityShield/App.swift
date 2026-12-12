import SwiftUI
import AppKit

@main
enum ShieldMain {
    static func main() {
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--scan"), index + 1 < arguments.count {
            CommandLineScan.run(path: arguments[index + 1])
            return
        }
        if arguments.contains("--status") {
            CommandLineScan.printStatus()
            return
        }
        SecurityShieldApp.main()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppState.shared.start()
        AppUpdater.shared.start()
    }
}

struct SecurityShieldApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var state = AppState.shared

    var body: some Scene {
        MenuBarExtra {
            MenuPanelView()
                .environmentObject(state)
                .onAppear { state.start() }
        } label: {
            Image(systemName: state.shieldSymbol)
                .accessibilityLabel("Security Shield: \(state.statusHeadline)")
        }
        .menuBarExtraStyle(.window)

        Window("Security Shield", id: "dashboard") {
            DashboardView()
                .environmentObject(state)
                .onAppear { state.start() }
        }
        .defaultSize(width: 980, height: 680)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

enum CommandLineScan {
    static func printStatus() {
        let semaphore = DispatchSemaphore(value: 0)
        let detector = ProtectionDetector()
        detector.snapshot(clamAVPaused: Settings().clamAVPaused) { modules in
            for module in modules {
                print("\(module.kind.rawValue): \(module.status.label) — \(module.detail)")
            }
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 15)
        exit(0)
    }

    static func run(path: String) {
        Seed.prepare()
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            print("File not found: \(path)")
            exit(2)
        }
        let outcome = ScanEngine.scan(
            file: url, useYARA: true, rulesFolder: Seed.rulesFolder, useClamAV: !Settings().clamAVPaused
        )
        print("File: \(outcome.fileName)")
        print("Engines: \(outcome.engines.joined(separator: ", "))")
        print("SHA-256: \(outcome.sha256)")
        if outcome.isThreat {
            print("Result: THREAT — \(outcome.detections.joined(separator: ", "))")
        } else if outcome.error != nil {
            print("Result: INCOMPLETE")
        } else {
            print("Result: CLEAN")
        }
        if let error = outcome.error {
            print("Note: \(error)")
        }
        exit(outcome.isThreat ? 1 : (outcome.error == nil ? 0 : 2))
    }
}
