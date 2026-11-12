import Foundation
import BossCore

/// Tails session transcripts by byte offset (never rescans) off the main thread.
actor UsageScanner {
    private var ledger: UsageLedger
    private var offsets: [String: UInt64] = [:]
    private let projectsDir: URL
    /// The last scan's read error (shown as a warning; usage may be undercounted), nil when clean.
    private(set) var lastError: String?

    init(claudeHome: URL) {
        projectsDir = claudeHome.appendingPathComponent("projects", isDirectory: true)
        ledger = UsageLedger(dayStart: Calendar.current.startOfDay(for: Date()))
    }

    /// Scans every session's transcript plus its subagents' transcripts.
    func scan(_ specs: [LaunchSpec]) -> UsageLedger {
        lastError = nil
        let today = Calendar.current.startOfDay(for: Date())
        if today != ledger.dayStart {
            // New day: reset totals; reread from the start, the day filter drops old lines.
            ledger = UsageLedger(dayStart: today)
            offsets = [:]
        }
        for spec in specs {
            for file in files(for: spec) { read(file, team: spec.name, dir: spec.dir) }
        }
        return ledger
    }

    private func files(for spec: LaunchSpec) -> [URL] {
        let dir = projectsDir.appendingPathComponent(transcriptDirName(for: spec.dir), isDirectory: true)
        var out = [dir.appendingPathComponent(spec.sessionID + ".jsonl")]
        let subs = dir.appendingPathComponent(spec.sessionID, isDirectory: true)
            .appendingPathComponent("subagents", isDirectory: true)
        guard FileManager.default.fileExists(atPath: subs.path) else { return out }   // no subagents yet
        do {
            let names = try FileManager.default.contentsOfDirectory(atPath: subs.path)
            out += names.filter { $0.hasSuffix(".jsonl") }.map { subs.appendingPathComponent($0) }
        } catch {
            Log.error("cannot list \(subs.path): \(error)")
            lastError = "cannot list \(subs.path): \(error)"
        }
        return out
    }

    private func read(_ url: URL, team: String, dir: String) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }   // not created yet
        let handle: FileHandle
        do { handle = try FileHandle(forReadingFrom: url) } catch {
            Log.error("cannot open \(url.lastPathComponent): \(error)")
            lastError = "cannot open \(url.lastPathComponent): \(error)"
            return
        }
        defer { try? handle.close() }
        var offset = offsets[url.path] ?? 0
        defer { offsets[url.path] = offset }
        do {
            // Chunked: the first scan and the one after midnight read whole transcripts (up to ~80 MB).
            try readLines(handle, offset: &offset) { line in
                guard let r = parseUsageLine(Substring(decoding: line, as: UTF8.self)) else { return }
                ledger.add(r, team: team, dir: dir)
            }
        } catch {
            Log.error("usage read failed for \(url.lastPathComponent): \(error)")
            lastError = "usage read failed for \(url.lastPathComponent): \(error)"
        }
    }
}
