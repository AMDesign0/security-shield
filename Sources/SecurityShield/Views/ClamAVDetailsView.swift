import SwiftUI

struct ClamAVDetailsView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var log: String?
    @State private var blockedExecutable: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ModuleGlyph(kind: .clamd)
                VStack(alignment: .leading, spacing: 4) {
                    Text("ClamAV Engine")
                        .font(.headline)
                    if let module = state.modules.first(where: { $0.kind == .clamd }) {
                        Text(module.detail)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let blockedExecutable {
                GroupBox("RansomWhere Block Rule") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("In RansomWhere, choose View Rules and review the Block rule for this ClamAV executable.")
                        Text(blockedExecutable)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                        Button("Open RansomWhere") { state.open(.ransomwhere) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                }
            }

            GroupBox("Daemon Log") {
                ScrollView {
                    if let log {
                        Text(log.isEmpty ? "No daemon log was found." : log)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        ProgressView()
                            .controlSize(.small)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 240)
                .padding(6)
            }

            Button("Close") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(20)
        .frame(width: 580)
        .task {
            (log, blockedExecutable) = await Task.detached(priority: .utility) {
                (ClamAVService.recentLog(), ClamAVService.ransomWhereBlockPath)
            }.value
        }
    }
}
