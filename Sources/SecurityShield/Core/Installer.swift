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
        guard let brew = brewPath else {
            emit("Homebrew is not installed. Download it from https://brew.sh and try again.")
            finish(false)
            return
        }
        let script = PackageScript.header + """
        PREFIX=$("\(brew)" --prefix)
        ETC="$PREFIX/etc/clamav"
        if [ ! -x "$PREFIX/bin/clamd" ]; then
          echo '› Installing ClamAV…'
          "\(brew)" install clamav
        fi
        mkdir -p "$ETC"
        if [ ! -f "$ETC/freshclam.conf" ]; then
          cp "$ETC/freshclam.conf.sample" "$ETC/freshclam.conf"
          /usr/bin/sed -i '' '/^Example/d' "$ETC/freshclam.conf"
          echo '› Created freshclam.conf'
        fi
        \(PackageScript.ensureClamd(brew))
        echo '› Downloading the signature database. The first download is large.'
        "$PREFIX/bin/freshclam" --config-file="$ETC/freshclam.conf" || true
        echo '› Starting the ClamAV daemon as a background service…'
        "\(brew)" services restart clamav
        sleep 4
        if "$PREFIX/bin/clamdscan" --config-file="$ETC/clamd.conf" --ping=1; then
          echo 'ClamAV is ready.'
        else
          echo 'ClamAV did not start. Last log lines:'
          tail -n 12 "$PREFIX/var/log/clamav.log" 2>/dev/null
          exit 1
        fi
        """
        run(script)
    }

    func updateSignatures() {
        guard let brew = brewPath else {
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
        guard let brew = brewPath else {
            emit("Homebrew is not installed.")
            finish(false)
            return
        }
        let script = PackageScript.header + """
        PREFIX=$("\(brew)" --prefix)
        \(PackageScript.ensureClamd(brew))
        "\(brew)" services restart clamav
        sleep 4
        if "$PREFIX/bin/clamdscan" --config-file="$PREFIX/etc/clamav/clamd.conf" --ping=1; then
          echo 'ClamAV daemon is running.'
        else
          echo 'ClamAV did not start. Last log lines:'
          tail -n 12 "$PREFIX/var/log/clamav.log" 2>/dev/null
          exit 1
        fi
        """
        run(script)
    }

    func enableFirewall() {
        guard !isBusy else { return }
        isBusy = true
        emit("macOS will ask for your administrator password.")

        let command = "do shell script \"/usr/libexec/ApplicationFirewall/socketfilterfw --setglobalstate on\" with administrator privileges"
        let result = Shell.run("/usr/bin/osascript", ["-e", command], timeout: 120)
        isBusy = false
        if result.status == 0 {
            emit("Firewall enabled.")
            finish(true)
        } else {
            emit(result.combined.isEmpty ? "Could not enable the firewall." : result.combined)
            finish(false)
        }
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

    /// Homebrew ships a clamd.conf with every option commented out, so clamd cannot start.
    /// Write a small working configuration when the file has no socket set.
    static func ensureClamd(_ brew: String) -> String {
        """
        PREFIX=$("\(brew)" --prefix)
        ETC="$PREFIX/etc/clamav"
        mkdir -p "$PREFIX/var/run/clamav" "$PREFIX/var/tmp" "$PREFIX/var/log"
        if ! /usr/bin/grep -qE '^[[:space:]]*LocalSocket[[:space:]]' "$ETC/clamd.conf" 2>/dev/null; then
          {
            printf '%s\\n' "LocalSocket $PREFIX/var/run/clamav/clamd.sock"
            printf '%s\\n' "LocalSocketMode 660"
            printf '%s\\n' "DatabaseDirectory $PREFIX/var/lib/clamav"
            printf '%s\\n' "TemporaryDirectory $PREFIX/var/tmp"
            printf '%s\\n' "LogFile $PREFIX/var/log/clamav.log"
            printf '%s\\n' "LogTime yes"
            printf '%s\\n' "LogFileMaxSize 5M"
            printf '%s\\n' "MaxThreads 4"
            printf '%s\\n' "MaxFileSize 100M"
            printf '%s\\n' "MaxScanSize 400M"
            printf '%s\\n' "AlertExceedsMax yes"
          } > "$ETC/clamd.conf"
          echo '› Wrote a working clamd.conf'
        fi
        """
    }
}
