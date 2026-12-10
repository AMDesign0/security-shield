import Darwin
import Foundation

struct ShellResult {
    let status: Int32
    let output: String
    let error: String

    var combined: String {
        [output, error].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

enum Shell {
    static func run(_ executable: String, _ arguments: [String], timeout: TimeInterval = 20) -> ShellResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        let handles = [outPipe.fileHandleForReading, errPipe.fileHandleForReading]
        let descriptors = handles.map(\.fileDescriptor)
        for descriptor in descriptors {
            guard fcntl(descriptor, F_SETFL, O_NONBLOCK) != -1 else {
                return ShellResult(status: -1, output: "", error: "Could not configure process output.")
            }
        }

        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do {
            try process.run()
        } catch {
            return ShellResult(status: -1, output: "", error: error.localizedDescription)
        }

        var readers = descriptors.map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
        var captured = [Data(), Data()]
        var truncated = false
        var buffer = [UInt8](repeating: 0, count: 16_384)
        let outputLimit = 262_144
        let deadline = DispatchTime.now() + timeout

        while true {
            let running = process.isRunning
            for index in readers.indices where readers[index].fd >= 0 {
                for _ in 0..<8 {
                    let count = buffer.withUnsafeMutableBytes {
                        Darwin.read(readers[index].fd, $0.baseAddress, $0.count)
                    }
                    if count < 0, errno == EINTR { continue }
                    if count <= 0 {
                        if count == 0 || errno != EAGAIN { readers[index].fd = -1 }
                        break
                    }
                    let space = outputLimit - captured[index].count
                    captured[index].append(contentsOf: buffer.prefix(min(count, space)))
                    if count > space { truncated = true }
                }
            }
            if !running { break }

            if DispatchTime.now() >= deadline {
                if process.isRunning {
                    process.terminate()
                    if finished.wait(timeout: .now() + 1) == .timedOut, process.isRunning {
                        Darwin.kill(process.processIdentifier, SIGKILL)
                    }
                }
                return ShellResult(status: -1, output: "", error: "The process exceeded its time limit.")
            }
            _ = poll(&readers, nfds_t(readers.count), 50)
        }

        process.waitUntilExit()
        if truncated {
            return ShellResult(status: -1, output: "", error: "The process exceeded its output limit.")
        }
        return ShellResult(
            status: process.terminationReason == .exit ? process.terminationStatus : -1,
            output: String(decoding: captured[0], as: UTF8.self),
            error: String(decoding: captured[1], as: UTF8.self)
        )
    }

    static func shell(_ script: String, timeout: TimeInterval = 20) -> ShellResult {
        run("/bin/sh", ["-c", script], timeout: timeout)
    }

    static let searchPaths = [
        "/opt/homebrew/bin",
        "/opt/homebrew/sbin",
        "/usr/local/bin",
        "/usr/local/sbin",
        "/usr/bin",
        "/bin",
        "/usr/sbin"
    ]

    static func findTool(_ name: String) -> String? {
        for directory in searchPaths {
            let path = directory + "/" + name
            if FileManager.default.isExecutableFile(atPath: path) {
                return path
            }
        }
        return nil
    }
}
