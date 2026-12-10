import SwiftUI

struct QuarantineView: View {
    @EnvironmentObject private var state: AppState
    @State private var pendingDelete: QuarantineItem?
    @State private var pendingRestore: QuarantineItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                PageHeader(
                    title: "Quarantine",
                    subtitle: "Blocked files are disabled, isolated, and kept until you decide."
                )
                Spacer()
                Button("Reveal Folder") {
                    state.revealQuarantineFolder()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, Design.pagePadding)
            .padding(.top, Design.pagePadding)
            .padding(.bottom, 16)

            if state.quarantine.isEmpty {
                ContentUnavailableView(
                    "No quarantined files",
                    systemImage: "checkmark.shield",
                    description: Text("When a scan finds a threat, the file moves here and stops running.")
                )
                .frame(maxHeight: .infinity)
            } else {
                List {
                    ForEach(state.quarantine) { item in
                        row(item)
                    }
                }
                .listStyle(.inset)
            }
        }
        .confirmationDialog(
            "Delete this file permanently?",
            isPresented: deleteBinding,
            presenting: pendingDelete
        ) { item in
            Button("Delete Permanently", role: .destructive) {
                state.deletePermanently(item)
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) {
                pendingDelete = nil
            }
        } message: { item in
            Text("\(item.fileName) cannot be recovered after deletion.")
        }
        .confirmationDialog(
            "Restore this file?",
            isPresented: restoreBinding,
            presenting: pendingRestore
        ) { item in
            Button("Restore") {
                state.restore(item)
                pendingRestore = nil
            }
            Button("Cancel", role: .cancel) {
                pendingRestore = nil
            }
        } message: { item in
            Text("\(item.fileName) returns to its original folder. Restore it only if you trust it.")
        }
    }

    private var deleteBinding: Binding<Bool> {
        Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
    }

    private var restoreBinding: Binding<Bool> {
        Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } })
    }

    private func row(_ item: QuarantineItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "xmark.shield.fill")
                .font(.system(size: 20))
                .foregroundStyle(Color(red: 1, green: 0.22, blue: 0.27))
                .frame(width: 28)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.fileName)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)

                Text(item.detections.isEmpty ? "Blocked by policy" : item.detections.joined(separator: ", "))
                    .font(.system(size: 11))
                    .foregroundStyle(Color(red: 1, green: 0.45, blue: 0.13))

                Text(item.originalPath)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 12)

            VStack(alignment: .trailing, spacing: 5) {
                Text(item.date, format: .dateTime.month().day().hour().minute())
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }

            HStack(spacing: 4) {
                if let url = item.virusTotalURL {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Image(systemName: "globe")
                    }
                    .buttonStyle(.borderless)
                    .help("Check the file hash on VirusTotal")
                    .accessibilityLabel("Check on VirusTotal")
                }

                Button("Restore") {
                    pendingRestore = item
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    pendingDelete = item
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(.red)
                .help("Delete permanently")
                .accessibilityLabel("Delete permanently")
            }
        }
        .padding(.vertical, 5)
    }
}
