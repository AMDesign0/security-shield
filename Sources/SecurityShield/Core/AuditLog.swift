import Foundation

struct AuditEntry: Identifiable, Codable, Hashable {
    enum Level: String, Codable {
        case info
        case scan
        case threat
        case update
        case system
    }

    let id: UUID
    let date: Date
    let level: Level
    let message: String
}

final class AuditLog {
    private(set) var entries: [AuditEntry] = []
    var onChange: (([AuditEntry]) -> Void)?

    private let fileURL: URL
    private let limit = 1000

    init() {
        let root = Seed.supportFolder
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        fileURL = root.appendingPathComponent("audit-log.json")
        load()
    }

    func add(_ level: AuditEntry.Level, _ message: String) {
        let entry = AuditEntry(id: UUID(), date: Date(), level: level, message: message)
        entries.insert(entry, at: 0)
        if entries.count > limit {
            entries.removeLast(entries.count - limit)
        }
        save()
        onChange?(entries)
    }

    func clear() {
        entries = []
        save()
        onChange?(entries)
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([AuditEntry].self, from: data) else { return }
        entries = decoded
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(entries) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
