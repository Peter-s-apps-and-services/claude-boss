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

/// SHA-256 over every regular file's relative path and bytes, sorted. Dot files and
/// __pycache__ are skipped: the marker, caches and secrets are not the skill.
public func skillChecksum(_ dir: String) -> String {
    let fm = FileManager.default
    let base = URL(fileURLWithPath: dir).standardizedFileURL.path
    var files: [String] = []
    if let e = fm.enumerator(atPath: base) {
        while let rel = e.nextObject() as? String {
            let parts = rel.split(separator: "/")
            if parts.contains(where: { $0.hasPrefix(".") || $0 == "__pycache__" }) { continue }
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
    switch state {
    case .installed: return "\(name): already installed (\(skillVersion(src)))"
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
    return "\(name): \(state == .notInstalled ? "installed" : "updated") (\(version)) at \(dst)"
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
