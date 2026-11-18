import AppKit
import BossCore

/// Q18: the log file, "crashed last time" and Help > Send Diagnostics.
extension Store {
    var logFile: URL { files.support.appendingPathComponent("logs/boss.log") }
    /// Unlike `files.launchMarker` (startup crash → safe mode), this one lives until a clean quit.
    private var runMarker: LaunchMarker { LaunchMarker(url: files.support.appendingPathComponent("running")) }

    private var versionLine: String {
        let i = Bundle.main.infoDictionary ?? [:]
        return "\(appEdition.appName) \(i["CFBundleShortVersionString"] as? String ?? "dev") (\(i["BossGitSha"] as? String ?? "?"))"
    }

    /// At launch, before anything else logs.
    func startDiagnostics() {
        Log.start(file: logFile)
        let crashed = runMarker.begin()
        Log.info("launch: \(versionLine), macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        if crashed {
            Log.error("previous run did not quit cleanly")
            error = String(localized: "\(appEdition.appName) quit unexpectedly last time: Help > Send Diagnostics makes a zip you can send")
        }
    }

    /// From applicationWillTerminate (the forced-exit update path calls it too).
    func endDiagnostics() {
        Log.info("clean quit")
        runMarker.finish()
    }

    /// Send Diagnostics: writes the privacy-safe zip (BossCore Diagnostics.exportNow) to
    /// Downloads off the main thread and shows it in Finder. Nothing is uploaded.
    func exportDiagnostics() {
        // The real home: under CFFIXED_USER_HOME paths still carry it.
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let tokens = ([manager] + teams).compactMap { $0.map { sessionToken(for: $0.spec.sessionID, key: hookKey) } }
        let support = files.support, edition = appEdition, isTest = files.paths.isTest, key = hookKey
        let i = Bundle.main.infoDictionary ?? [:]
        let version = "\(i["CFBundleShortVersionString"] as? String ?? "dev") (\(i["BossGitSha"] as? String ?? "?"))"
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try Diagnostics.exportNow(support: support, home: home, edition: edition, isTest: isTest,
                                                            bossVersion: version, extraSecrets: [key] + tokens, outDir: downloads) }
            DispatchQueue.main.async {
                switch result {
                case .success(let zip):
                    Log.info("exported diagnostics to \(zip.path)")
                    NSWorkspace.shared.activateFileViewerSelecting([zip])
                case .failure(let error):
                    Log.error("export diagnostics failed: \(error)")
                    self.error = String(localized: "Send Diagnostics failed: \(error.localizedDescription)")
                }
            }
        }
    }
}
