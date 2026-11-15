import Foundation

/// MAIL indicator: read-only view of the optional email-watch module's launchd job
/// (modules/email-watch, installed in ~/.claude/automation/email-watch). Hidden when not installed.
public let mailWatchLabel = "com.claudeboss.emailwatch"
/// Installs from before the module (0.8.x) run under this label until modules/email-watch/install.sh is run once by hand.
public let mailWatchLegacyLabel = "com.peterv.emailwatch"
/// Installed = watch.sh present (uninstall.sh removes it, keeping state). Work account only:
/// nil in Home and in a test instance, so the MAIL chip, the prompt and `--from-queue` never see the real mail.
public func mailWatchDir(home: String, edition: Edition, isTest: Bool = false) -> String? {
    edition.isHome || isTest ? nil : home + "/.claude/automation/email-watch"
}

/// `--from-queue` server side: refuses in Home before any file is read; `read` gets the queue path.
public func fromQueueAsk(_ p: BossPaths, line n: Int, read: (String) -> String?) -> (ask: AskRequest?, error: String?) {
    guard !p.edition.isHome else { return (nil, "--from-queue is work-only: Claude Boss Home has no email watch") }
    guard !p.isTest else { return (nil, "--from-queue is off in a test instance: it must never see the real mail") }
    guard let dir = p.emailWatchDir else { return (nil, "the email-watch module is not installed") }
    return queueAsk(queue: read(dir + "/queue.jsonl") ?? "", line: n)
}
public let mailWatchInterval: TimeInterval = 600   // the plist's StartInterval
/// A run writes its log line only after Haiku finishes, so allow that much past the interval.
public let mailWatchGrace: TimeInterval = 300

/// One run from run.log: `=== <ISO> since N rc=R cost=$C`, then the model output, then
/// `=== ok, N new item(s), boss_up=B` or `=== FAILED ...`. A header without a result line failed.
public struct MailRun: Equatable, Sendable {
    public var date: Date
    public var ok = false
    public var newItems: Int?
    public var cost: Double?
    public init(date: Date, ok: Bool = false, newItems: Int? = nil, cost: Double? = nil) {
        self.date = date; self.ok = ok; self.newItems = newItems; self.cost = cost
    }
}

public func parseMailLog(_ text: String) -> [MailRun] {
    let iso = ISO8601DateFormatter()
    var runs: [MailRun] = []
    for line in text.split(whereSeparator: \.isNewline) where line.hasPrefix("=== ") {
        let words = line.dropFirst(4).split(separator: " ")
        if let first = words.first, let date = iso.date(from: String(first)) {
            let cost = words.first { $0.hasPrefix("cost=$") }.flatMap { Double($0.dropFirst(6)) }
            runs.append(MailRun(date: date, cost: cost))
        } else if !runs.isEmpty, line.hasPrefix("=== ok,") {
            runs[runs.count - 1].ok = true
            runs[runs.count - 1].newItems = words.count > 1 ? Int(words[1]) : nil
        }
    }
    return runs
}

public enum MailDot: Equatable, Sendable { case green, amber, grey }

public struct MailStatus: Equatable, Sendable {
    public var loaded: Bool
    public var runs: [MailRun]
    /// The label that is loaded (or the current one when none is).
    public var label: String
    public init(loaded: Bool, runs: [MailRun], label: String = mailWatchLabel) {
        self.loaded = loaded; self.runs = runs; self.label = label
    }

    public var last: MailRun? { runs.last }
    public var next: Date? { last.map { $0.date + mailWatchInterval } }

    public func dot(now: Date) -> MailDot {
        guard loaded else { return .grey }
        guard let last, last.ok, now.timeIntervalSince(last.date) <= mailWatchInterval + mailWatchGrace else { return .amber }
        return .green
    }

    /// "4:12" until the next run, "due" once it is past.
    public func countdown(now: Date) -> String {
        guard loaded, let next else { return "" }
        let s = Int(next.timeIntervalSince(now).rounded(.up))
        return s > 0 ? String(format: "%d:%02d", s / 60, s % 60) : "due"
    }

    public func tooltip(now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        var lines = ["Email watch (\(label)): " + (loaded ? "loaded" : "not loaded")]
        if let last {
            let when = last.date.formatted(date: .omitted, time: .shortened)
            let result = last.ok ? "\(last.newItems ?? 0) new item(s)" : "FAILED"
            lines.append("Last pull: \(when) · \(result)" + (last.cost.map { " · " + usd($0, digits: 4, locale: locale) } ?? ""))
        } else {
            lines.append("No runs logged yet")
        }
        let today = runs.filter { calendar.isDate($0.date, inSameDayAs: now) }
        let failed = today.filter { !$0.ok }.count
        lines.append("Today: \(today.count) run(s)" + (failed > 0 ? ", \(failed) failed" : "")
                     + " · " + usd(today.compactMap(\.cost).reduce(0, +), locale: locale))
        lines.append("Click to open run.log")
        return lines.joined(separator: "\n")
    }
}

