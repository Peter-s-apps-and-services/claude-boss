import Foundation
import BossCore

/// usage-history.json: closed days backfilled from transcripts, plus observed limit resets.
extension Store {
    var historyFile: URL { files.support.appendingPathComponent("usage-history.json") }

    func loadHistory() {
        history = UsageHistory.load(historyFile)
        historyLoaded = true
        updateHistory()
    }

    /// Absorbs closed days after `filledThrough` (all of them on first run) off the main thread.
    func updateHistory() {
        let cal = Calendar.current
        let now = Date()
        let yesterday = historyDay(cal.date(byAdding: .day, value: -1, to: now)!, cal)
        guard historyLoaded, !historyScanning, (history.filledThrough ?? "") < yesterday else { return }
        historyScanning = true
        // Files touched since the first missing day can hold it; older ones cannot.
        let since = history.filledThrough.flatMap { day -> Date? in
            let f = DateFormatter(); f.calendar = cal; f.timeZone = cal.timeZone; f.dateFormat = "yyyy-MM-dd"
            return f.date(from: day).flatMap { cal.date(byAdding: .day, value: 1, to: $0) }
        }
        let projects = files.claudeHome.appendingPathComponent("projects", isDirectory: true)
        // Background QoS: macOS throttles its CPU and disk I/O, so the first full scan (~1.5 GB) never competes with the UI.
        Log.info("usage history: scanning \(projects.path) for days after \(history.filledThrough ?? "none")")
        Task.detached(priority: .background) {
            let rows = scanTranscriptHistory(projects: projects, since: since, calendar: cal)
            await MainActor.run {
                self.historyScanning = false
                self.history.absorb(rows, yesterday: yesterday, today: now, calendar: cal)
                self.saveHistory()
                Log.info("usage history: done in \(Int(Date().timeIntervalSince(now)))s, \(self.history.rows.count) rows through \(yesterday)")
            }
        }
    }

    /// Called on every status line: stores each new resets_at once.
    func recordResets() {
        guard historyLoaded else { return }
        var h = history
        if let r = fiveHour?.resetsAt { UsageHistory.record(r, in: &h.resets5h) }
        if let r = weekly?.resetsAt { UsageHistory.record(r, in: &h.resetsWeekly) }
        guard h != history else { return }
        history = h
        saveHistory()
    }

    private func saveHistory() {
        do { try history.save(historyFile) } catch {
            Log.error("cannot save usage history: \(error)")
            notices.post("Cannot save usage history: \(error.localizedDescription)", level: .warning, now: Date())
        }
    }
}
