import Foundation
import BossCore

/// MAIL indicator: read-only polling of the email-watch job. Never starts, stops or edits it.
extension Store {
    private static var mailLastCheck: Date?
    private static var mailLogMtime: Date?
    private static var mailRuns: [MailRun] = []
    private static var mailCapNotice: String?

    /// Called every 2s; does real work every 15s: one `launchctl list <label>` and a re-read
    /// of run.log only when its mtime changed.
    func checkMailWatch() {
        if let last = Self.mailLastCheck, Date().timeIntervalSince(last) < 15 { return }
        Self.mailLastCheck = Date()
        pumpMailQueue()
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

    /// Pins each new email-watch queue.jsonl line (as `boss ask --from-queue <n>` did) and mirrors the
    /// count to acked.txt, so the manager needs no Monitor. Work only: emailWatchDir is nil in Home, in a
    /// test instance (except a BOSS_TEST_MAIL_DIR scratch queue: scripts/launch-smoke.sh) and when the module is not installed. Runs with the 15 s MAIL check.
    /// ponytail: reads the whole queue each time; fine at a few lines a day, tail by offset if it grows to MBs.
    func pumpMailQueue() {
        guard restored, let dir = files.paths.emailWatchDir,
              let queue = try? String(contentsOfFile: dir + "/queue.jsonl", encoding: .utf8) else { return }
        let ackedPath = dir + "/acked.txt"
        let acked = try? String(contentsOfFile: ackedPath, encoding: .utf8)
        let plan = queueToPin(queue: queue, pinned: queuePinned, acked: acked)
        var done = plan.start, capped = false
        for n in plan.lines {
            let built = queueAsk(queue: queue, line: n)
            guard let a = built.ask else {
                Log.error("email queue line \(n) skipped: \(built.error ?? "bad line")")   // never stalls the queue
                done = n; continue
            }
            if !asks.contains(where: { sameMailPin($0.question, a.question ?? "") }), let e = pinAsk(a, limit: askMaxOpenEmail).error {
                // 15 open: stop here and retry next check, so no email is dropped. Posted again only
                // when the waiting count changes, so a dismissed notice stays dismissed.
                let text = "Email not pinned: \(plan.lines.upperBound - n) waiting, \(e)"
                if text != Self.mailCapNotice { Self.mailCapNotice = text; notices.post(text, now: Date()) }
                capped = true
                break
            }
            done = n
        }
        if !capped, Self.mailCapNotice != nil { Self.mailCapNotice = nil; notices.clear(prefix: "Email not pinned") }
        if queuePinned != done { queuePinned = done; persist() }   // persisted first: a crash re-pins nothing
        if Int((acked ?? "").trimmingCharacters(in: .whitespacesAndNewlines)) != done {
            try? String(done).write(toFile: ackedPath, atomically: true, encoding: .utf8)
        }
        syncArchivedMail(dir: dir, queue: queue)
    }

    /// Mail pins archived in Gmail: closes each open mail pin labels.txt (written by watch.sh from
    /// get_thread METADATA_ONLY) reports archived, then lists the open ones' thread ids in pinned.txt
    /// for the next watch run. A missing, stale or unclear labels.txt closes nothing.
    private func syncArchivedMail(dir: String, queue: String) {
        let labels = try? String(contentsOfFile: dir + "/labels.txt", encoding: .utf8)
        let gone = mailPinsArchived(asks, queue: queue, archived: archivedThreads(labels, now: Date()))
        if !gone.isEmpty {
            asks.removeAll { q in gone.contains { $0.id == q.id } }
            persist()
            for q in gone {
                Log.info("mail pin Q\(q.id) closed: archived in Gmail")
                _ = typeToManager(mailArchivedMessage(q))   // dead mgr: still closed
            }
        }
        let pinned = mailPinnedFile(asks, queue: queue), path = dir + "/pinned.txt"
        if (try? String(contentsOfFile: path, encoding: .utf8)) ?? "" != pinned {
            try? pinned.write(toFile: path, atomically: true, encoding: .utf8)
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
