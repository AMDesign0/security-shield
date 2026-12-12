import SwiftUI
import AppKit

enum DashboardSection: String, CaseIterable, Identifiable {
    case overview
    case quarantine
    case allowlist
    case activity
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "Overview"
        case .quarantine: return "Quarantine"
        case .allowlist: return "Exclusions"
        case .activity: return "Activity"
        case .settings: return "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "shield.lefthalf.filled"
        case .quarantine: return "xmark.shield"
        case .allowlist: return "checkmark.shield"
        case .activity: return "list.bullet.rectangle"
        case .settings: return "gearshape"
        }
    }
}

struct DashboardView: View {
    @EnvironmentObject private var state: AppState
    @State private var selection: DashboardSection? = .overview

    var body: some View {
        NavigationSplitView {
            List(DashboardSection.allCases, selection: $selection) { section in
                Label(section.title, systemImage: section.symbol)
                    .badge(section == .quarantine ? state.quarantine.count : 0)
                    .tag(section)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 196, ideal: 205, max: 240)
        } detail: {
            detail
                .frame(minWidth: 600, minHeight: 520)
        }
        .navigationTitle("Security Shield")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    let targets = chooseScanTargets()
                    if !targets.isEmpty {
                        state.scan(urls: targets)
                    }
                } label: {
                    Label("Scan", systemImage: "magnifyingglass")
                }
                .help("Scan a file or folder")
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    state.refresh()
                } label: {
                    HStack(spacing: 6) {
                        if state.isRefreshing {
                            ProgressView()
                                .controlSize(.small)
                                .accessibilityHidden(true)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .accessibilityHidden(true)
                        }
                        Text("Refresh")
                    }
                    .fixedSize()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled(state.isRefreshing)
                .keyboardShortcut("r", modifiers: .command)
                .help("Refresh protection status")
            }
        }
        .sheet(isPresented: scanSheetBinding) {
            ScanResultsView(results: state.scanResults ?? [])
                .environmentObject(state)
        }
        .sheet(isPresented: $state.showInstallerSheet) {
            InstallerSheet()
                .environmentObject(state)
        }
        .sheet(isPresented: $state.showClamAVDetails) {
            ClamAVDetailsView()
                .environmentObject(state)
        }
        .alert(state.engineNotice?.title ?? "Protection", isPresented: engineNoticeBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(state.engineNotice?.message ?? "")
        }
    }

    private var scanSheetBinding: Binding<Bool> {
        Binding(
            get: { state.scanResults != nil },
            set: { if !$0 { state.scanResults = nil } }
        )
    }

    private var engineNoticeBinding: Binding<Bool> {
        Binding(
            get: { state.engineNotice != nil },
            set: { if !$0 { state.engineNotice = nil } }
        )
    }

    @ViewBuilder
    private var detail: some View {
        switch selection ?? .overview {
        case .overview:
            OverviewView()
        case .quarantine:
            QuarantineView()
        case .allowlist:
            AllowlistView()
        case .activity:
            ActivityView()
        case .settings:
            SettingsView(settings: state.settings)
        }
    }
}

struct PageHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 26, weight: .bold))
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }
}
