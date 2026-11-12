import Foundation

// Preflight (Q1, Q2, Q12, Q13, Q14, Q32): what this Mac's `claude` can do, checked before
// START, so a missing install, a logged-out account or a plan without a feature shows a
// clear line instead of a crashed tile.

/// `claude auth status` (JSON by default). Exits 1 when logged out, still with valid JSON.
/// Email and org are deliberately not decoded: never logged or persisted.
public struct ClaudeAuth: Decodable, Equatable, Sendable {
    public var loggedIn: Bool
    /// "claude.ai", "api_key", "none" (Claude Code 2.1.318).
    public var authMethod: String?
    /// "firstParty", or a cloud provider (Bedrock, Vertex): billed per token like an API key.
    public var apiProvider: String?
    /// "pro", "max", "team", "enterprise" for claude.ai logins.
    public var subscriptionType: String?

    public init(loggedIn: Bool, authMethod: String?, apiProvider: String? = "firstParty", subscriptionType: String? = nil) {
        self.loggedIn = loggedIn; self.authMethod = authMethod
        self.apiProvider = apiProvider; self.subscriptionType = subscriptionType
    }

    /// Spend is real money per token, and no plan limits are reported.
    public var billedPerToken: Bool { authMethod != "claude.ai" || (apiProvider ?? "firstParty") != "firstParty" }
}

/// The lowest version Boss is verified against (ExitCauseTests' strings, flags, hooks, SendMessage).
/// ponytail: the version we test on, not a researched minimum; lower it once an older one is checked.
public let minClaudeVersion = [2, 1, 317]

/// "2.1.318 (Claude Code)" -> [2, 1, 318].
public func parseClaudeVersion(_ output: String) -> [Int]? {
    guard let word = output.split(whereSeparator: \.isWhitespace).first(where: { $0.first?.isNumber == true }) else { return nil }
    let parts = word.split(separator: ".").map { Int($0.prefix { $0.isNumber }) }
    guard parts.count >= 2, !parts.contains(nil) else { return nil }
    return parts.compactMap { $0 }
}

/// What org or user settings switch off. Only "known off": server-side policy never shows in a file.
public struct PolicyFlags: Equatable, Sendable {
    public var autoModeDisabled = false
    public var remoteDisabled = false
    /// Why the app's hooks cannot fire, or nil.
    public var hooksBlocked: String?
    public init(autoModeDisabled: Bool = false, remoteDisabled: Bool = false, hooksBlocked: String? = nil) {
        self.autoModeDisabled = autoModeDisabled; self.remoteDisabled = remoteDisabled; self.hooksBlocked = hooksBlocked
    }
}

/// Reads the managed (org) and user settings.json for the keys that break Boss.
/// Key names are from the Claude Code 2.1.318 binary.
public func policyFlags(managed: Data?, user: Data?) -> PolicyFlags {
    func obj(_ d: Data?) -> [String: JSONValue] {
        guard let d, case .object(let o)? = try? JSONDecoder().decode(JSONValue.self, from: d) else { return [:] }
        return o
    }
    func isOn(_ v: JSONValue?) -> Bool {
        switch v {
        case .bool(true)?: return true
        case .string(let s)?: return s == "disable" || s == "true"
        default: return false
        }
    }
    let m = obj(managed), u = obj(user)
    var f = PolicyFlags()
    for s in [m, u] {
        var perms: [String: JSONValue] = [:]
        if case .object(let p)? = s["permissions"] { perms = p }
        if isOn(s["disableAutoMode"]) || isOn(perms["disableAutoMode"]) { f.autoModeDisabled = true }
        if isOn(s["disableRemoteControl"]) { f.remoteDisabled = true }
        if isOn(s["disableAllHooks"]) { f.hooksBlocked = "hooks are turned off (disableAllHooks)" }
    }
    if isOn(m["allowManagedHooksOnly"]) { f.hooksBlocked = "your organization allows only its own hooks (allowManagedHooksOnly)" }
    if case .array(let urls)? = m["allowedHttpHookUrls"],
       !urls.contains(where: { if case .string(let s) = $0 { return s.contains("127.0.0.1") || s == "*" } else { return false } }) {
        f.hooksBlocked = "your organization's allowedHttpHookUrls does not include http://127.0.0.1"
    }
    return f
}

public enum CheckLevel: String, Sendable { case ok, warn, fail }

public struct PreflightCheck: Equatable, Sendable, Identifiable {
    public var title: String
    public var level: CheckLevel
    public var detail: String
    public var id: String { title }
}

