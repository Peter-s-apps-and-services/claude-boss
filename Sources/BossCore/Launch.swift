import Foundation

public enum Role: String, Codable, Sendable { case manager, team }

/// Everything needed to (re)launch one claude session. Persisted so a crash or
/// a closed laptop never loses which session lived in which folder.
public struct LaunchSpec: Codable, Equatable, Sendable {
    public var name: String
    public var dir: String
    public var sessionID: String
    public var task: String
    public var model: String?
    public var role: Role
    /// The first prompt, kept so a session that never got past startup (no transcript
    /// to resume) can be relaunched fresh with the same brief.
    public var prompt: String?

    /// Keys a newer app saved on this spec: written back unchanged (see SavedState.extra).
    public var extra: [String: JSONValue] = [:]

    public init(name: String, dir: String, sessionID: String, task: String, model: String?, role: Role) {
        self.name = name; self.dir = dir; self.sessionID = sessionID
        self.task = task; self.model = model; self.role = role
    }

    private enum CodingKeys: String, CodingKey, CaseIterable { case name, dir, sessionID, task, model, role, prompt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        dir = try c.decode(String.self, forKey: .dir)
        sessionID = try c.decode(String.self, forKey: .sessionID)
        task = try c.decode(String.self, forKey: .task)
        model = try c.decodeIfPresent(String.self, forKey: .model)
        role = try c.decode(Role.self, forKey: .role)
        prompt = try c.decodeIfPresent(String.self, forKey: .prompt)
        let known = Set(CodingKeys.allCases.map(\.rawValue))
        extra = try [String: JSONValue](from: decoder).filter { !known.contains($0.key) }
    }

    public func encode(to encoder: Encoder) throws {
        var x = encoder.container(keyedBy: AnyKey.self)
        for (k, v) in extra { try x.encode(v, forKey: AnyKey(k)) }
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(dir, forKey: .dir)
        try c.encode(sessionID, forKey: .sessionID)
        try c.encode(task, forKey: .task)
        try c.encodeIfPresent(model, forKey: .model)
        try c.encode(role, forKey: .role)
        try c.encodeIfPresent(prompt, forKey: .prompt)
    }

    /// Safe to relaunch from a saved file: Session and claudeArgs trap on anything else,
    /// and a hand-edited or old state.json must never crash every launch.
    public var isRestorable: Bool { !name.isEmpty && dir.hasPrefix("/") && !sessionID.isEmpty }
}

/// Claude Code's folder-trust dialog, from its OSC 7501 Program Status report (SwiftTerm answers the
/// "7501;?" probe, so Claude Code reports while a dialog blocks it). The trust dialog sends exactly
/// state=blocked, msg "trust this folder"; tool prompts send other messages ("approve Bash: ...").
/// Width-proof: no screen text is read. `records`: (state, message) of each current record.
public func isFolderTrustStatus(_ records: [(state: String, message: String?)]) -> Bool {
    records.contains { $0.state == "blocked" && $0.message == "trust this folder" }
}

/// Whether the folder-trust dialog is open. Once Claude Code reported it this launch (2.1.326+), its
/// OSC 7501 report alone (`blocked`); else, from 2 s after launch (2.1.326 reports within ~0.2 s),
/// the screen text (`screenMatch`, isTrustPrompt): 2.1.317-2.1.325 send no trust report.
public func trustDialogOpen(reported: Bool, blocked: Bool, startedAgo: TimeInterval, screenMatch: () -> Bool) -> Bool {
    if reported { return blocked }
    return startedAgo > 2 && screenMatch()
}

