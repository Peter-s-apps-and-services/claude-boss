import Foundation
import CryptoKit

// Starter kit: optional setup tasks the manager walks a new user through, and generic
// skills it installs on request. Guides and skills ship in the app bundle (starter/).

public struct StarterTask: Equatable, Sendable {
    public let slug: String
    public let title: String
    /// Seeded in the Home edition too (Slack is a work thing by default; added there only on request).
    public let home: Bool
}

public let starterTaskList: [StarterTask] = [
    // First: the manager offers the top open one, one a day, so day one gets a real task.
    StarterTask(slug: "first-task", title: "Starter: Write your first real task", home: true),
    StarterTask(slug: "rules", title: "Starter: Refine your Rules", home: true),
    StarterTask(slug: "taste", title: "Starter: Set up a Taste folder", home: true),
    StarterTask(slug: "gmail", title: "Starter: Connect your email (Gmail)", home: true),
    StarterTask(slug: "slack", title: "Starter: Connect Slack", home: false),
    StarterTask(slug: "slack-files", title: "Starter: Send files to Slack", home: false),
    StarterTask(slug: "log", title: "Starter: Install /log session notes", home: true),
    StarterTask(slug: "calendar", title: "Starter: Connect Google Calendar", home: true),
    StarterTask(slug: "team-rules", title: "Starter: Add recommended team rules", home: true),
]

public let starterPrefix = "Starter:"

/// Task lines: empty team (the manager runs them itself), the workspace as dir so the line always parses.
public func starterTaskLines(workspace: String, isHome: Bool, all: Bool = false) -> [String] {
    precondition(workspace.hasPrefix("/"))
    return starterTaskList.filter { all || !isHome || $0.home }.map { "- [ ] \($0.title) | | \(workspace)" }
}

/// Appends the starter lines whose title is not in `text` yet, whatever their status there.
/// Append-only: every existing byte of `text` is kept.
public func addStarterTasks(to text: String, workspace: String, isHome: Bool, all: Bool = false) -> (text: String, added: [String]) {
    let have = Set(parseTasks(text).items.map(\.title))
    let missing = starterTaskLines(workspace: workspace, isHome: isHome, all: all).filter { line in
        !have.contains(parseTasks(line).items[0].title)
    }
    guard !missing.isEmpty else { return (text, []) }
    let sep = text.isEmpty || text.hasSuffix("\n") ? "" : "\n"
    let out = text + sep + missing.joined(separator: "\n") + "\n"
    assert(out.hasPrefix(text))
    return (out, missing)
}

// MARK: Skills

/// Where `boss starter install` puts skills. A test instance never gets the real config dir.
public func starterSkillsDir(claudeHome: String, isTest: Bool, supportDir: String, override: String?) -> String {
    if let o = override, o.hasPrefix("/") { return o }
    return isTest ? supportDir + "/test-skills" : claudeHome + "/skills"
}

public enum SkillState: String, Codable, Sendable {
    case notInstalled = "not installed"
    case installed
    case updateAvailable = "update available"
    /// The user edited their copy: it is theirs now and never updated.
    case modified = "modified by you"
    /// Same name, not installed by Claude Boss: never touched.
    case foreign = "your own skill (not from Claude Boss)"
}

/// Records what was installed: "<version> <checksum>".
public let skillMarker = ".boss-version"

/// SHA-256 over every regular file's relative path and bytes, sorted. Dot files, __pycache__ and snaps
/// (context-cost's old output) are skipped: the marker, caches, output and secrets are not the skill.
public func skillChecksum(_ dir: String) -> String {
    let fm = FileManager.default
    let base = URL(fileURLWithPath: dir).standardizedFileURL.path
    var files: [String] = []
    if let e = fm.enumerator(atPath: base) {
        while let rel = e.nextObject() as? String {
            let parts = rel.split(separator: "/")
            if parts.contains(where: { $0.hasPrefix(".") || $0 == "__pycache__" || $0 == "snaps" }) { continue }
            var d: ObjCBool = false
            if fm.fileExists(atPath: base + "/" + rel, isDirectory: &d), !d.boolValue { files.append(rel) }
        }
    }
    var h = SHA256()
    for rel in files.sorted() {
        h.update(data: Data(rel.utf8))
        h.update(data: Data([0]))
        h.update(data: fm.contents(atPath: base + "/" + rel) ?? Data())
        h.update(data: Data([0]))
    }
    return h.finalize().map { String(format: "%02x", $0) }.joined()
}