/// `boss ask --from-queue <n>`: the app reads line `n` (1-based) of queue.jsonl itself, so no
/// email text ever passes through the manager's shell. The fields are untrusted: re-sanitized here
/// like filter.py does (the file may have been written by something else), and the link kept only
/// when it points at Gmail.
public func queueAsk(queue: String, line n: Int) -> (ask: AskRequest?, error: String?) {
    let lines = queue.split(separator: "\n", omittingEmptySubsequences: false)
    guard n >= 1, n <= lines.count, !lines[n - 1].isEmpty else { return (nil, "queue.jsonl has no line \(n)") }
    guard let obj = try? JSONSerialization.jsonObject(with: Data(lines[n - 1].utf8)) as? [String: Any] else {
        return (nil, "queue.jsonl line \(n) is not a JSON object")
    }
    func clean(_ k: String) -> String {
        let s = (obj[k] as? String ?? "").unicodeScalars.filter { c in
            !CharacterSet.controlCharacters.contains(c) && !"'\"`$\\".unicodeScalars.contains(c)
        }
        return String(String.UnicodeScalarView(s).prefix(100))
    }
    let link = clean("link")
    let safeLink = link.hasPrefix("https://mail.google.com/") ? " (\(link))" : ""
    // [mail n]: the manager re-pins a Later answer with `--from-queue n`; the same line gives the same text.
    let q = "[mail \(n)] \(clean("from")): \(clean("subject")) - \(clean("ask"))\(safeLink)"
    return (AskRequest(question: q, options: mailOptions(invite: obj["kind"] as? String == "invite")), nil)
}

/// Where the app's queue count starts this check, and the lines to pin now: complete ("\n"-ended)
/// lines after it. `pinned` is the app's own count in state.json; nil = first run on this build: start
/// after acked.txt (lines up to it were answered under the old prompt), or at the end when acked.txt is
/// missing or not a number, so the whole history is never pinned. Clamped to the line count, so a
/// truncated queue resumes with its next line.
/// `lines` is empty when there is nothing to pin: a Range, never an Optional ClosedRange, so no caller can
/// fall back to an inverted `1...0` (the 0.14.0 launch crash).
public func queueToPin(queue: String, pinned: Int?, acked: String?) -> (start: Int, lines: Range<Int>) {
    let complete = queue.filter { $0 == "\n" }.count
    let start = min(max(pinned ?? Int((acked ?? "").trimmingCharacters(in: .whitespacesAndNewlines)) ?? complete, 0), complete)
    return (start, (start + 1)..<(complete + 1))   // start <= complete (clamped above)
}

/// BOSS_TEST_MAIL_DIR for a work test instance: the dir, unless it resolves into the real module under
/// `realHome` (getpwuid's, since CFFIXED_USER_HOME fakes the app's home). nil = no pump.
public func testMailDir(_ dir: String?, realHome: String) -> String? {
    let resolved = { (p: String) in URL(fileURLWithPath: p).resolvingSymlinksInPath().path }
    guard let dir else { return nil }
    let d = resolved(dir), real = resolved(mailWatchDir(home: realHome, edition: .work) ?? "/")
    return d == real || d.hasPrefix(real + "/") ? nil : d
}

/// Same email pin: same tagged text, or an old untagged pin (made before the tag) with the same text.
/// Two queue lines with identical text are still two pins.
public func sameMailPin(_ open: String, _ new: String) -> Bool {
    open == new || (mailPinKey(open) == open && open == mailPinKey(new))
}

/// An email pin's text without its "[mail n] " tag.
public func mailPinKey(_ q: String) -> String {
    guard q.hasPrefix("[mail "), let r = q.range(of: "] "),
          Int(q[q.index(q.startIndex, offsetBy: 6)..<r.lowerBound]) != nil else { return q }
    return String(q[r.upperBound...])
}

/// Answer sets for an email pin; mgr acts on the label (see Prompts.emailWatchSection). No kind = normal email.
public func mailOptions(invite: Bool) -> [String] {
    invite
        ? ["Accept + label & archive::RSVP yes, then label and archive",
           "Decline + label & archive::RSVP no, then label and archive",
           "Ignore + label & archive::no RSVP, just label and archive",
           "Later::keep it, ask again later"]
        : ["Handle it::work on it now",
           "Label & archive::file it under its Gmail label, no reply",
           "Ignore::drop it, leave in inbox",
           "Later::keep it, ask again later"]
}