/// Fallback for Claude Code 2.1.317-2.1.325, which send no trust report (Store uses it only while
/// none came this launch). The folder-trust dialog Claude Code shows on first use of a folder. We look for
/// "No, exit" plus the Yes line or the dialog's "Quick safety check" heading, so an ordinary
/// screen that merely mentions trust never matches (nor the bypass-permissions warning, which
/// also offers "No, exit"). Whitespace is ignored: in a narrow tile Claude Code wraps the text
/// over lines, and at ~6 columns in a short tile (15 tiles, 1100pt window) it drops the Yes line.
/// `visible`: the live screen only. The dialog's footer "Esc to cancel" must be there: after the
/// dialog closes its text stays in the scrollback `screen` includes, and a 15-tile grid shows
/// only ~6 rows, too few to reach "No, exit".
public func isTrustPrompt(_ screen: String, visible: String? = nil) -> Bool {
    // Only the live dialog: the text after the previous footer, so trust text left in the history
    // never matches a later "Esc to cancel" dialog (an MCP approval before the first hook).
    if let visible, !showsDialog(visible) { return false }   // cheap: the live screen is a few rows
    let flat = screen.filter { !$0.isWhitespace }.components(separatedBy: "Esctocancel").suffix(2).joined()
    guard flat.contains("No,exit") else { return false }
    return flat.contains("Yes,Itrustthisfolder") || flat.contains("Quicksafetycheck")
}

/// Any Claude Code dialog (MCP approval...) is open: its footer "Esc to cancel" is on the live screen.
public func showsDialog(_ visible: String) -> Bool {
    visible.filter { !$0.isWhitespace }.contains("Esctocancel")
}

/// Keys that accept the trust dialog: arrow down from the default "No, exit" to "Yes, I trust",
/// then Return. Sent once per prompt: a second arrow down wraps back to "No, exit".
public let trustAnswerKeys = (down: "\u{1b}[B", confirm: "\r")

