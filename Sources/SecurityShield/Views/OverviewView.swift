import SwiftUI
import AppKit

struct OverviewView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                PageHeader(
                    title: "Security",
                    subtitle: "Every layer of your protection, in one window."
                )

                statusHero

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 268), spacing: 14)],
                    spacing: 14
                ) {
                    ForEach(state.modules) { module in
                        ModuleCard(module: module)
                    }
                }

                ScanDropCard()
            }
            .padding(Design.pagePadding)
            .frame(maxWidth: 940, alignment: .leading)
        }
    }

    private var statusHero: some View {
        HStack(alignment: .center, spacing: 18) {
            Image(systemName: state.shieldSymbol)
                .font(.system(size: 46, weight: .regular))
                .foregroundStyle(state.statusColor)
                .frame(width: 54)

            VStack(alignment: .leading, spacing: 4) {
                Text(state.statusHeadline)
                    .font(.system(size: 20, weight: .semibold))
                Text("\(state.activeCount) of \(state.modules.count) layers active")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Text("Last checked \(state.lastCheck, style: .time)")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }

            Spacer(minLength: 12)

            VStack(alignment: .trailing, spacing: 8) {
                if !state.missingModules.isEmpty {
                    Button("Set Up Protection") {
                        state.showInstallerSheet = true
                        state.installMissing()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                } else if !state.allActive {
                    Button("Check Again") {
                        state.refresh()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                }
                Text("No telemetry. Everything stays on this Mac.")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: Design.cardRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [state.statusColor.opacity(0.10), Color(nsColor: .controlBackgroundColor)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: Design.cardRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
    }
}

struct ModuleCard: View {
    @EnvironmentObject private var state: AppState
    let module: ProtectionModule

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                ModuleGlyph(kind: module.kind)
                VStack(alignment: .leading, spacing: 1) {
                    Text(module.kind.title)
                        .font(.system(size: 13, weight: .semibold))
                    Text(module.kind.role)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                StatusPill(status: module.status)
            }

            Text(module.detail)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                Spacer()
                action
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    @ViewBuilder
    private var action: some View {
        switch module.status {
        case .notInstalled:
            Button("Install") {
                state.install(module.kind)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        case .inactive:
            switch module.kind {
            case .clamd:
                HStack(spacing: 6) {
                    if module.detail.localizedCaseInsensitiveContains("database") {
                        Button("Set Up") { state.setupClamAV() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    Button("Start") { state.startClamd() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            case .firewall:
                Button("Enable") { state.enableFirewall() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            default:
                Button("Open") { state.open(module.kind) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        case .active:
            if module.kind.onDemand {
                Button("Open") { state.open(module.kind) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
    }
}

struct ScanDropCard: View {
    @EnvironmentObject private var state: AppState
    @State private var isTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.doc")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Scan a file or folder")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Drop it here, or choose it from disk. Threats move to quarantine.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button("Choose…") {
                    let targets = chooseScanTargets()
                    if !targets.isEmpty {
                        state.scan(urls: targets)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            }

            if let activity = state.scanActivity {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(activity)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Design.cardRadius, style: .continuous)
                .fill(isTargeted ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Design.cardRadius, style: .continuous)
                .strokeBorder(
                    isTargeted ? Color.accentColor.opacity(0.65) : Color.primary.opacity(0.10),
                    style: StrokeStyle(lineWidth: 1, dash: isTargeted ? [6, 4] : [])
                )
        )
        .dropDestination(for: URL.self) { urls, _ in
            let filtered = urls.filter { $0.isFileURL }
            guard !filtered.isEmpty else { return false }
            state.scan(urls: filtered)
            return true
        } isTargeted: { targeted in
            isTargeted = targeted
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Scan a file or folder")
    }
}
