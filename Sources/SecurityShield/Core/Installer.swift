import Foundation

/// Runs Homebrew and system commands in the background and streams their output to the app.
final class Installer {
    var onOutput: ((String) -> Void)?
    var onFinish: ((Bool) -> Void)?

    private(set) var isBusy = false
    private var process: Process?

    var brewPath: String? {
        for candidate in ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"] {
            if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
        }
        return nil
    }

    var hasHomebrew: Bool { brewPath != nil }

    private var clamBrewPath: String? {
        if let prefix = ClamAVService.prefix {
            let executable = "\(prefix)/bin/brew"
            if FileManager.default.isExecutableFile(atPath: executable) { return executable }
        }
        return brewPath
    }

    // MARK: - Public actions

    func install(_ kinds: [ModuleKind]) {
        guard let brew = brewPath else {
            emit("Homebrew is not installed. Download it from https://brew.sh and try again.")
            finish(false)
            return
        }
        let steps = kinds.compactMap { kind -> String? in
            if let cask = kind.brewCask {
                if let vendor = kind.vendorInstaller {
                    return vendorInstallScript(brew: brew, cask: cask, app: vendor.appName, bundleID: vendor.bundleID)
                }
                return "echo '› Installing \(kind.title)…'; \"\(brew)\" install --cask \(cask)"
            }
            if kind == .clamd {
                return "echo '› Installing ClamAV…'; \"\(brew)\" install clamav"
            }
            return nil
        }
        guard !steps.isEmpty else { finish(true); return }
        run(PackageScript.header + steps.joined(separator: "\n") + "\necho '› Setup steps finished. Check the layer status to confirm installation.'")
    }

    private func vendorInstallScript(brew: String, cask: String, app: String, bundleID: String) -> String {
        """
        (
          echo '› Downloading \(app)…'
          "\(brew)" fetch --cask \(cask)
          SHIELD_ARCHIVE=$("\(brew)" --cache --cask \(cask))
          SHIELD_STAGING=$(/usr/bin/mktemp -d /tmp/shield-install.XXXXXX)
          trap '/bin/rm -rf "$SHIELD_STAGING"' EXIT
          /usr/bin/ditto -x -k "$SHIELD_ARCHIVE" "$SHIELD_STAGING"
          SHIELD_INSTALLER="$SHIELD_STAGING/\(app).app"
          if ! /usr/bin/codesign --verify --strict --deep -R='anchor apple generic and certificate leaf[subject.OU] = "VBG97UB4TA" and identifier "\(bundleID)"' "$SHIELD_INSTALLER"; then
            echo 'The Objective-See installer signature could not be verified.'
            exit 1
          fi
          echo '› Complete the installation in the Objective-See window.'
          /usr/bin/open -n -W "$SHIELD_INSTALLER"
        )
        """
    }

    func setupClamAV() {
        guard let brew = clamBrewPath else {
            emit("Homebrew is not installed. Download it from https://brew.sh and try again.")
            finish(false)
            return
        }
        let script = PackageScript.header + """
        PREFIX=$("\(brew)" --prefix)
        ETC="$PREFIX/etc/clamav"
        if [ ! -x "$PREFIX/sbin/clamd" ] && [ ! -x "$PREFIX/bin/clamd" ]; then
          echo '› Installing ClamAV…'
          "\(brew)" install clamav
        fi
        mkdir -p "$ETC"
        if [ ! -f "$ETC/freshclam.conf" ]; then
          cp "$ETC/freshclam.conf.sample" "$ETC/freshclam.conf"
          /usr/bin/sed -i '' '/^Example/d' "$ETC/freshclam.conf"
          echo '› Created freshclam.conf'
        fi
        \(PackageScript.ensureClamd)
        echo '› Downloading the signature database. The first download is large.'
        if ! "$PREFIX/bin/freshclam" --config-file="$ETC/freshclam.conf"; then
          echo '› The signature download failed. Checking whether the existing database can be used.'
        fi
        \(PackageScript.waitForClamd(brew))
        """
        run(script)
    }

    func updateSignatures() {
        guard let brew = clamBrewPath else {
            emit("Homebrew is not installed.")
            finish(false)
            return
        }
        let script = PackageScript.header + """
        PREFIX=$("\(brew)" --prefix)
        if [ ! -x "$PREFIX/bin/freshclam" ]; then
          echo 'ClamAV is not installed. Run the setup first.'
          exit 1
        fi
        "$PREFIX/bin/freshclam" --config-file="$PREFIX/etc/clamav/freshclam.conf"
        """
        run(script)
    }

    func startClamd() {
        guard let brew = clamBrewPath else {
            emit("Homebrew is not installed.")
            finish(false)
            return
        }
        let script = PackageScript.header + """
        PREFIX=$("\(brew)" --prefix)
        ETC="$PREFIX/etc/clamav"
        if [ ! -x "$PREFIX/bin/clamdscan" ]; then
          echo 'ClamAV is not installed. Run Set Up ClamAV first.'
          exit 1
        fi
        \(PackageScript.ensureClamd)
        \(PackageScript.waitForClamd(brew))
        """
        run(script)
    }

    func stopClamd() {
        let brew = clamBrewPath
        let script = PackageScript.header + """
        \(PackageScript.clamdJobCheck)
        if has_system_clamd; then
          echo 'ClamAV is running as a system service. Stop it with the tool that registered the service.'
          exit 1
        fi
        if has_user_clamd; then
          \(brew.map { "\"\($0)\" services stop --max-wait=15 clamav" } ?? "echo 'Homebrew is required to stop the registered ClamAV service.'; exit 1")
        fi
        if has_user_clamd || /usr/bin/pgrep -x clamd >/dev/null 2>&1; then
          echo 'A ClamAV daemon is still running. Stop it with the tool that started it.'
          exit 1
        fi
        echo 'ClamAV daemon is stopped.'
        """
        run(script)
    }

    func cancel() {
        process?.terminate()
    }

    // MARK: - Process handling

    private func run(_ script: String) {
        guard !isBusy else { return }
        isBusy = true
        emit("")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script]
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        environment["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        process.environment = environment

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        self.process = process

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            if let text = String(data: data, encoding: .utf8), !text.isEmpty {
                DispatchQueue.main.async { self?.emit(text.trimmingCharacters(in: .newlines)) }
            }
        }

        process.terminationHandler = { [weak self] finished in
            pipe.fileHandleForReading.readabilityHandler = nil
            DispatchQueue.main.async {
                self?.isBusy = false
                self?.process = nil
                self?.finish(finished.terminationStatus == 0)
            }
        }

        do {
            try process.run()
        } catch {
            emit(error.localizedDescription)
            isBusy = false
            finish(false)
        }
    }

    private func emit(_ text: String) {
        onOutput?(text)
    }

    private func finish(_ success: Bool) {
        onFinish?(success)
    }
}

