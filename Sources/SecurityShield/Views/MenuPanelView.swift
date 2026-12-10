import SwiftUI
import AppKit

struct MenuPanelView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(16)

            Divider()

            VStack(spacing: 1) {
                ForEach(state.modules) { module in
                    moduleRow(module)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)

            if !state.quarantine.isEmpty {
                Divider()
                quarantineBanner
                    .padding(12)
            }

            Divider()
            footer
                .padding(12)
        }
        .frame(width: 344)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: state.shieldSymbol)
                .font(.system(size: 27, weight: .regular))
                .foregroundStyle(state.statusColor)
                .frame(width: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text("Security Shield")
                    .font(.system(size: 15, weight: .semibold))
                Text(state.statusHeadline)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                state.refresh()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Check again")
        }
    }

    private func moduleRow(_ module: ProtectionModule) -> some View {
        HStack(spacing: 9) {
            Circle()
                .fill(module.status.color)
                .frame(width: 7, height: 7)

            Text(module.kind.title)
                .font(.system(size: 12, weight: .medium))

            Spacer()

            Text(module.status.label)
                .font(.system(size: 11))
                .foregroundStyle(module.status == .active ? Color.secondary : module.status.color)

            if module.status == .notInstalled {
                Button {
                    state.install(module.kind)
                } label: {
                    Text("Install")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.link)
                .help("Install \(module.kind.title) with Homebrew")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(module.kind.title), \(module.kind.role), \(module.status.label)")
    }

    private var quarantineBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "xmark.shield.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(red: 1, green: 0.22, blue: 0.27))

            VStack(alignment: .leading, spacing: 1) {
                Text("\(state.quarantine.count) item\(state.quarantine.count == 1 ? "" : "s") in quarantine")
                    .font(.system(size: 12, weight: .medium))
                Text("Files are disabled and isolated.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("View") {
                showDashboard()
            }
            .buttonStyle(.link)
            .font(.system(size: 12, weight: .semibold))
        }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    showDashboard()
                } label: {
                    Text("Open Dashboard")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button {
                    let targets = chooseScanTargets()
                    guard !targets.isEmpty else { return }
                    state.scan(urls: targets)
                    showDashboard()
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .help("Scan a file or folder")
                .accessibilityLabel("Scan a file or folder")
            }

            HStack {
                Text("\(AppVersion.display) · Build & Design By AMDesign")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .buttonStyle(.link)
                    .font(.system(size: 11))
            }
        }
    }

    private func showDashboard() {
        openWindow(id: "dashboard")
        NSApp.activate(ignoringOtherApps: true)
    }
}