public struct Preflight: Equatable, Sendable {
    public var checks: [PreflightCheck] = []
    public var auth: ClaudeAuth?
    public var policy = PolicyFlags()
    public var claudeFound = false
    /// START stays disabled: claude missing or not logged in.
    public var blocking: Bool { checks.contains { $0.level == .fail } }
    /// Spawn and import refuse while this is set (START ANYWAY does not lift it).
    public var claudeTooOld: String? {
        checks.first { $0.title == "Claude Code" && $0.level == .fail && claudeFound }.map { "Claude Code " + $0.detail }
    }
    public var loggedOut: Bool { claudeFound && auth?.loggedIn != true }
    /// Why REMOTE cannot work, or nil (it may still be refused server-side: see managerExited).
    public var remoteUnavailable: String? {
        if policy.remoteDisabled { return "Remote Control is turned off by settings (disableRemoteControl)" }
        if let a = auth, a.billedPerToken { return "Remote Control needs a claude.ai login (this account uses an API key or cloud provider)" }
        return nil
    }
    /// Q32: spend notice instead of limit bars.
    public var billedPerToken: Bool { auth?.billedPerToken ?? false }
}

public let claudeInstallURL = "https://docs.anthropic.com/en/docs/claude-code/setup"

/// Turns the raw outputs into the checklist. `version`/`auth` are the commands' stdout, nil
/// when claude was not found.
public func evaluatePreflight(version: String?, auth authOutput: String?, policy: PolicyFlags) -> Preflight {
    var p = Preflight()
    p.policy = policy
    guard let version, let v = parseClaudeVersion(version) else {
        p.checks.append(.init(title: "Claude Code", level: .fail,
                              detail: "not found on your login shell's PATH. Install it (\(claudeInstallURL)), then RECHECK"))
        return p
    }
    p.claudeFound = true
    let vs = v.map(String.init).joined(separator: ".")
    let old = v.lexicographicallyPrecedes(minClaudeVersion)
    // Blocks: an older claude has no cross-session SendMessage, so teams can't reach the manager (Yoav, 2.1.220).
    p.checks.append(.init(title: "Claude Code", level: old ? .fail : .ok,
                          detail: old ? "\(vs) is older than \(minClaudeVersion.map(String.init).joined(separator: ".")), so teams can't message the manager: run `claude update` in a terminal, then RECHECK"
                                      : vs))
    let auth = authOutput.flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode(ClaudeAuth.self, from: $0) }
    p.auth = auth
    switch auth {
    case nil:
        p.checks.append(.init(title: "Login", level: .warn, detail: "could not read `claude auth status`"))
    case let a? where !a.loggedIn:
        p.checks.append(.init(title: "Login", level: .fail, detail: "not logged in: press LOG IN, finish in Terminal, then RECHECK"))
    case let a?:
        let plan = a.subscriptionType.map { " (\($0))" } ?? ""
        p.checks.append(.init(title: "Login", level: .ok,
                              detail: a.billedPerToken ? "API key or cloud provider: every token is billed as real money"
                                                       : "claude.ai\(plan)"))
    }
    p.checks.append(.init(title: "Auto mode", level: policy.autoModeDisabled ? .warn : .ok,
                          detail: policy.autoModeDisabled ? "turned off by settings: sessions use the default mode and ask before acting"
                                                          : "not blocked by local settings"))
    p.checks.append(.init(title: "Hooks", level: policy.hooksBlocked == nil ? .ok : .warn,
                          detail: policy.hooksBlocked.map { "\($0): tiles will not turn red or show permissions" }
                              ?? "not blocked by local settings"))
    p.checks.append(.init(title: "Remote Control", level: p.remoteUnavailable == nil ? .ok : .warn,
                          detail: p.remoteUnavailable.map { "\($0): REMOTE is off" } ?? "available to this login"))
    return p
}

private let preflightMarker = "@@BOSS-PREFLIGHT@@"

/// The shell script that prints both outputs. Run under the same login shell and account
/// line as sessions (see shellWrapped), so it checks the claude and account they will use.
public func preflightScript(edition: Edition = .work) -> String {
    edition.shellAccountLine + "; command -v claude >/dev/null 2>&1 || exit 0; claude --version 2>/dev/null; "
        + "echo '\(preflightMarker)'; claude auth status 2>/dev/null; exit 0"
}