private enum PackageScript {
    static let header = "#!/bin/sh\nset -eu -o pipefail\n"

    static let clamdJobCheck = """
    SHIELD_UID=$(/usr/bin/id -u)
    has_clamd_job() {
      for label in \(ClamAVService.launchLabels.joined(separator: " ")); do
        if /bin/launchctl print "$1/$label" >/dev/null 2>&1; then return 0; fi
      done
      return 1
    }
    has_system_clamd() { has_clamd_job system; }
    has_user_clamd() { has_clamd_job "gui/$SHIELD_UID" || has_clamd_job "user/$SHIELD_UID"; }
    """

    static func waitForClamd(_ brew: String) -> String {
        """
        \(clamdJobCheck)
        if ! has_system_clamd && ! has_user_clamd && ! /usr/bin/pgrep -x clamd >/dev/null 2>&1; then
          echo '› Starting the ClamAV daemon as a background service…'
          "\(brew)" services start clamav
        fi
        echo '› Waiting for ClamAV to finish loading its signature database…'
        if "$PREFIX/bin/clamdscan" --config-file="$ETC/clamd.conf" --ping=30:2; then
          echo 'ClamAV is ready.'
        else
          echo 'ClamAV did not respond. Check its service and logs from Open on the dashboard.'
          /usr/bin/tail -n 12 "$PREFIX/var/log/clamav.log" 2>/dev/null || true
          exit 1
        fi
        """
    }

    /// A new setup needs a socket and signature database. Leave custom configurations intact.
    static let ensureClamd = """
        mkdir -p "$PREFIX/var/run/clamav" "$PREFIX/var/tmp" "$PREFIX/var/log"
        if [ ! -e "$ETC/clamd.conf" ] || /usr/bin/cmp -s "$ETC/clamd.conf" "$ETC/clamd.conf.sample"; then
          SHIELD_CLAMD_CONFIG=$(/usr/bin/mktemp "$ETC/clamd.conf.XXXXXX")
          trap '/bin/rm -f "$SHIELD_CLAMD_CONFIG"' EXIT
          {
            printf '%s\\n' "LocalSocket $PREFIX/var/run/clamav/clamd.sock"
            printf '%s\\n' "LocalSocketMode 660"
            printf '%s\\n' "DatabaseDirectory $PREFIX/var/lib/clamav"
            printf '%s\\n' "TemporaryDirectory $PREFIX/var/tmp"
            printf '%s\\n' "ConcurrentDatabaseReload no"
            printf '%s\\n' "LogFile $PREFIX/var/log/clamav.log"
            printf '%s\\n' "LogTime yes"
            printf '%s\\n' "LogFileMaxSize 5M"
            printf '%s\\n' "MaxThreads 4"
            printf '%s\\n' "MaxFileSize 100M"
            printf '%s\\n' "MaxScanSize 400M"
            printf '%s\\n' "AlertExceedsMax yes"
          } > "$SHIELD_CLAMD_CONFIG"
          /bin/mv -f "$SHIELD_CLAMD_CONFIG" "$ETC/clamd.conf"
          echo '› Wrote a working clamd.conf'
        fi
        """
}
