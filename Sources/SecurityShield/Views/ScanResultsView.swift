import SwiftUI

struct ScanResultsView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    let results: [ScanOutcome]

    private var threats: [ScanOutcome] { results.filter { $0.isThreat } }
    private var incomplete: Int { results.filter { $0.error != nil }.count }
    private var quarantined: Int { threats.filter { $0.quarantined }.count }
    private var summaryColor: Color {
        if !threats.isEmpty { return ModuleStatus.inactive.color }
        return incomplete > 0 ? .secondary : ModuleStatus.active.color
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: !threats.isEmpty || incomplete > 0 ? "exclamationmark.shield.fill" : "checkmark.shield.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(summaryColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }
            .padding(20)

            Divider()

            if results.isEmpty {
                ContentUnavailableView(
                    "Nothing to scan",
                    systemImage: "doc",
                    description: Text("No files were selected.")
                )
                .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(results) { result in
                            resultRow(result)
                        }
                    }
                }
            }

            Divider()

            HStack {
                if quarantined > 0 {
                    Button("Show Quarantine") {
                        state.revealQuarantineFolder()
                    }
                    .buttonStyle(.link)
                }
                Spacer()
                Button("Done") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        .frame(width: 580, height: 440)
    }

    private var title: String {
        if threats.isEmpty {
            if incomplete > 0 { return "Scan incomplete" }
            return results.isEmpty ? "Scan finished" : "No threats found"
        }
        return "\(threats.count) threat\(threats.count == 1 ? "" : "s") detected"
    }

    private var subtitle: String {
        var parts: [String] = []
        if !results.isEmpty { parts.append("\(results.count) file\(results.count == 1 ? "" : "s") checked.") }
        if incomplete > 0 { parts.append("\(incomplete) with errors or skipped.") }
        if quarantined > 0 { parts.append("\(quarantined) moved to quarantine.") }
        return parts.joined(separator: " ")
    }

    private func resultRow(_ result: ScanOutcome) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: result.isThreat || result.error != nil ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(result.isThreat || result.error != nil ? ModuleStatus.inactive.color : ModuleStatus.active.color)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(result.fileName)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    if result.quarantined {
                        Text("Quarantined")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Color(red: 1, green: 0.22, blue: 0.27))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color(red: 1, green: 0.22, blue: 0.27).opacity(0.12)))
                    }
                }

                if result.isThreat {
                    Text(result.detections.joined(separator: ", "))
                        .font(.system(size: 11))
                }
                if let error = result.error {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                } else if !result.isThreat {
                    Text("No threats detected.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Text(shortPath(result.path))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            Button {
                openInFinder(URL(fileURLWithPath: result.path))
            } label: {
                Image(systemName: "arrow.right.circle")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Show in Finder")
            .disabled(!FileManager.default.fileExists(atPath: result.path))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 9)

        .overlay(alignment: .bottom) {
            Divider().padding(.leading, 44)
        }
    }

    private func shortPath(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
}

struct InstallerSheet: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                if state.installerBusy {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(ModuleStatus.active.color)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(state.installerBusy ? "Working…" : "Finished")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Homebrew runs these steps for you.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }
            .padding(16)

            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    Text(state.installerOutput.isEmpty ? "Waiting for output…" : state.installerOutput.joined(separator: "\n"))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .id("bottom")
                }
                .background(Color(nsColor: .textBackgroundColor).opacity(0.5))
                .onChange(of: state.installerOutput.count) { _, _ in
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo("bottom", anchor: .bottom)
                    }
                }
            }

            Divider()

            HStack {
                if state.installerBusy {
                    Button("Cancel") {
                        state.installer.cancel()
                    }
                }
                Spacer()
                Button("Close") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.cancelAction)
            }
            .padding(12)
        }
        .frame(width: 620, height: 420)
    }
}
