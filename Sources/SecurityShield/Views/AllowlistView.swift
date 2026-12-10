import SwiftUI
import AppKit

struct AllowlistView: View {
    @EnvironmentObject private var state: AppState
    @State private var pendingRemoval: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                PageHeader(
                    title: "Exclusions",
                    subtitle: "Files and folders here are never scanned. Use them for build output and large disk images."
                )
                Spacer()
                Button("Add…") {
                    addPaths()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, Design.pagePadding)
            .padding(.top, Design.pagePadding)
            .padding(.bottom, 16)

            if state.settings.allowlist.isEmpty {
                ContentUnavailableView(
                    "No exclusions",
                    systemImage: "checkmark.shield",
                    description: Text("Add a folder that you scan another way, or a development environment that creates many test files.")
                )
                .frame(maxHeight: .infinity)
            } else {
                List {
                    ForEach(state.settings.allowlist, id: \.self) { path in
                        row(path)
                    }
                }
                .listStyle(.inset)
            }

            Text("Excluded paths are skipped by the background watcher and by manual scans. The rest of your Mac stays protected.")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .padding(.horizontal, Design.pagePadding)
                .padding(.bottom, 14)
        }
        .confirmationDialog(
            "Remove this exclusion?",
            isPresented: Binding(
                get: { pendingRemoval != nil },
                set: { if !$0 { pendingRemoval = nil } }
            ),
            presenting: pendingRemoval
        ) { path in
            Button("Remove", role: .destructive) {
                state.settings.removeFromAllowlist(path)
                pendingRemoval = nil
            }
            Button("Cancel", role: .cancel) {
                pendingRemoval = nil
            }
        } message: { path in
            Text(path)
        }
    }

    private func row(_ path: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "folder")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)

            Text(display(path))
                .font(.system(size: 12, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)

            Spacer()

            Button("Reveal") {
                openInFinder(URL(fileURLWithPath: path))
            }
            .buttonStyle(.borderless)
            .font(.system(size: 11))

            Button {
                pendingRemoval = path
            } label: {
                Image(systemName: "minus.circle")
                    .foregroundStyle(.red)
            }
            .buttonStyle(.borderless)
            .help("Remove exclusion")
            .accessibilityLabel("Remove exclusion")
        }
        .padding(.vertical, 4)
    }

    private func display(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }

    private func addPaths() {
        let panel = NSOpenPanel()
        panel.title = "Exclude from Scanning"
        panel.prompt = "Exclude"
        panel.message = "Choose a file or folder to skip during scans."
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            state.settings.addToAllowlist(url)
        }
        state.audit.add(.info, "Added \(panel.urls.count) exclusion(s).")
    }
}
