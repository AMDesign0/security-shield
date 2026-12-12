import SwiftUI
import AppKit

struct SettingsView: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject var settings: Settings
    @ObservedObject private var appUpdater = AppUpdater.shared
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var loginItemError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                PageHeader(
                    title: "Settings",
                    subtitle: "Control what is watched, when signatures update, and how alerts arrive."
                )

                GroupBoxCard(title: "Real-time protection") {
                    SettingRow(
                        title: "Watch Downloads",
                        subtitle: "Scan new and modified files in Downloads and its subfolders."
                    ) {
                        Toggle("", isOn: $settings.watchDownloads)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                    RowDivider()
                    SettingRow(
                        title: "Watch Desktop",
                        subtitle: "Scan new and modified files on your Desktop and in its subfolders."
                    ) {
                        Toggle("", isOn: $settings.watchDesktop)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                    RowDivider()
                    SettingRow(
                        title: "Watch Applications",
                        subtitle: "Scan new and modified files in Applications, including inside app bundles."
                    ) {
                        Toggle("", isOn: $settings.watchApplications)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                }

                GroupBoxCard(title: "Startup") {
                    SettingRow(
                        title: "Start at login",
                        subtitle: loginItemError
                            ?? "Start Security Shield automatically when you log in to this Mac."
                    ) {
                        Toggle("Start at login", isOn: Binding(
                            get: { launchAtLogin },
                            set: { updateLaunchAtLogin($0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                }

                GroupBoxCard(title: "Scanning") {
                    SettingRow(
                        title: "YARA rules",
                        subtitle: "Match files against your own .yar rules for macOS threats."
                    ) {
                        Toggle("", isOn: $settings.yaraEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                    RowDivider()
                    SettingRow(
                        title: "Rules folder",
                        subtitle: "Add or edit .yar and .yara files here."
                    ) {
                        Button("Show in Finder") {
                            state.revealRulesFolder()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    RowDivider()
                    SettingRow(
                        title: "No size limit",
                        subtitle: "Scan files of any size. Scans of very large files take longer."
                    ) {
                        Toggle("", isOn: $settings.unlimitedFileSize)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                    RowDivider()
                    SettingRow(
                        title: "Largest file to scan",
                        subtitle: settings.unlimitedFileSize
                            ? "Off, because there is no size limit."
                            : "Bigger files are skipped to keep scans fast."
                    ) {
                        Stepper(value: $settings.maxFileSizeMB, in: 10...2048, step: 10) {
                            Text("\(settings.maxFileSizeMB) MB")
                                .font(.system(size: 12))
                                .monospacedDigit()
                        }
                        .fixedSize()
                        .disabled(settings.unlimitedFileSize)
                        .opacity(settings.unlimitedFileSize ? 0.4 : 1)
                    }
                }

                GroupBoxCard(title: "Alerts") {
                    SettingRow(
                        title: "Threat notifications",
                        subtitle: "Show a macOS alert with Delete, Restore, and VirusTotal actions."
                    ) {
                        Toggle("", isOn: Binding(
                            get: { settings.alertsEnabled },
                            set: { state.enableAlerts($0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                }

                GroupBoxCard(title: "Signature updates") {
                    SettingRow(
                        title: "Update automatically",
                        subtitle: "Run freshclam once a day in the background."
                    ) {
                        Toggle("", isOn: $settings.autoUpdateSignatures)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                    RowDivider()
                    SettingRow(
                        title: "Last update",
                        subtitle: settings.lastSignatureUpdate.map {
                            $0.formatted(date: .abbreviated, time: .shortened)
                        } ?? "Not updated yet."
                    ) {
                        Button("Update Now") {
                            state.updateSignatures()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                GroupBoxCard(title: "Setup") {
                    SettingRow(
                        title: "Homebrew",
                        subtitle: state.installer.hasHomebrew
                            ? "Found at \(state.installer.brewPath ?? "")"
                            : "Homebrew is required for one-click installs. Get it at brew.sh."
                    ) {
                        if state.installer.hasHomebrew {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(ModuleStatus.active.color)
                        } else {
                            Button("Get Homebrew") {
                                NSWorkspace.shared.open(URL(string: "https://brew.sh")!)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    RowDivider()
                    SettingRow(
                        title: "Protection layers",
                        subtitle: "Install or update the Objective-See tools and ClamAV."
                    ) {
                        Button("Install Missing") {
                            state.installMissing()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    RowDivider()
                    SettingRow(
                        title: "ClamAV",
                        subtitle: "Create the daemon configuration and download the signature database."
                    ) {
                        Button("Set Up ClamAV") {
                            state.setupClamAV()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    RowDivider()
                    SettingRow(
                        title: "Check layer status",
                        subtitle: "Last check \(state.lastCheck.formatted(date: .omitted, time: .shortened))."
                    ) {
                        Button("Check Now") {
                            state.refresh()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                GroupBoxCard(title: "App updates") {
                    SettingRow(
                        title: "Check for updates",
                        subtitle: appUpdater.isConfigured
                            ? "Check GitHub for a signed Security Shield release."
                            : "This build has no GitHub update channel configured."
                    ) {
                        Button("Check for Updates…") { appUpdater.check() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(!appUpdater.canCheck)
                    }
                    RowDivider()
                    SettingRow(
                        title: "Install updates automatically",
                        subtitle: "Check for signed app updates in the background and install them when the app quits."
                    ) {
                        Toggle("Install updates automatically", isOn: Binding(
                            get: { appUpdater.automaticUpdates },
                            set: { appUpdater.setAutomaticUpdates($0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .disabled(!appUpdater.isConfigured)
                    }
                }

                GroupBoxCard(title: "About") {
                    SettingRow(
                        title: "Security Shield \(AppVersion.display)",
                        subtitle: "Open-source wrapper for Objective-See tools, ClamAV, and YARA. No telemetry. No account. No cloud scan unless you ask."
                    ) {
                        Link("Objective-See", destination: URL(string: "https://objective-see.org")!)
                            .font(.system(size: 11))
                    }
                    RowDivider()
                    SettingRow(
                        title: "Licenses",
                        subtitle: "This app is GPLv3. ClamAV is GPLv2. Objective-See tools keep their own licenses. Each runs as a separate process."
                    ) {
                        EmptyView()
                    }
                    RowDivider()
                    SettingRow(
                        title: "Credits",
                        subtitle: "Build & Design By AMDesign"
                    ) {
                        EmptyView()
                    }
                }
            }
            .padding(Design.pagePadding)
            .frame(maxWidth: 780, alignment: .leading)
        }
    }

    private func updateLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLogin.set(enabled)
            launchAtLogin = LaunchAtLogin.isEnabled
            loginItemError = enabled && !launchAtLogin
                ? "macOS did not accept the login item. Add Security Shield under System Settings → General → Login Items."
                : nil
        } catch {
            launchAtLogin = LaunchAtLogin.isEnabled
            loginItemError = "Could not change the login item: \(error.localizedDescription)"
        }
    }
}
