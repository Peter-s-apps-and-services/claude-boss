import AppKit
import BossCore

/// Q18: the log file, "crashed last time" and Help > Export Diagnostics.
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
            error = String(localized: "\(appEdition.appName) quit unexpectedly last time: Help > Export Diagnostics makes a zip you can send")
        }
    }

    /// From applicationWillTerminate (the forced-exit update path calls it too).
    func endDiagnostics() {
        Log.info("clean quit")
        runMarker.finish()
    }

    /// Writes a redacted zip to Downloads and shows it in Finder.
    func exportDiagnostics() {
        let fm = FileManager.default
        // The real home: under CFFIXED_USER_HOME paths still carry it.
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        let stamp = ISO8601DateFormatter().string(from: Date()).prefix(16).replacingOccurrences(of: ":", with: "")
        let downloads = fm.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let zip = downloads.appendingPathComponent("\(appEdition.appName) diagnostics \(stamp).zip")
        // Never the curlrc, bin/boss or session-settings.json: they hold the session token.
        var list: [(name: String, url: URL)] = [("boss.log", logFile), ("boss.1.log", Log.older(logFile)),
                                                ("config.json", files.configFile), ("state.json", files.state)]
        let reports = fm.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Logs/DiagnosticReports")
        list += Diagnostics.crashReports(in: reports, name: "ClaudeBoss").map { ($0.lastPathComponent, $0) }
        let notices = notices.history.map { "\($0.date) \($0.text)" }.joined(separator: "\n")
        let info = """
            \(versionLine)
            macOS \(ProcessInfo.processInfo.operatingSystemVersionString)
            sessions: manager \(manager == nil ? "none" : "running"), \(teams.count) teams

            Recent notices (newest first):
            \(notices)
            """
        do {
            try Diagnostics.export(files: list, info: info, home: home,
                                   secrets: [hookKey, NSFullUserName(), NSUserName()]
                                       + ([manager] + teams).compactMap { $0.map { sessionToken(for: $0.spec.sessionID, key: hookKey) } }, to: zip)
            Log.info("exported diagnostics to \(zip.path)")
            NSWorkspace.shared.activateFileViewerSelecting([zip])
        } catch {
            Log.error("export diagnostics failed: \(error)")
            self.error = String(localized: "Export diagnostics failed: \(error.localizedDescription)")
        }
    }
}