/// The keys that answer yes. A fresh prompt has the cursor on its default "No, exit". A red tile
/// (`awaiting`) may have had a human move it: read the `visible` cursor; nil when it cannot be read.
public func trustKeys(visible: String, awaiting: Bool) -> [String]? {
    guard awaiting else { return [trustAnswerKeys.down, trustAnswerKeys.confirm] }
    let flat = visible.filter { !$0.isWhitespace }
    if flat.range(of: #"❯(\d+\.)?Yes,"#, options: .regularExpression) != nil { return [trustAnswerKeys.confirm] }
    if flat.range(of: #"❯(\d+\.)?No,exit"#, options: .regularExpression) != nil { return [trustAnswerKeys.down, trustAnswerKeys.confirm] }
    return nil
}

/// After the one auto-answer, how long the prompt may stay on screen (a narrow tile can show it
/// stale) before the tile turns red for a human instead of the app sending more keys.
public let trustRetryWindow: TimeInterval = 15

/// What to do about the trust prompt on one stuck-check tick.
public enum TrustStep: Equatable, Sendable {
    case none
    /// Auto-trust is on: answer yes.
    case answer
    /// Auto-trust is off and the prompt just appeared: turn the tile red.
    case askUser
    /// The user answered it: back to starting, re-send the brief if it was dropped.
    case answered
}

/// `awaiting`: the tile is already red for this prompt. `answeredAgo`: seconds since this
/// session's one auto-answer (nil: not answered). Never a second answer: past the retry window
/// a prompt still on screen is the user's, as with auto-trust off.
public func trustStep(autoTrust: Bool, onScreen: Bool, awaiting: Bool, answeredAgo: TimeInterval? = nil) -> TrustStep {
    // A red tile whose prompt is gone was answered by a human (auto-trust may not have read its cursor).
    if autoTrust, answeredAgo == nil, !(awaiting && !onScreen) { return onScreen ? .answer : .none }
    if let ago = answeredAgo, ago < trustRetryWindow { return .none }
    if onScreen { return awaiting ? .none : .askUser }
    return awaiting ? .answered : .none
}

/// Team names become Claude Code session names, the address other sessions
/// message, so they must be short and shell/URL safe.
public func isValidTeamName(_ name: String, manager: String = defaultManagerName) -> Bool {
    precondition(!manager.isEmpty)
    guard (1...24).contains(name.count) else { return false }
    guard name != manager else { return false }   // reserved for the general manager
    return name.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-") }
}

/// The manager's title in claude.ai/code and the Claude app while REMOTE is on.
public let remoteSessionName = "Claude Boss mgr"

/// True when restarting a session loses nothing: its turn has ended and no dialog or
/// permission is on screen. REMOTE relaunches the manager, so it waits for this.
public func isQuietForRelaunch(_ state: TileState, pendingPermissions: Int, dialogOpen: Bool) -> Bool {
    precondition(pendingPermissions >= 0)
    guard pendingPermissions == 0 else { return false }
    guard !dialogOpen else { return false }
    switch state {
    case .idle, .asking: return true
    case .starting, .working, .needsYou, .exited: return false
    }
}

/// START replaces the manager: ask first only when that would cut off a reply in progress.
/// A red tile (waiting on the user) or an idle one is replaced without asking.
public func startNeedsConfirm(_ state: TileState, pendingPermissions: Int) -> Bool {
    precondition(pendingPermissions >= 0)
    return state == .working || pendingPermissions > 0
}

/// Arguments for `claude`. A fresh session gets a fixed UUID so hook events and
/// transcripts map back to the tile; a resumed one reuses it.
public func claudeArgs(_ spec: LaunchSpec, resume: Bool, settingsPath: String,
                       systemPrompt: String, initialPrompt: String?,
                       remoteControl: Bool = false, remoteName: String = remoteSessionName,
                       permissionMode: PermissionMode = .auto, pluginDir: String? = nil) -> [String] {
    precondition(!spec.sessionID.isEmpty && spec.dir.hasPrefix("/"))
    precondition(settingsPath.hasPrefix("/"))
    // --name on resume too: an imported session must take its team name, the address
    // mgr and other teams message. For our own sessions it is the same name again.
    var args: [String] = resume ? ["--resume", spec.sessionID] : ["--session-id", spec.sessionID]
    args += ["--name", spec.name]
    // Remote Control is for the manager only: Alex drives everything through it from his
    // phone, and team tiles must never be reachable from outside. The name is always given
    // because the flag's value is optional: bare, it would swallow the trailing prompt.
    if remoteControl {
        if spec.role == .manager { args += ["--remote-control", remoteName] }
    }
    args += ["--settings", settingsPath, "--permission-mode", permissionMode.rawValue,
             "--append-system-prompt", systemPrompt]
    // The bundled boss plugin (boss:plan, ...): session-only, so the user's normal Claude never sees it.
    if let p = pluginDir, p.hasPrefix("/") { args += ["--plugin-dir", p] }
    if let model = spec.model, !model.isEmpty { args += ["--model", model] }
    if let p = initialPrompt, !p.isEmpty { args.append(p) }
    assert(args.contains("--settings"))
    assert(spec.role == .manager || !args.contains("--remote-control"))
    return args
}

/// A test instance's sessions run with the real $HOME and the user's claude.ai login: deny the real
/// automation folder (email-watch queue, idle-watch, Slack token) and every claude.ai connector, so a test
/// manager can never read the real mail queue or RSVP, label, archive or post. Deny holds in auto mode.
/// ponytail: Bash rules match command text; `cd ~/.claude && cat automation/...` or a script slips past. The prompt also forbids it.
public let testSessionDeny = [
    "Read(~/.claude/automation/**)", "Edit(~/.claude/automation/**)", "Bash(*.claude/automation*)",
    "mcp__claude_ai_*", "mcp__claude_ai_Gmail", "mcp__claude_ai_Google_Calendar", "mcp__claude_ai_Google_Drive",
    "mcp__claude_ai_Slack", "mcp__claude_ai_Atlassian_Rovo",
]

/// The settings layered onto every session via --settings (the user's own
/// ~/.claude/settings.json is untouched and still applies).
public func sessionSettingsJSON(port: UInt16, statusLineCommand: String,
                                claudeMdExcludes: [String] = [], deny: [String] = [],
                                skillsOff: [String] = [], additionalDirectories: [String] = []) -> Data {
    precondition(port > 0)
    func hook(_ timeout: Int) -> JSONValue {
        .array([.object(["hooks": .array([.object([
            "type": .string("http"),
            "url": .string("http://127.0.0.1:\(port)/hook"),
            "timeout": .number(Double(timeout)),
            "headers": .object(["X-Boss-Token": .string("$BOSS_TOKEN"), "X-Boss-Session": .string("$BOSS_SESSION")]),
            "allowedEnvVars": .array([.string("BOSS_TOKEN"), .string("BOSS_SESSION")]),
        ])])])])
    }
    var settings: JSONValue = .object([
        // Teams must accept messages from mgr and each other without a dialog.
        "crossSessionInbound": .string("accept"),
        // "light-ansi" draws every color, the user-message box included, from the 16 ANSI
        // slots, so the app's palette (COLORS sheet) controls all of it, live; slots are
        // assigned by role, so the Dark palette needs no theme switch. Set per session so
        // Alex's own terminals keep his global theme.
        "theme": .string(claudeCodeTheme),
        "statusLine": .object(["type": .string("command"), "command": .string(statusLineCommand)]),
        "hooks": .object([
            "UserPromptSubmit": hook(5),
            // Any tool activity proves no dialog is blocking: clears red after Alex
            // answered in the terminal, and keeps an interrupted turn from looking stuck.
            "PostToolUse": hook(5),
            "Stop": hook(5),
            "Notification": hook(5),
            "SessionEnd": hook(5),
            // Live subagent count per tile (background agents outlive their tool call).
            "SubagentStart": hook(5),
            "SubagentStop": hook(5),
            // Held open until Alex clicks. A day is the most we wait; on timeout
            // Claude Code falls back to its normal terminal prompt.
            "PermissionRequest": hook(86_400),
        ]),
    ])
    if !claudeMdExcludes.isEmpty, case .object(var o) = settings {
        o["claudeMdExcludes"] = .array(claudeMdExcludes.map { .string($0) })
        settings = .object(o)
    }
    // Hides these personal skills in Boss sessions only; merges with the user's own skillOverrides.
    if !skillsOff.isEmpty, case .object(var o) = settings {
        o["skillOverrides"] = .object(Dictionary(uniqueKeysWithValues: skillsOff.map { ($0, JSONValue.string("off")) }))
        settings = .object(o)
    }
    if !deny.isEmpty || !additionalDirectories.isEmpty, case .object(var o) = settings {
        var perms: [String: JSONValue] = [:]
        if !deny.isEmpty { perms["deny"] = .array(deny.map { .string($0) }) }
        if !additionalDirectories.isEmpty { perms["additionalDirectories"] = .array(additionalDirectories.map { .string($0) }) }
        o["permissions"] = .object(perms)
        settings = .object(o)
    }
    let data = try! JSONEncoder().encode(settings)   // static tree, cannot fail
    assert(data.count > 100)
    return data
}

/// The shell lines in boss-statusline that hand the status JSON (in `$input`) to the user's
/// own status line: `statusLine.command` from their settings.json, else the old fixed
/// `<claudeHome>/statusline.sh`. Never Claude Boss's own command (it would call itself).
public func ownStatusLineShell(settingsJSON: Data?, claudeHome: String) -> String {
    if let data = settingsJSON, let v = try? JSONDecoder().decode(JSONValue.self, from: data),
       case .string(let raw)? = v["statusLine"]?["command"] {
        let cmd = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cmd.isEmpty && !cmd.contains("boss-statusline") {
            let quoted = "'" + cmd.replacingOccurrences(of: "'", with: "'\\''") + "'"
            return "printf '%s' \"$input\" | sh -c \(quoted)"
        }
    }
    return "own=\"\(claudeHome)/statusline.sh\"\nif [ -x \"$own\" ]; then printf '%s' \"$input\" | \"$own\"; fi"
}

/// argv for running claude inside the user's login + interactive zsh, so PATH,
/// direnv and everything in .zshrc match a normal terminal.
public func shellWrapped(_ claudeArgs: [String], edition: Edition = .work) -> (exe: String, args: [String]) {
    // Set again after .zshrc ran: nothing in the shell may switch accounts (see Edition.shellAccountLine).
    let script = edition.shellAccountLine + "; export PATH=\"$BOSS_BIN:$PATH\"; exec claude \"$@\""
    return ("/bin/zsh", ["-lic", script, "zsh"] + claudeArgs)
}

/// True when `path` is inside one of the user's blocked folders (UserConfig.blockedDirs).
/// Compared on the canonical path, case-insensitively (APFS is case-insensitive), so `..`,
/// `//`, symlinks or different casing cannot sneak a session in.
public func isForbiddenDir(_ path: String, blocked: [String]) -> Bool {
    let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardized.path.lowercased()
    return blocked.contains { dir in
        // A hand-edited relative entry fails closed: it blocks everything rather than crash.
        guard dir.hasPrefix("/") else { return true }
        let forbidden = URL(fileURLWithPath: dir).resolvingSymlinksInPath().standardized.path.lowercased()
        return resolved == forbidden || resolved.hasPrefix(forbidden + "/")
    }
}

/// Why this binary must not start as the app, or nil. A CLI call that lost its `cli`
/// argument carries the session's BOSS_PORT / BOSS_TOKEN; a dev build (.build/) without
/// a scratch vault and home would read and rewrite the real Application Support files
/// (hooks port, status line token), breaking the running app's tiles.
/// A test instance (BOSS_VAULT) under a shipping bundle id would share that app's UserDefaults
/// (palette, window frame, widths: CFFIXED_USER_HOME does not move them) and receive quits sent to it.
public let shippingBundleIDs: Set<String> = ["com.peterv.claudeboss", "com.peterv.claudeboss.home"]

/// The test-only drive actions (ClaudeBoss/TestDrive.swift) run only in a test instance (BOSS_VAULT),
/// and a test instance never runs under a shipping id (see appLaunchRefusal), so Alex's app never has them.
public func testDriveEnabled(env: [String: String], bundleID: String?) -> Bool {
    env["BOSS_VAULT"] != nil && !shippingBundleIDs.contains(bundleID ?? "")
}

/// A test instance's UPDATE repo (a scratch clone): only with a fake home as well, since install.sh
/// installs into that home (INSTALL_DIR) and never into /Applications or the real defaults then.
public func testUpdateRepo(env: [String: String]) -> String? {
    env["BOSS_VAULT"] != nil && env["CFFIXED_USER_HOME"] != nil ? env["BOSS_TEST_UPDATE_REPO"] : nil
}

public func appLaunchRefusal(env: [String: String], executable: String, bundleID: String? = nil) -> String? {
    if env["BOSS_PORT"] != nil || env["BOSS_TOKEN"] != nil {
        return "refusing to start the app: BOSS_PORT/BOSS_TOKEN are set, so this looks like a boss CLI call. Use `ClaudeBoss cli <command>`."
    }
    if executable.contains("/.build/"), env["BOSS_VAULT"] == nil || env["CFFIXED_USER_HOME"] == nil {
        return "refusing to start a dev build (.build/) without BOSS_VAULT and CFFIXED_USER_HOME: it would overwrite the real app's settings. See README, Developing."
    }
    if env["BOSS_VAULT"] != nil, let id = bundleID, shippingBundleIDs.contains(id) {
        return "refusing to start a test instance (BOSS_VAULT) as \(id): it would share the real app's settings. Start test instances with scripts/test-instance.sh, which gives the copy its own bundle id."
    }
    return nil
}