func skillVersion(_ dir: String) -> String {
    (try? String(contentsOfFile: dir + "/VERSION", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "0"
}

public func skillState(bundled: String, installed: String) -> SkillState {
    let fm = FileManager.default
    guard fm.fileExists(atPath: installed) else { return .notInstalled }
    guard let marker = try? String(contentsOfFile: installed + "/" + skillMarker, encoding: .utf8) else { return .foreign }
    let parts = marker.split(separator: " ").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    guard parts.count == 2 else { return .foreign }
    if skillChecksum(installed) != parts[1] { return .modified }
    return parts[0] == skillVersion(bundled) ? .installed : .updateAvailable
}

public struct StarterError: Error, CustomStringConvertible {
    public let description: String
}

/// Names of the bundled skills: the only names `install` accepts (no paths).
public func bundledSkills(_ starterDir: String) -> [String] {
    let dir = starterDir + "/skills"
    return ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [])
        .filter { !$0.hasPrefix(".") && FileManager.default.fileExists(atPath: dir + "/" + $0 + "/SKILL.md") }
        .sorted()
}

/// Installs or updates one bundled skill. Never overwrites a skill the user owns or edited.
/// Returns what it did, one line.
@discardableResult
public func installStarterSkill(_ name: String, starterDir: String, skillsDir: String) throws -> String {
    guard bundledSkills(starterDir).contains(name) else { throw StarterError(description: "no bundled skill '\(name)'") }
    let fm = FileManager.default
    let src = starterDir + "/skills/" + name, dst = skillsDir + "/" + name
    let state = skillState(bundled: src, installed: dst)
    let missing = { skillNeeds(name, starterDir: starterDir).filter { !fm.fileExists(atPath: skillsDir + "/" + $0) } }
    let hint = { (m: [String]) in m.isEmpty ? "" : "; it uses \(m.joined(separator: ", ")), not installed: offer them" }
    switch state {
    case .installed: return "\(name): already installed (\(skillVersion(src)))" + hint(missing())
    case .modified, .foreign: throw StarterError(description: "\(name): \(state.rawValue) at \(dst); left as is")
    case .notInstalled:
        try fm.createDirectory(atPath: skillsDir, withIntermediateDirectories: true)
        try fm.copyItem(atPath: src, toPath: dst)
    case .updateAvailable:
        // Unmodified copy: replace its files, keep its dot files (a user's .env stays).
        for item in try fm.contentsOfDirectory(atPath: dst) where !item.hasPrefix(".") {
            try fm.removeItem(atPath: dst + "/" + item)
        }
        for item in try fm.contentsOfDirectory(atPath: src) where !item.hasPrefix(".") {
            try fm.copyItem(atPath: src + "/" + item, toPath: dst + "/" + item)
        }
    }
    let version = skillVersion(src)
    try "\(version) \(skillChecksum(dst))\n".write(toFile: dst + "/" + skillMarker, atomically: true, encoding: .utf8)
    assert(skillState(bundled: src, installed: dst) == .installed)
    return "\(name): \(state == .notInstalled ? "installed" : "updated") (\(version)) at \(dst)" + hint(missing())
}

// MARK: Boss plugin

/// The skills of the bundled boss plugin (plugin/boss/skills), loaded in every Boss session as boss:<name>.
public func pluginSkills(_ pluginDir: String) -> [String] { bundledSkills(pluginDir) }

/// A copy `boss starter install` put there and nobody edited since: its .boss-version checksum still matches.
public func isUnchangedBossCopy(_ dir: String) -> Bool {
    guard let marker = try? String(contentsOfFile: dir + "/" + skillMarker, encoding: .utf8) else { return false }
    let parts = marker.split(separator: " ").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    return parts.count == 2 && skillChecksum(dir) == parts[1]
}

/// Personal skills to switch off inside Boss sessions: unchanged Boss-installed copies of the plugin's
/// skills (the plugin replaces them) plus the user's own list. Edited or foreign copies stay unless listed.
/// ponytail: checked once per app launch (settings are written then); an edit later in the day applies at next launch.
public func bossSkillsOff(skillsDir: String, pluginSkills: [String], hidden: [String]) -> [String] {
    let auto = pluginSkills.filter { isUnchangedBossCopy(skillsDir + "/" + $0) }
    return Array(Set(auto + hidden)).sorted()
}

/// Starter skills the plugin's skills name in REQUIRES (e.g. readable-text): offered like any starter skill.
public func pluginNeeds(_ pluginDir: String, starterDir: String) -> [String] {
    let starter = Set(bundledSkills(starterDir))
    var out: [String] = []
    for n in pluginSkills(pluginDir) {
        let text = (try? String(contentsOfFile: pluginDir + "/skills/" + n + "/REQUIRES", encoding: .utf8)) ?? ""
        for d in text.split(whereSeparator: \.isWhitespace).map(String.init) where starter.contains(d) && !out.contains(d) {
            out.append(d)
        }
    }
    return out.sorted()
}

/// Bundled skills `name` loads, from its optional REQUIRES file (names separated by whitespace),
/// followed transitively. Only bundled names count, so a stray word can't point at a path.
public func skillNeeds(_ name: String, starterDir: String) -> [String] {
    let bundled = Set(bundledSkills(starterDir))
    var out: [String] = [], todo = [name]
    while let n = todo.popLast() {
        let text = (try? String(contentsOfFile: starterDir + "/skills/" + n + "/REQUIRES", encoding: .utf8)) ?? ""
        for d in text.split(whereSeparator: \.isWhitespace).map(String.init)
        where bundled.contains(d) && d != name && !out.contains(d) { out.append(d); todo.append(d) }
    }
    return out
}

// MARK: Idle watch

/// `boss idle-watch`: reports a tile once per idle stretch longer than `after` seconds.
public struct IdleWatch {
    var since: [String: Date] = [:]
    var told: Set<String> = []
    let after: TimeInterval

    public init(after: TimeInterval = 120) { self.after = after }

    /// `tiles`: name and state label ("IDLE", ...). Returns the names to report now.
    public mutating func update(_ tiles: [(name: String, state: String)], now: Date) -> [String] {
        var out: [String] = []
        let names = Set(tiles.map(\.name))
        since = since.filter { names.contains($0.key) }
        told = told.filter { names.contains($0) }
        for t in tiles {
            guard t.state == "IDLE" else { since[t.name] = nil; told.remove(t.name); continue }
            let start = since[t.name] ?? now
            since[t.name] = start
            if now.timeIntervalSince(start) >= after, !told.contains(t.name) {
                told.insert(t.name)
                out.append(t.name)
            }
        }
        return out
    }
}

// MARK: Auto-recover

public enum RecoverAction: Equatable, Sendable { case nudge, restart, tellManager }

/// The nudge typed into a stuck team; its own prompt hook must not reset the ladder.
public let nudgePrefix = "[BOSS] NUDGE:"

/// How every AUTO-RECOVER line to mgr starts; the carry filter (Store.autoRecoverLines) matches on it.
public func autoRecoverPrefix(_ team: String) -> String { "[BOSS] AUTO-RECOVER: team \(team) " }

/// Lines to mgr that nothing sends again: an untyped one is carried to the next manager
/// (relaunch, or quit -> same-day resume). Not NUDGE, AFK ON, START/FINISH DAY: re-sent or stale.
public let oneShotPrefixes = ["[BOSS] RUN RESULT ", "[BOSS] RUN CANCELLED ", "[BOSS] ANSWER ", "[BOSS] REVIEW COMMENT ",
                              "[BOSS] RESUME task ", "[BOSS] START task ", "[BOSS] STARTER task "]

public func isOneShot(_ line: String) -> Bool {
    oneShotPrefixes.contains { line.hasPrefix($0) } || (line.hasPrefix("[BOSS] Q") && line.contains(" closed: "))
}

/// Unsticks a team that sits idle while its task is still open and nothing waits on Alex.
/// Ladder per team: idle `idleAfter` -> one nudge. No hook within `answerWithin` -> restart
/// (once per team and task per run). Answered but idle `idleAfter` again -> tell mgr once.
/// A prompt that is not our nudge (mgr, Alex) starts the ladder over.
public struct AutoRecover {
    struct Track { var idleSince: Date?; var nudgedAt: Date?; var answered = false; var told = false }
    var track: [String: Track] = [:]
    var restarted: Set<String> = []
    let idleAfter: TimeInterval
    public let answerWithin: TimeInterval

    public init(idleAfter: TimeInterval = 600, answerWithin: TimeInterval = 300) {
        precondition(idleAfter > 0 && answerWithin > 0)
        self.idleAfter = idleAfter; self.answerWithin = answerWithin
    }

    /// Every hook from a team tile. `prompt`: the text of a UserPromptSubmit, else nil.
    public mutating func hook(_ name: String, prompt: String?) {
        if let prompt, !prompt.hasPrefix(nudgePrefix) { track[name] = nil; return }
        // Any hook proves it is alive: the idle clock starts again (a fast reply can fit between two ticks).
        track[name]?.idleSince = nil
        if track[name]?.nudgedAt != nil { track[name]?.answered = true }
    }

    /// While recovery is off (FINISH, closed day, no manager): forget the clocks, so nothing
    /// fires on stale times when it comes back. Restarts already done stay counted.
    public mutating func pause() { track = [:] }

    /// `eligible`: an idle team whose task is [/] and that waits on nobody (see Store.checkRecover).
    public mutating func update(_ tiles: [(name: String, task: String, eligible: Bool)], now: Date) -> [(name: String, action: RecoverAction)] {
        let names = Set(tiles.map(\.name))
        track = track.filter { names.contains($0.key) }
        var out: [(name: String, action: RecoverAction)] = []
        for t in tiles {
            var k = track[t.name] ?? Track()
            defer { track[t.name] = k }
            guard t.eligible else { k.idleSince = nil; continue }
            let since = k.idleSince ?? now
            k.idleSince = since
            let idle = now.timeIntervalSince(since)
            guard let nudged = k.nudgedAt else {
                if idle >= idleAfter { k.nudgedAt = now; out.append((t.name, .nudge)) }
                continue
            }
            if k.told { continue }
            if k.answered {
                if idle >= idleAfter { k.told = true; out.append((t.name, .tellManager)) }
            } else if idle >= answerWithin, now.timeIntervalSince(nudged) >= answerWithin {
                // ponytail: one restart per team and task per app run; after that only mgr hears.
                if restarted.insert(t.name + "\n" + t.task).inserted { k = Track(); out.append((t.name, .restart)) }
                else { k.told = true; out.append((t.name, .tellManager)) }
            }
        }
        return out
    }
}

/// A team mid-turn (spinner) that may be hung: no hook for `after`, and its transcript unwritten
/// for `after`, or for 6x that while a tool call is open (long builds, test runs, waits).
/// True only makes it eligible: the ladder nudges first.
public func isHungMidTurn(hookAge: TimeInterval, transcriptAge: TimeInterval, toolOpen: Bool, after: TimeInterval) -> Bool {
    hookAge >= after && transcriptAge >= (toolOpen ? after * 6 : after)
}

/// A transcript tail (JSONL): is a tool_use still without its tool_result, and when was the
/// last conversation line (user, assistant, progress) written. Bookkeeping lines (queue-operation,
/// api-request, cost-state...) do not count: a queued nudge or an API retry is not an answer.
/// Lines that do not parse (the cut first line) are skipped. `orphaned`: the last conversation
/// line is Claude Code's note that a background agent or shell "didn't finish before the previous
/// session ended" (written on resume; it starts no turn and fires no hook).
// ponytail: a tool_use older than the tail reads as closed; the hang limit then is the short one.
public func scanTranscriptTail(_ tail: String) -> (toolOpen: Bool, lastActivity: Date?, orphaned: Bool) {
    var open = Set<String>()
    var last: Date?
    var orphaned = false
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    for line in tail.split(separator: "\n") {
        guard let o = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              ["user", "assistant", "progress"].contains(o["type"] as? String ?? "") else { continue }
        if let t = (o["timestamp"] as? String).flatMap(iso.date(from:)) { last = max(last ?? t, t) }
        let content = (o["message"] as? [String: Any])?["content"]
        // Only CC's own notification, not a prompt (a nudge, mgr) that quotes the phrase.
        orphaned = (content as? String).map { $0.hasPrefix("<task-notification>") && $0.contains(orphanedJobPhrase) } ?? false
        for c in content as? [[String: Any]] ?? [] {
            if c["type"] as? String == "tool_use", let id = c["id"] as? String { open.insert(id) }
            if c["type"] as? String == "tool_result", let id = c["tool_use_id"] as? String { open.remove(id) }
        }
    }
    return (!open.isEmpty, last, orphaned)
}

/// Claude Code's task-notification summary for a background job that died with its session.
public let orphanedJobPhrase = "didn't finish before the previous session ended"
