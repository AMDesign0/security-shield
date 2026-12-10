import Foundation
import CryptoKit
import Darwin

enum Seed {
    static let bundleID = "dev.shield.SecurityShield"

    static var supportFolder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("SecurityShield", isDirectory: true)
    }

    static var quarantineFolder: URL {
        supportFolder.appendingPathComponent("Quarantine", isDirectory: true)
    }

    static var rulesFolder: URL {
        supportFolder.appendingPathComponent("YARA", isDirectory: true)
    }

    private static let starterRule = """
    /*
      Starter rules for Security Shield.
      Add more .yar or .yara files to this folder. All files are loaded at scan time.
    */

    rule EICAR_Test_String
    {
        meta:
            description = "Standard antivirus test file. Safe to delete."
            severity = "low"
        strings:
            $eicar = "X5O!P%@AP[4\\\\PZX54(P^)7CC)7}$EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*"
        condition:
            $eicar
    }

    rule macOS_LaunchAgent_Download
    {
        meta:
            description = "Script that installs a LaunchAgent from a temporary path."
            severity = "medium"
        strings:
            $launch = "launchctl load"
            $agent = "Library/LaunchAgents"
            $tmp = "/tmp/"
        condition:
            all of them
    }
    """

    static func prepare() {
        let fm = FileManager.default
        try? fm.createDirectory(at: supportFolder, withIntermediateDirectories: true)
        try? fm.createDirectory(at: quarantineFolder, withIntermediateDirectories: true)
        try? fm.createDirectory(at: rulesFolder, withIntermediateDirectories: true)

        let ruleFile = rulesFolder.appendingPathComponent("starter.yar")
        if !fm.fileExists(atPath: ruleFile.path) {
            try? starterRule.write(to: ruleFile, atomically: true, encoding: .utf8)
        }
    }

    static func sha256(_ url: URL, matching identity: FileIdentity) -> String? {
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        guard FileIdentity(descriptor: descriptor) == identity else { return nil }
        var hash = SHA256()
        do {
            var remaining = identity.size
            while remaining > 0 {
                guard let data = try handle.read(upToCount: Int(min(remaining, 1_048_576))), !data.isEmpty else { return nil }
                hash.update(data: data)
                remaining -= Int64(data.count)
            }
        } catch {
            return nil
        }
        guard FileIdentity(descriptor: descriptor) == identity else { return nil }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
