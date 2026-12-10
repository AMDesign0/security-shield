import Darwin
import Foundation

struct QuarantineItem: Identifiable, Codable, Hashable {
    let id: UUID
    let fileName: String
    let originalPath: String
    let storedName: String
    let size: Int64
    let detections: [String]
    let sha256: String
    let date: Date
    let originalPermissions: UInt16?

    var storedURL: URL { folderURL.appendingPathComponent(storedName) }

    var folderURL: URL {
        Seed.quarantineFolder.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    var virusTotalURL: URL? {
        guard sha256.utf8.count == 64,
              sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
        return URL(string: "https://www.virustotal.com/gui/file/\(sha256)")
    }
}

enum QuarantineError: LocalizedError {
    case changedFile, multipleLinks, invalidEntry, unsafeDirectory, anotherVolume

    var errorDescription: String? {
        switch self {
        case .changedFile: return "The file changed after scanning. Scan it again before moving it."
        case .multipleLinks: return "The file has multiple hard links."
        case .invalidEntry: return "The quarantine entry is missing or invalid."
        case .unsafeDirectory: return "The quarantine directory could not be secured."
        case .anotherVolume: return "The file is on another volume and could not be moved safely."
        }
    }
}

final class QuarantineStore {
    private let fm = FileManager.default

    func all() -> [QuarantineItem] {
        guard (try? secureRoot()) != nil,
              let folders = try? fm.contentsOfDirectory(at: Seed.quarantineFolder, includingPropertiesForKeys: nil)
        else { return [] }

        return folders.compactMap { folder in
            guard let id = UUID(uuidString: folder.lastPathComponent) else { return nil }
            return try? readItem(id)
        }.sorted { $0.date > $1.date }
    }

    func quarantine(url: URL, outcome: ScanOutcome) throws -> QuarantineItem {
        guard let identity = outcome.identity, FileIdentity(at: url) == identity else {
            throw QuarantineError.changedFile
        }
        guard identity.links == 1 else { throw QuarantineError.multipleLinks }
        try secureRoot()

        let item = QuarantineItem(
            id: UUID(),
            fileName: url.lastPathComponent,
            originalPath: url.path,
            storedName: "payload",
            size: identity.size,
            detections: outcome.detections,
            sha256: outcome.sha256,
            date: Date(),
            originalPermissions: identity.permissions
        )
        try fm.createDirectory(at: item.folderURL, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        var moved = false
        do {
            try JSONEncoder().encode(item).write(to: metadataURL(item.id), options: .atomic)
            guard FileIdentity(at: url) == identity else { throw QuarantineError.changedFile }
            try moveWithoutReplacing(url, to: item.storedURL)
            moved = true
            guard let stored = FileIdentity(at: item.storedURL), identity.matchesAfterMove(stored) else {
                throw QuarantineError.changedFile
            }
            try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: item.storedURL.path)
        } catch {
            if !moved || (try? moveWithoutReplacing(item.storedURL, to: url)) != nil {
                try? fm.removeItem(at: item.folderURL)
            }
            throw error
        }
        return item
    }

    func restore(_ item: QuarantineItem) throws -> URL {
        let item = try readItem(item.id)
        let original = URL(fileURLWithPath: item.originalPath, isDirectory: false)
        let parent = original.deletingLastPathComponent()
        guard isResolvedDirectory(at: parent) else {
            throw QuarantineError.invalidEntry
        }

        var destination = original
        // Restore permissions while the file is still in the private directory.
        try fm.setAttributes(
            [.posixPermissions: (item.originalPermissions ?? 0o600) & 0o777],
            ofItemAtPath: item.storedURL.path
        )
        do {
            do {
                try moveWithoutReplacing(item.storedURL, to: destination)
            } catch let error as POSIXError where error.code == .EEXIST {
                let ext = original.pathExtension
                let stem = original.deletingPathExtension().lastPathComponent
                let name = "\(stem) restored-\(item.id.uuidString.prefix(8))" + (ext.isEmpty ? "" : ".\(ext)")
                destination = parent.appendingPathComponent(name)
                try moveWithoutReplacing(item.storedURL, to: destination)
            }
        } catch {
            try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: item.storedURL.path)
            throw error
        }
        try? fm.removeItem(at: item.folderURL)
        return destination
    }

    func delete(_ item: QuarantineItem) throws {
        let item = try readItem(item.id)
        try fm.removeItem(at: item.folderURL)
    }

    private func metadataURL(_ id: UUID) -> URL {
        Seed.quarantineFolder.appendingPathComponent(id.uuidString, isDirectory: true).appendingPathComponent("item.json")
    }

    private func readItem(_ id: UUID) throws -> QuarantineItem {
        let meta = metadataURL(id)
        guard isDirectory(at: meta.deletingLastPathComponent()),
              let identity = FileIdentity(at: meta), identity.links == 1, identity.size <= 1_048_576 else {
            throw QuarantineError.invalidEntry
        }
        let item = try JSONDecoder().decode(QuarantineItem.self, from: Data(contentsOf: meta))
        let original = item.originalPath.split(separator: "/", omittingEmptySubsequences: false)
        guard item.id == id, isLeafName(item.storedName), isLeafName(item.fileName), item.storedName != "item.json",
              original.first == "", original.dropFirst().allSatisfy({ isLeafName(String($0)) }),
              original.last == Substring(item.fileName),
              FileIdentity(at: item.storedURL)?.links == 1 else {
            throw QuarantineError.invalidEntry
        }
        return item
    }

    private func isLeafName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.utf8.contains(0)
    }

    private func secureRoot() throws {
        let root = Seed.quarantineFolder
        try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var info = stat()
        guard lstat(root.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR, info.st_uid == getuid(),
              isResolvedDirectory(at: root) else {
            throw QuarantineError.unsafeDirectory
        }
        if info.st_mode & 0o777 != 0o700 {
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        }
    }

    private func isDirectory(at url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
    }

    private func isResolvedDirectory(at url: URL) -> Bool {
        guard let resolved = realpath(url.path, nil) else { return false }
        defer { free(resolved) }
        let path = String(cString: resolved)
        let isSystemAlias = ["/tmp", "/var", "/etc"].contains {
            url.path == $0 || url.path.hasPrefix($0 + "/")
        }
        guard path == url.path || (isSystemAlias && path == "/private" + url.path) else { return false }
        return isDirectory(at: URL(fileURLWithPath: path))
    }

    private func moveWithoutReplacing(_ source: URL, to destination: URL) throws {
        guard renameatx_np(AT_FDCWD, source.path, AT_FDCWD, destination.path, UInt32(RENAME_EXCL)) == 0 else {
            let code = POSIXErrorCode(rawValue: errno) ?? .EIO
            if code == .EXDEV { throw QuarantineError.anotherVolume }
            throw POSIXError(code)
        }
    }
}
