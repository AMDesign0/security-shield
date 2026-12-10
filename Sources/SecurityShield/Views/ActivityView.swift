import SwiftUI

struct ActivityView: View {
    @EnvironmentObject private var state: AppState
    @State private var filter: Filter = .all
    @State private var confirmClear = false

    enum Filter: String, CaseIterable, Identifiable {
        case all
        case threats
        case scans
        case updates

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: return "All"
            case .threats: return "Threats"
            case .scans: return "Scans"
            case .updates: return "Updates"
            }
        }
    }

    private var entries: [AuditEntry] {
        switch filter {
        case .all:
            return state.events
        case .threats:
            return state.events.filter { $0.level == .threat }
        case .scans:
            return state.events.filter { $0.level == .scan }
        case .updates:
            return state.events.filter { $0.level == .update || $0.level == .system }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                PageHeader(
                    title: "Activity",
                    subtitle: "A local record of scans, blocked files, and updates."
                )
                Spacer()
                Picker("Filter", selection: $filter) {
                    ForEach(Filter.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 260)
            }
            .padding(.horizontal, Design.pagePadding)
            .padding(.top, Design.pagePadding)
            .padding(.bottom, 16)

            if entries.isEmpty {
                ContentUnavailableView(
                    "No activity yet",
                    systemImage: "list.bullet.rectangle",
                    description: Text("Scans and blocked files appear here. The log stays on this Mac.")
                )
                .frame(maxHeight: .infinity)
            } else {
                List {
                    ForEach(entries) { entry in
                        HStack(alignment: .top, spacing: 10) {
                            LevelDot(level: entry.level)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.message)
                                    .font(.system(size: 12))
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(entry.date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute().second())
                                    .font(.system(size: 10))
                                    .foregroundStyle(.tertiary)
                            }

                            Spacer(minLength: 8)
                        }
                        .padding(.vertical, 3)
                    }
                }
                .listStyle(.inset)
            }

            HStack {
                Text("\(state.events.count) entries")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("Clear Log") {
                    confirmClear = true
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
                .disabled(state.events.isEmpty)
            }
            .padding(.horizontal, Design.pagePadding)
            .padding(.vertical, 10)
        }
        .confirmationDialog("Clear the activity log?", isPresented: $confirmClear) {
            Button("Clear Log", role: .destructive) {
                state.clearLog()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the local record. Quarantined files are not touched.")
        }
    }
}
