import CoreServices
import Darwin
import Foundation

/// Receives recursive file events from macOS and batches changed paths for the scanner.
final class FolderWatcher {
    var onNewFiles: (([URL]) -> Void)?
    var onError: ((String) -> Void)?

    private static let recoveryEvents = FSEventStreamEventFlags(
        kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagUserDropped |
        kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagEventIdsWrapped
    )
    private static let contentEvents = FSEventStreamEventFlags(
        kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemRenamed |
        kFSEventStreamEventFlagItemModified | kFSEventStreamEventFlagItemInodeMetaMod |
        kFSEventStreamEventFlagItemXattrMod | kFSEventStreamEventFlagItemCloned
    )
    private static let directoryArrivalEvents = FSEventStreamEventFlags(
        kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemRenamed | kFSEventStreamEventFlagItemCloned
    )
    private static let streamFlags = FSEventStreamCreateFlags(
        kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents |
        kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagIgnoreSelf
    )

    private final class CallbackContext {
        weak var watcher: FolderWatcher?
        let folder: URL

        init(watcher: FolderWatcher, folder: URL) {
            self.watcher = watcher
            self.folder = folder
        }
    }

    private let queue = DispatchQueue(label: "shield.watch", qos: .utility)
    private var wanted: Set<URL> = []
    private var streams: [URL: FSEventStreamRef] = [:]
    private var retries: [URL: DispatchWorkItem] = [:]
    private var pending: Set<URL> = []
    private var flush: DispatchWorkItem?

    deinit {
        for stream in streams.values {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }

    func update(folders: [URL]) {
        queue.async { [weak self] in
            guard let self else { return }
            let wanted = Set(folders.map(\.standardizedFileURL))
            for folder in self.wanted.subtracting(wanted) {
                self.stop(folder)
                self.retries.removeValue(forKey: folder)?.cancel()
            }
            self.wanted = wanted
            for folder in wanted where self.streams[folder] == nil && self.retries[folder] == nil {
                self.start(folder)
            }
        }
    }

    private func start(_ folder: URL, recover: Bool = false) {
        guard wanted.contains(folder), streams[folder] == nil else { return }
        let descriptor = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else {
            if errno == ENOENT {
                retry(folder)
            } else {
                report("Could not monitor \(folder.path). Check macOS file access permissions.")
            }
            return
        }
        close(descriptor)

        let owner = CallbackContext(watcher: self, folder: folder)
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(owner).toOpaque(),
            retain: { pointer in
                guard let pointer else { return nil }
                _ = Unmanaged<CallbackContext>.fromOpaque(pointer).retain()
                return pointer
            },
            release: { pointer in
                guard let pointer else { return }
                Unmanaged<CallbackContext>.fromOpaque(pointer).release()
            },
            copyDescription: nil
        )

        guard let stream = FSEventStreamCreate(
            nil,
            { stream, info, count, rawPaths, flags, _ in
                guard let info else { return }
                let context = Unmanaged<CallbackContext>.fromOpaque(info).takeUnretainedValue()
                let paths = Unmanaged<CFArray>.fromOpaque(rawPaths).takeUnretainedValue() as NSArray
                context.watcher?.receive(stream, in: context.folder, paths: paths, count: count, flags: flags)
            },
            &context,
            [folder.path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.4,
            Self.streamFlags
        ) else {
            report("macOS could not create a file event stream for \(folder.path).")
            return
        }

        FSEventStreamSetDispatchQueue(stream, queue)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            report("macOS could not start monitoring \(folder.path).")
            return
        }
        streams[folder] = stream
        if recover { enqueue(folder) }
    }

    private func stop(_ folder: URL) {
        guard let stream = streams.removeValue(forKey: folder) else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }

    private func retry(_ folder: URL) {
        retries[folder]?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.retries.removeValue(forKey: folder)
            self?.start(folder, recover: true)
        }
        retries[folder] = work
        queue.asyncAfter(deadline: .now() + 2, execute: work)
    }

    private func receive(
        _ stream: ConstFSEventStreamRef,
        in folder: URL,
        paths: NSArray,
        count: Int,
        flags: UnsafePointer<FSEventStreamEventFlags>
    ) {
        guard streams[folder] == stream else { return }
        for index in 0..<count {
            let event = flags[index]
            if event & FSEventStreamEventFlags(kFSEventStreamEventFlagRootChanged) != 0 {
                // Restart outside the callback and inspect the replacement directory.
                queue.async { [weak self] in
                    guard let self, self.wanted.contains(folder), self.streams[folder] == stream else { return }
                    self.stop(folder)
                    self.start(folder, recover: true)
                }
                return
            }
            if event & Self.recoveryEvents != 0 {
                enqueue(folder)
                continue
            }

            guard event & Self.contentEvents != 0, let path = paths[index] as? String else { continue }
            let url = URL(fileURLWithPath: path).standardizedFileURL
            guard Self.contains(url, in: folder), !Self.isPartialDownload(url),
                  event & FSEventStreamEventFlags(kFSEventStreamEventFlagItemIsSymlink) == 0 else { continue }

            if event & FSEventStreamEventFlags(kFSEventStreamEventFlagItemIsDir) != 0,
               event & Self.directoryArrivalEvents != 0 {
                if let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                   values.isDirectory == true, values.isSymbolicLink != true {
                    enqueue(url)
                }
            } else if event & FSEventStreamEventFlags(kFSEventStreamEventFlagItemIsFile) != 0 {
                if FileIdentity(at: url) != nil { enqueue(url) }
            }
        }
    }

    private func enqueue(_ url: URL) {
        pending.insert(url)
        guard flush == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let paths = self.pending.filter { path in
                self.wanted.contains { Self.contains(path, in: $0) }
            }
            self.pending.removeAll()
            self.flush = nil
            if !paths.isEmpty {
                DispatchQueue.main.async { self.onNewFiles?(Array(paths)) }
            }
        }
        flush = work
        queue.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    static func contains(_ url: URL, in folder: URL) -> Bool {
        url.path == folder.path || url.path.hasPrefix(folder.path + "/")
    }

    static func isPartialDownload(_ url: URL) -> Bool {
        url.pathComponents.contains { name in
            name.hasSuffix(".download") || name.hasSuffix(".crdownload") || name.hasSuffix(".part") || name.hasPrefix(".~")
        }
    }

    private func report(_ message: String) {
        DispatchQueue.main.async { [weak self] in self?.onError?(message) }
    }
}