/// Runs `exe args` (a shell running preflightScript), at most `timeout` seconds, and splits
/// its output. Blocking: call off the main thread.
public func runPreflight(exe: String, args: [String], env: [String: String]? = nil, timeout: TimeInterval = 20) -> (version: String?, auth: String?) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    if let env { p.environment = env }
    // A file, not a pipe: a background job started by .zshrc can hold a pipe open forever.
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("boss-preflight-\(UUID().uuidString)")
    guard FileManager.default.createFile(atPath: file.path, contents: nil),
          let out = try? FileHandle(forWritingTo: file) else { return (nil, nil) }
    defer { try? out.close(); try? FileManager.default.removeItem(at: file) }
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    p.standardInput = FileHandle.nullDevice
    do { try p.run() } catch { return (nil, nil) }
    let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
    p.waitUntilExit()
    killer.cancel()
    let data = (try? Data(contentsOf: file)) ?? Data()
    return splitPreflightOutput(String(decoding: data, as: UTF8.self))
}

/// .zshrc may print a banner: the version is the last line before the marker.
func splitPreflightOutput(_ s: String) -> (version: String?, auth: String?) {
    guard let r = s.range(of: preflightMarker) else { return (nil, nil) }
    let version = s[..<r.lowerBound].split(whereSeparator: \.isNewline).last { parseClaudeVersion(String($0)) != nil }
    let rest = s[r.upperBound...]
    let auth = rest.firstIndex(of: "{").map { String(rest[$0...]) }
    return (version.map(String.init), auth)
}

// MARK: Permission mode (Q2)

/// What every session runs with. `auto` unless the user chose `default` or auto was refused.
public enum PermissionMode: String, Codable, Sendable, CaseIterable { case auto, `default` }

/// The exitReason text for a refused auto mode (see ExitCause): triggers the one-time fallback.
public func isAutoModeRefusal(_ reason: String?) -> Bool { reason?.hasPrefix("Auto mode is unavailable") == true }

// MARK: Models (Q13)

/// A format check only: real names change (claude-opus-5-5, opus[1m]), so no alias list.
/// Refusal by the plan is caught at spawn by waiting for the session (see spawnOutcome).
public func isPlausibleModel(_ m: String) -> Bool {
    (1...64).contains(m.count) && m.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-._[]".contains($0)) }
}

/// What a held `boss spawn` reply says once the session proved itself, died, or the wait ran out.
public enum SpawnOutcome: Equatable, Sendable { case alive, died(String), timedOut }

/// HTTP status and body fields for a spawn outcome. The `ok` text is unchanged from before,
/// so older managers that grep "spawned" keep working.
public func spawnReply(name: String, _ o: SpawnOutcome) -> (status: Int, fields: [String: String]) {
    switch o {
    case .alive: return (200, ["ok": "spawned \(name)", "state": "running"])
    case .timedOut: return (200, ["ok": "spawned \(name)", "state": "starting"])
    case .died(let why): return (502, ["error": "\(name) exited at startup: \(why)"])
    }
}

/// How long `/api/spawn` waits: under the boss CLI's 15 s request timeout.
public let spawnHoldSeconds: TimeInterval = 10

// MARK: Hooks reach the app (Q14)

/// A prompted session that got no hook event this long after launch: hooks are blocked.
public let hookSilenceSeconds: TimeInterval = 45

public func hooksLookBlocked(launchedAt: Date, prompted: Bool, anyHookSeen: Bool, alive: Bool, now: Date) -> Bool {
    prompted && alive && !anyHookSeen && now.timeIntervalSince(launchedAt) >= hookSilenceSeconds
}

extension UserConfig {
    /// Q2: kept in `extra` (key "permissionMode"), so config.json stays readable by older builds
    /// and no other Config code changes. Missing or unknown = auto.
    public var permissionMode: PermissionMode {
        get { if case .string(let s)? = extra["permissionMode"], let m = PermissionMode(rawValue: s) { return m }; return .auto }
        set { extra["permissionMode"] = newValue == .auto ? nil : .string(newValue.rawValue) }
    }
}

// MARK: Limit bars (Q32)

/// Replaces the 5H/WEEKLY bars when the login reports no plan limits, or nil to show them.
public func limitsNote(_ auth: ClaudeAuth?) -> String? {
    guard let auth, auth.loggedIn else { return nil }
    if auth.billedPerToken {
        return "NO PLAN LIMITS: this login uses an API key or cloud provider. Every token is billed: SPEND above is real money."
    }
    if auth.subscriptionType == "enterprise" {
        return "NO PLAN LIMITS: Enterprise logins do not report 5-hour or weekly limits. Usage is managed by your organization."
    }
    return nil
}
