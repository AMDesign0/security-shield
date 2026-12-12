import Foundation

struct ScanOutcome: Identifiable {
    let id = UUID()
    let path: String
    let detections: [String]
    let engines: [String]
    let sha256: String
    var error: String?
    let identity: FileIdentity?
    var quarantined: Bool = false

    var isThreat: Bool { !detections.isEmpty }
    var fileName: String { URL(fileURLWithPath: path).lastPathComponent }

    static func incomplete(_ file: URL, _ message: String) -> Self {
        Self(path: file.path, detections: [], engines: [], sha256: "", error: message, identity: nil)
    }
}

enum ScanEngine {
    private typealias EngineResult = (detections: [String], engines: [String], error: String?)

    static func scan(file: URL, useYARA: Bool, rulesFolder: URL, maxBytes: Int64? = nil, useClamAV: Bool = true) -> ScanOutcome {
        let file = file.standardizedFileURL
        guard useClamAV || useYARA else {
            return .incomplete(file, "No scan engine is enabled.")
        }
        guard let identity = FileIdentity(at: file) else {
            return .incomplete(file, "Only regular files can be scanned.")
        }
        if let maxBytes, identity.size > maxBytes {
            return .incomplete(file, "Skipped because the file exceeds the configured size limit.")
        }

        let clam: EngineResult = useClamAV ? scanWithClamAV(file: file) : ([], [], nil)
        let yara: EngineResult = useYARA ? scanWithYARA(file: file, rulesFolder: rulesFolder) : ([], [], nil)

        guard let hash = Seed.sha256(file, matching: identity), FileIdentity(at: file) == identity else {
            return .incomplete(file, "The file changed during the scan or could not be read. Scan it again.")
        }

        let errors = [clam.error, yara.error].compactMap { $0 }
        return ScanOutcome(
            path: file.path,
            detections: Array(Set(clam.detections + yara.detections)).sorted(),
            engines: clam.engines + yara.engines,
            sha256: hash,
            error: errors.isEmpty ? nil : errors.joined(separator: " "),
            identity: identity
        )
    }

    private static func scanWithClamAV(file: URL) -> EngineResult {
        if let clamdscan = ClamAVService.scanner {
            let arguments = ClamAVService.configurationArguments + ["--fdpass", "--no-summary", "--stdout", file.path]
            let result = Shell.run(clamdscan, arguments, timeout: 120)
            if !daemonUnavailable(result) {
                return clamVerdict(result, file: file, engine: "ClamAV")
            }
            if ClamAVService.isLoaded() {
                // Give launchd time to restart the daemon before loading a second signature database.
                let retry = Shell.run(clamdscan, ["--wait"] + arguments, timeout: 150)
                if !daemonUnavailable(retry) {
                    return clamVerdict(retry, file: file, engine: "ClamAV")
                }
            }
        }
        guard let clamscan = Shell.findTool("clamscan") else {
            return ([], [], "ClamAV scanner is unavailable.")
        }
        let result = Shell.run(clamscan, ["--no-summary", "--stdout", "--alert-exceeds-max=yes", file.path], timeout: 300)
        return clamVerdict(result, file: file, engine: "ClamAV (on demand)")
    }

    private static func daemonUnavailable(_ result: ShellResult) -> Bool {
        guard result.status == 2 || result.status == 21 else { return false }
        let errors = ["can't connect", "could not connect", "failed to connect", "can't parse clamd", "no reply from clamd", "no response from clamd"]
        return errors.contains { result.combined.localizedCaseInsensitiveContains($0) }
    }

    private static func clamVerdict(_ result: ShellResult, file: URL, engine: String) -> EngineResult {
        let prefix = file.path + ": "
        // ClamAV prints the full path before its verdict, even when the name contains line breaks.
        let output = result.output
        if output.hasPrefix(prefix) {
            let verdict = output.dropFirst(prefix.count).prefix { !$0.isNewline }
            if result.status == 0, verdict == "OK" || verdict == "Empty file" {
                return ([], [engine], nil)
            }
            if result.status == 1, verdict.hasSuffix(" FOUND") {
                let name = String(verdict.dropLast(" FOUND".count))
                if name.hasPrefix("Heuristics.Limits.Exceeded") {
                    return ([], [], "ClamAV reached a scan limit.")
                }
                if !name.isEmpty { return ([name], [engine], nil) }
            }
        }

        let detail = result.combined.trimmingCharacters(in: .whitespacesAndNewlines)
        return ([], [], detail.isEmpty ? "ClamAV scan failed." : "ClamAV: \(detail.prefix(400))")
    }

    private static func scanWithYARA(file: URL, rulesFolder: URL) -> EngineResult {
        guard let yara = Shell.findTool("yara") else {
            return ([], [], "YARA is not installed.")
        }
        let rules = (try? FileManager.default.contentsOfDirectory(at: rulesFolder, includingPropertiesForKeys: nil))?
            .filter { ["yar", "yara"].contains($0.pathExtension.lowercased()) && FileIdentity(at: $0) != nil }
            .sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []
        guard !rules.isEmpty else { return ([], [], "No readable YARA rules found.") }

        var detections: [String] = []
        var failedRules = 0
        for rule in rules {
            let result = Shell.run(yara, ["-w", rule.path, file.path], timeout: 60)
            guard result.status == 0 else {
                failedRules += 1
                continue
            }

            // Match the full target suffix so a newline in the filename stays part of the filename.
            let target = " " + file.path + "\n"
            let records = result.output.components(separatedBy: target)
            guard records.last == "", records.dropLast().allSatisfy(isRuleIdentifier) else {
                failedRules += 1
                continue
            }
            detections.append(contentsOf: records.dropLast())
        }
        let failure = failedRules == 0 ? nil : "YARA could not complete \(failedRules) of \(rules.count) rule files."
        return (detections, failedRules == rules.count ? [] : ["YARA"], failure)
    }

    private static func isRuleIdentifier(_ name: String) -> Bool {
        guard let first = name.utf8.first, first == 95 || isASCIILetter(first) else { return false }
        return name.utf8.allSatisfy { $0 == 95 || isASCIILetter($0) || (48...57).contains($0) }
    }

    private static func isASCIILetter(_ byte: UInt8) -> Bool {
        (65...90).contains(byte) || (97...122).contains(byte)
    }
}
