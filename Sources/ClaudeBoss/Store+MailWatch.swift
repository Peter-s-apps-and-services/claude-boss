import Foundation
import BossCore

/// MAIL indicator: read-only polling of the email-watch job. Never starts, stops or edits it.
extension Store {
    private static var mailLastCheck: Date?
    private static var mailLogMtime: Date?
    private static var mailRuns: [MailRun] = []

    /// Called every 2s; does real work every 15s: one `launchctl list <label>` and a re-read
    /// of run.log only when its mtime changed.
    func checkMailWatch() {
        if let last = Self.mailLastCheck, Date().timeIntervalSince(last) < 15 { return }
        Self.mailLastCheck = Date()
        let mtime = Self.mailLogMtime, cached = Self.mailRuns
        Task.detached {
            guard let dir = mailWatchDir(home: NSHomeDirectory(), edition: appEdition, isTest: ProcessInfo.processInfo.environment["BOSS_VAULT"] != nil),
                  FileManager.default.fileExists(atPath: dir + "/watch.sh") else {
                await MainActor.run { self.mailWatch = nil }   // Home or not installed: hidden
                return
            }
            let log = dir + "/run.log"
            let m = (try? FileManager.default.attributesOfItem(atPath: log))?[.modificationDate] as? Date
            let runs = m == mtime ? cached : Self.readTail(log).map(parseMailLog) ?? []
            let label = [mailWatchLabel, mailWatchLegacyLabel].first(where: Self.launchdLoaded)
            let status = MailStatus(loaded: label != nil, runs: runs, label: label ?? mailWatchLabel)
            await MainActor.run {
                Self.mailLogMtime = m; Self.mailRuns = runs
                if self.mailWatch != status { self.mailWatch = status }
            }
        }
    }

    /// ponytail: last 512 KB only (~a day of runs); today's count undercounts if Haiku output balloons.
    nonisolated private static func readTail(_ path: String) -> String? {
        guard let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: size > 512_000 ? size - 512_000 : 0)
        return (try? h.readToEnd()).map { String(decoding: $0, as: UTF8.self) }
    }

    nonisolated private static func launchdLoaded(_ label: String) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = ["list", label]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }
}
