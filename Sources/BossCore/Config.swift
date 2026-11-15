import Foundation

/// Who uses this copy of Claude Boss and where their files live. Saved as
/// `config.json` in the app's Application Support folder; written by the setup sheet.
public struct UserConfig: Codable, Equatable, Sendable {
    /// What prompts call the user ("waiting on <name>").
    public var name = ""
    /// Holds Tasks.md, Rules.md and Logs/. Any folder; an Obsidian vault is optional.
    public var workspace = ""
    /// Where the manager runs and looks for projects.
    public var projectsDir = ""
    /// Root for `[[links]]` and `Projects/*.md` hub notes; nil means the workspace.
    public var notesRoot: String?
    /// Folders no team may be spawned in.
    public var blockedDirs: [String] = []
    /// Q35: APPROVE ALL on a tile switches itself off after this many minutes.
    public var approveAllMinutes = 60
    /// Answer Claude Code's "trust this folder?" prompt for every team folder. Opt-in in setup.
    public var autoTrust = false
    /// Show GCLOUD AUTH and check gcloud credentials every 10 min. Opt-in in setup.
    public var gcloud = false
    /// Nudge, then restart, a team stuck on an open task (Store.checkRecover). On by default.
    public var autoRecover = true
    /// Global skills hidden inside Boss sessions only (skillOverrides "off"); the user's normal sessions keep them.
    public var hiddenSkills: [String] = []
    /// Keys this version does not know: SETTINGS writes them back unchanged.
    public var extra: [String: JSONValue] = [:]

    public init(name: String = "", workspace: String = "", projectsDir: String = "",
                notesRoot: String? = nil, blockedDirs: [String] = [], autoTrust: Bool = false, gcloud: Bool = false, autoRecover: Bool = true,
                approveAllMinutes: Int = 60, hiddenSkills: [String] = [],
                extra: [String: JSONValue] = [:]) {
        self.name = name
        self.workspace = workspace
        self.projectsDir = projectsDir
        self.notesRoot = notesRoot
        self.blockedDirs = blockedDirs
        self.autoTrust = autoTrust
        self.gcloud = gcloud
        self.autoRecover = autoRecover
        self.approveAllMinutes = approveAllMinutes
        self.hiddenSkills = hiddenSkills
        self.extra = extra
    }

    private enum CodingKeys: String, CodingKey, CaseIterable { case name, workspace, projectsDir, notesRoot, blockedDirs, autoTrust, gcloud, autoRecover, approveAllMinutes, hiddenSkills }

    /// Every field optional on read, like SavedState: a partial file still prefills the sheet.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        workspace = try c.decodeIfPresent(String.self, forKey: .workspace) ?? ""
        projectsDir = try c.decodeIfPresent(String.self, forKey: .projectsDir) ?? ""
        notesRoot = try c.decodeIfPresent(String.self, forKey: .notesRoot)
        blockedDirs = try c.decodeIfPresent([String].self, forKey: .blockedDirs) ?? []
        // Hand-edited: anything but a positive whole number means the default.
        approveAllMinutes = (try? c.decodeIfPresent(Int.self, forKey: .approveAllMinutes)).flatMap { $0 } ?? 60
        if !(1...1440).contains(approveAllMinutes) { approveAllMinutes = 60 }   // never a reason to re-run setup
        // A config saved before these were opt-in had both on: keep that behavior.
        autoTrust = try c.decodeIfPresent(Bool.self, forKey: .autoTrust) ?? true
        gcloud = try c.decodeIfPresent(Bool.self, forKey: .gcloud) ?? true
        autoRecover = try c.decodeIfPresent(Bool.self, forKey: .autoRecover) ?? true
        hiddenSkills = (try? c.decodeIfPresent([String].self, forKey: .hiddenSkills)).flatMap { $0 } ?? []
        let known = Set(CodingKeys.allCases.map(\.rawValue))
        extra = try [String: JSONValue](from: decoder).filter { !known.contains($0.key) }
    }

    public func encode(to encoder: Encoder) throws {
        var x = encoder.container(keyedBy: AnyKey.self)
        for (k, v) in extra { try x.encode(v, forKey: AnyKey(k)) }
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(workspace, forKey: .workspace)
        try c.encode(projectsDir, forKey: .projectsDir)
        try c.encodeIfPresent(notesRoot, forKey: .notesRoot)
        try c.encode(blockedDirs, forKey: .blockedDirs)
        try c.encode(approveAllMinutes, forKey: .approveAllMinutes)
        try c.encode(autoTrust, forKey: .autoTrust)
        try c.encode(gcloud, forKey: .gcloud)
        try c.encode(autoRecover, forKey: .autoRecover)
        if !hiddenSkills.isEmpty { try c.encode(hiddenSkills, forKey: .hiddenSkills) }
    }

    /// Trimmed, `~` expanded and standardized against `home`.
    public func normalized(home: String) -> UserConfig {
        UserConfig(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                   workspace: expandPath(workspace, home: home),
                   projectsDir: expandPath(projectsDir, home: home),
                   notesRoot: notesRoot.map { expandPath($0, home: home) },
                   blockedDirs: blockedDirs.compactMap { d in
                       // Empty entries mean nothing; a relative one is read as under home (README: hand-edited).
                       let p = expandPath(d, home: home)
                       return p.isEmpty ? nil : p.hasPrefix("/") ? p : expandPath(home + "/" + p, home: home)
                   },
                   autoTrust: autoTrust, gcloud: gcloud, autoRecover: autoRecover,
                   approveAllMinutes: approveAllMinutes,
                   hiddenSkills: parseSkillNames(hiddenSkills.joined(separator: " ")),
                   extra: extra)
    }

    /// Why this config cannot be used, or nil when it can. Call on a normalized config.
    /// The workspace may be missing (setup creates it); the projects folder must exist.
    public func problem(isDir: (String) -> Bool) -> String? {
        if name.isEmpty { return String(localized: "Enter your name.") }
        if name.contains(where: \.isNewline) || name.count > 40 { return String(localized: "Keep the name to one short line.") }
        if !workspace.hasPrefix("/") { return String(localized: "The workspace folder must be a full path (/… or ~/…).") }
        if !projectsDir.hasPrefix("/") { return String(localized: "The projects folder must be a full path (/… or ~/…).") }
        if !isDir(projectsDir) { return String(localized: "The projects folder does not exist: \(projectsDir)") }
        if let n = notesRoot, !n.hasPrefix("/") { return String(localized: "notesRoot must be a full path.") }
        if !(1...1440).contains(approveAllMinutes) { return String(localized: "APPROVE ALL minutes must be a whole number from 1 to 1440.") }
        return nil
    }
}

