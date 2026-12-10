import Darwin
import Foundation

/// Stops current-user processes whose main executable is the quarantined file.
enum ThreatProcessResponse {
    struct Result {
        var requested = 0
        var failures = 0
        var unavailable = false

        var message: String? {
            if unavailable { return "Could not check which processes were running the quarantined file." }
            var parts: [String] = []
            if requested > 0 { parts.append("Sent termination to \(requested) matching process(es).") }
            if failures > 0 { parts.append("Could not safely stop \(failures) matching process(es).") }
            return parts.isEmpty ? nil : parts.joined(separator: " ")
        }
    }

    static func stop(executable: URL, matching scanned: FileIdentity) -> Result {
        let user = getuid()
        guard user != 0, geteuid() == user,
              let quarantined = FileIdentity(at: executable), quarantined.permissions == 0,
              quarantined.isSameFile(as: scanned) else {
            return Result(unavailable: true)
        }

        let bytes = proc_listpids(UInt32(PROC_UID_ONLY), user, nil, 0)
        guard bytes > 0 else { return Result(unavailable: true) }
        let stride = MemoryLayout<pid_t>.stride
        var pids = [pid_t](repeating: 0, count: Int(bytes) / stride + 64)
        let returned = pids.withUnsafeMutableBytes {
            proc_listpids(UInt32(PROC_UID_ONLY), user, $0.baseAddress, Int32($0.count))
        }
        guard returned > 0 else { return Result(unavailable: true) }

        var result = Result()
        for pid in pids.prefix(Int(returned) / stride) where pid > 1 && pid != getpid() {
            var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
            guard proc_pidpath(pid, &path, UInt32(path.count)) > 0,
                  matches(path, quarantined: quarantined) else { continue }

            // The kernel checks this token when signaling, so a reused PID cannot select a replacement process.
            guard var token = auditToken(for: pid, user: user),
                  proc_pidpath_audittoken(&token, &path, UInt32(path.count)) > 0,
                  matches(path, quarantined: quarantined) else {
                result.failures += 1
                continue
            }

            let status = proc_signal_with_audittoken(&token, SIGKILL)
            if status == 0 {
                result.requested += 1
            } else if status != ESRCH {
                result.failures += 1
            }
        }
        return result
    }

    private static func matches(_ path: [CChar], quarantined: FileIdentity) -> Bool {
        let executable = URL(fileURLWithPath: String(cString: path), isDirectory: false)
        return FileIdentity(at: executable)?.isSameFile(as: quarantined) == true
    }

    private static func auditToken(for pid: pid_t, user: uid_t) -> audit_token_t? {
        var port: mach_port_name_t = 0
        guard task_name_for_pid(mach_task_self_, pid, &port) == KERN_SUCCESS else { return nil }
        defer { mach_port_deallocate(mach_task_self_, port) }

        var token = audit_token_t()
        var count = mach_msg_type_number_t(MemoryLayout<audit_token_t>.size / MemoryLayout<integer_t>.size)
        let capacity = Int(count)
        let status = withUnsafeMutablePointer(to: &token) {
            $0.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(port, task_flavor_t(TASK_AUDIT_TOKEN), $0, &count)
            }
        }
        let (_, effectiveUser, _, realUser, _, _, _, _) = token.val
        guard status == KERN_SUCCESS, count == capacity, effectiveUser == user, realUser == user else { return nil }
        return token
    }
}
