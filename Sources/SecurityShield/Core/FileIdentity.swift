import Darwin
import Foundation

struct FileIdentity: Equatable {
    private let device: dev_t
    private let inode: ino_t
    private let mode: mode_t
    let links: nlink_t
    let size: Int64
    private let modifiedSeconds: Int
    private let modifiedNanoseconds: Int
    private let changedSeconds: Int
    private let changedNanoseconds: Int

    var permissions: UInt16 { mode & 0o777 }

    private init?(_ info: stat) {
        guard info.st_mode & S_IFMT == S_IFREG else { return nil }
        device = info.st_dev
        inode = info.st_ino
        mode = info.st_mode
        links = info.st_nlink
        size = info.st_size
        modifiedSeconds = info.st_mtimespec.tv_sec
        modifiedNanoseconds = info.st_mtimespec.tv_nsec
        changedSeconds = info.st_ctimespec.tv_sec
        changedNanoseconds = info.st_ctimespec.tv_nsec
    }

    init?(at url: URL) {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        self.init(info)
    }

    init?(descriptor: Int32) {
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { return nil }
        self.init(info)
    }

    func matchesAfterMove(_ other: Self) -> Bool {
        isSameFile(as: other) && size == other.size
            && mode == other.mode && links == other.links
            && modifiedSeconds == other.modifiedSeconds && modifiedNanoseconds == other.modifiedNanoseconds
    }

    func isSameFile(as other: Self) -> Bool {
        device == other.device && inode == other.inode
    }
}