/// `~` and `~/x` become absolute under `home`; then `..` and `//` are folded.
/// Relative paths stay relative so `problem` can reject them.
public func expandPath(_ raw: String, home: String) -> String {
    precondition(home.hasPrefix("/"))
    var p = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if p == "~" { p = home } else if p.hasPrefix("~/") { p = home + p.dropFirst(1) }
    guard p.hasPrefix("/") else { return p }
    return (p as NSString).standardizingPath
}

/// Parses config.json. nil when missing or not JSON; a partial file decodes with blanks.
public func decodeConfig(_ data: Data?) -> UserConfig? {
    guard let data else { return nil }
    return try? JSONDecoder().decode(UserConfig.self, from: data)
}

public func encodeConfig(_ c: UserConfig) -> Data {
    let e = JSONEncoder()
    e.outputFormatting = [.prettyPrinted, .sortedKeys]
    // ponytail: encoding plain strings cannot fail.
    return try! e.encode(c)
}

/// What the setup sheet suggests on a fresh install.
public func defaultConfig(home: String, fullName: String, isDir: (String) -> Bool) -> UserConfig {
    let first = fullName.split(separator: " ").first.map(String.init) ?? ""
    let projects = [home + "/Developer", home + "/Projects"].first(where: isDir) ?? home
    return UserConfig(name: first, workspace: home + "/Documents/Claude Boss", projectsDir: projects)
}

/// Personal standing rules typed in setup, appended to the starter Rules.md.
public func starterRules(name: String, personal: String) -> String {
    var s = """
    # Claude Boss — Rules

    Standing rules the manager reads every morning and passes to every team.

    - Never push, deploy or message other people without an explicit go.
    - Prefer existing projects; never create junk projects.
    - Before working in a git repo, fetch and fast-forward (`git pull --ff-only`). If it has uncommitted changes or has diverged, report that to the manager; never stash, rebase or reset.
    - Make the smallest change that works: no refactors, renames, extra features or "while I'm here" cleanups. Bigger ideas go to the manager as a proposal.
    - Never delete or overwrite files without asking first.
    - "For \(name) to review" lists only what \(name) must look at or decide, and points to the real deliverable (the HTML, PDF or document itself), not a screenshot of it, unless it cannot be opened directly.
    - Don't open files or browser tabs for \(name) automatically; put deliverables in the review list.
    - Teams run /log (or write their log) before stopping; the manager stops a tile only after the team confirms it logged.
    - Before a pull request to someone else's repository, a fresh reviewer agent reviews the diff without the author's reasoning, and every finding is fixed or answered.
    - When \(name) must choose, give each option as its own answer card with a one-line explanation (the manager uses `boss ask --options`; teams send the manager one option per line), never A) B) C) packed into one paragraph.
    - Before writing new code or a script, state the language and a one-line reason (match the repo; nothing to install for small helpers). The manager rejects plans without it.
    - Before building a report, PDF or ticket, confirm with the manager which findings or items go in, instead of guessing.
    - When moving a feature between services or files, delete the orphaned helpers, routes and types in the old place right away.

    """
    let extra = personal.split(whereSeparator: \.isNewline)
        .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    for line in extra { s += line.hasPrefix("-") ? line + "\n" : "- " + line + "\n" }
    return s
}

/// `starter`: optional starter-kit task lines (setup checkbox), appended under the legend.
public func starterTasks(name: String, starter: [String] = []) -> String {
    precondition(!name.isEmpty)
    let extra = starter.isEmpty ? "" : starter.joined(separator: "\n") + "\n"
    return """
    # Claude Boss — Tasks

    Top = highest priority. One task per line:
    `- [s] Title | team-name | /absolute/project/dir`
    s: space = todo, / = running, ? = waiting on \(name), x = done, - = cancelled.
    The manager keeps this current. Add tasks here or tell the manager.

    """ + extra
}

/// Skill names from free text (spaces, commas or new lines), deduplicated in order.
/// Only plain names: a slash or a leading dot could never name a skill folder, and a colon is a plugin's
/// skill (boss:plan): hiding Boss's own would break every team prompt.
public func parseSkillNames(_ text: String) -> [String] {
    var out: [String] = []
    for w in text.split(whereSeparator: { $0.isWhitespace || $0 == "," }).map(String.init)
    where !w.contains("/") && !w.contains(":") && !w.hasPrefix(".") && !out.contains(w) { out.append(w) }
    return out
}
