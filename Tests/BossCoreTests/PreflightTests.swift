import Foundation
import Testing
@testable import BossCore

// MARK: Plan matrix (roadmap §4.4): a fake `claude` on PATH, run through the real script

/// JSON from Claude Code 2.1.318's `claude auth status`.
private let loggedOutJSON = #"{"loggedIn": false, "authMethod": "none", "apiProvider": "firstParty", "analyticsDisabled": false, "loginExpiresAt": null}"#
private let apiKeyJSON = #"{"loggedIn": true, "authMethod": "api_key", "apiProvider": "firstParty", "apiKeySource": "ANTHROPIC_API_KEY"}"#
private let teamJSON = #"{"loggedIn": true, "authMethod": "claude.ai", "apiProvider": "firstParty", "subscriptionType": "team", "email": "x@y", "orgName": "Org"}"#
private let bedrockJSON = #"{"loggedIn": true, "authMethod": "none", "apiProvider": "bedrock"}"#

/// A temp dir holding `bin/claude` (answers by $MODE) and an empty ZDOTDIR, so the
/// developer's own ~/.zshenv never runs. `banner` goes into that .zshenv.
private func makeShim(banner: String? = nil) throws -> (bin: String, zdot: String) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("preflight-\(UUID().uuidString)").path
    let bin = root + "/bin", zdot = root + "/zdot"
    try FileManager.default.createDirectory(atPath: bin, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(atPath: zdot, withIntermediateDirectories: true)
    let script = """
    #!/bin/sh
    version="2.1.318 (Claude Code)"
    [ "$MODE" = old ] && version="2.0.5 (Claude Code)"
    case "$MODE" in
      loggedOut) auth='\(loggedOutJSON)'; code=1 ;;
      apiKey) auth='\(apiKeyJSON)'; code=0 ;;
      bedrock) auth='\(bedrockJSON)'; code=0 ;;
      *) auth='\(teamJSON)'; code=0 ;;
    esac
    if [ "$1" = "--version" ]; then echo "$version"; exit 0; fi
    if [ "$1" = "auth" ] && [ "$2" = "status" ]; then echo "$auth"; exit $code; fi
    exit 2
    """
    try script.write(toFile: bin + "/claude", atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin + "/claude")
    if let banner { try "echo '\(banner)'\n".write(toFile: zdot + "/.zshenv", atomically: true, encoding: .utf8) }
    return (bin, zdot)
}

private func preflight(mode: String, onPath: Bool = true, banner: String? = nil,
                       policy: PolicyFlags = PolicyFlags()) async throws -> (Preflight, version: String?, auth: String?) {
    let shim = try makeShim(banner: banner)
    let path = (onPath ? shim.bin + ":" : "") + "/usr/bin:/bin"
    // runPreflight blocks: run it on GCD, not the shared concurrency pool, or it starves
    // other tests' timers (CourierTests failed while seven of these ran in parallel).
    let out = await withCheckedContinuation { cont in
        DispatchQueue.global().async {
            cont.resume(returning: runPreflight(exe: "/bin/zsh", args: ["-c", preflightScript()],
                                                env: ["PATH": path, "MODE": mode, "ZDOTDIR": shim.zdot]))
        }
    }
    return (evaluatePreflight(version: out.version, auth: out.auth, policy: policy), out.version, out.auth)
}

private func check(_ p: Preflight, _ title: String) -> PreflightCheck? { p.checks.first { $0.title == title } }

@Test func planMatrixClaudeNotFound() async throws {
    let (p, v, a) = try await preflight(mode: "team", onPath: false)
    #expect(v == nil && a == nil)
    #expect(p.blocking)
    #expect(!p.claudeFound)
    #expect(!p.loggedOut)
    #expect(check(p, "Claude Code")?.level == .fail)
    #expect(check(p, "Claude Code")?.detail.contains(claudeInstallURL) == true)
}

@Test func planMatrixLoggedOut() async throws {
    let (p, _, a) = try await preflight(mode: "loggedOut")
    #expect(a?.contains("\"loggedIn\": false") == true)
    #expect(p.claudeFound)
    #expect(p.blocking)
    #expect(p.loggedOut)
    #expect(p.auth?.authMethod == "none")
    #expect(check(p, "Login")?.level == .fail)
}

@Test func planMatrixOldVersionBlocks() async throws {
    let (p, v, _) = try await preflight(mode: "old")
    #expect(v == "2.0.5 (Claude Code)")
    #expect(p.blocking)
    #expect(p.claudeTooOld?.contains("can't message the manager") == true)
    #expect(check(p, "Claude Code")?.level == .fail)
    #expect(check(p, "Claude Code")?.detail.contains("claude update") == true)
}

@Test func planMatrixAPIKey() async throws {
    let (p, _, _) = try await preflight(mode: "apiKey")
    #expect(!p.blocking)
    #expect(!p.loggedOut)
    #expect(p.billedPerToken)
    #expect(p.remoteUnavailable != nil)
    #expect(check(p, "Remote Control")?.level == .warn)
    #expect(check(p, "Login")?.level == .ok)
}

@Test func planMatrixClaudeAITeamIsAllOK() async throws {
    let (p, v, _) = try await preflight(mode: "team")
    #expect(v == "2.1.318 (Claude Code)")
    #expect(p.claudeFound && !p.loggedOut && !p.blocking)
    #expect(p.checks.allSatisfy { $0.level == .ok }, "\(p.checks)")
    #expect(p.remoteUnavailable == nil)
    #expect(!p.billedPerToken)
    #expect(p.auth?.subscriptionType == "team")
    #expect(check(p, "Login")?.detail == "claude.ai (team)")
}

@Test func planMatrixCloudProviderIsBilledPerToken() async throws {
    let (p, _, _) = try await preflight(mode: "bedrock")
    #expect(!p.blocking)
    #expect(p.billedPerToken)
    #expect(p.remoteUnavailable != nil)
    // A claude.ai login routed through a cloud provider is still billed per token.
    #expect(ClaudeAuth(loggedIn: true, authMethod: "claude.ai", apiProvider: "vertex").billedPerToken)
    #expect(!ClaudeAuth(loggedIn: true, authMethod: "claude.ai", apiProvider: nil).billedPerToken)
}

@Test func planMatrixShellBannerBeforeTheVersionIsSkipped() async throws {
    let (p, v, _) = try await preflight(mode: "team", banner: "Welcome back 1.2.3 hello")
    #expect(v == "2.1.318 (Claude Code)")
    #expect(p.claudeFound && !p.blocking)
    #expect(check(p, "Claude Code")?.detail == "2.1.318")
}

@Test func splitPreflightOutputHandlesBannersAndMissingMarker() {
    let s = splitPreflightOutput("Hi there\n2.1.318 (Claude Code)\n@@BOSS-PREFLIGHT@@\nnoise {\"loggedIn\": true}\n")
    #expect(s.version == "2.1.318 (Claude Code)")
    #expect(s.auth?.hasPrefix("{\"loggedIn\": true}") == true)
    let none = splitPreflightOutput("2.1.318 (Claude Code)\n")
    #expect(none.version == nil && none.auth == nil)
}

// MARK: Refusals that show up at exit

@Test func refusalsAtExit() {
    #expect(isAutoModeRefusal(exitReason(code: 1, screen: "auto mode is unavailable for your plan")))
    #expect(!isAutoModeRefusal(exitReason(code: 1, screen: "Not logged in · Please run /login")))
    #expect(!isAutoModeRefusal(nil))
    let model = exitReason(code: 1, screen: "There's an issue with the selected model (opus-9). It may not exist or you may not have access to it.")
    #expect(model.contains("model"))
    #expect(!isAutoModeRefusal(model))
    let remote = exitReason(code: 1, screen: "Remote Control is disabled by your organization's policy. Contact your organization admin for access.")
    #expect(remote.contains("Remote Control"))
    #expect(!isAutoModeRefusal(remote))
}

// MARK: policyFlags

private func json(_ s: String) -> Data { Data(s.utf8) }

@Test func policyFlagsAutoMode() {
    #expect(policyFlags(managed: json(#"{"permissions": {"disableAutoMode": "disable"}}"#), user: nil).autoModeDisabled)
    #expect(policyFlags(managed: nil, user: json(#"{"disableAutoMode": "disable"}"#)).autoModeDisabled)
    #expect(policyFlags(managed: json(#"{"disableAutoMode": true}"#), user: nil).autoModeDisabled)
    #expect(!policyFlags(managed: json(#"{"permissions": {"disableAutoMode": "enable"}}"#), user: nil).autoModeDisabled)
}

@Test func policyFlagsRemoteAndHooks() {
    #expect(policyFlags(managed: json(#"{"disableRemoteControl": true}"#), user: nil).remoteDisabled)
    #expect(policyFlags(managed: nil, user: json(#"{"disableRemoteControl": true}"#)).remoteDisabled)
    #expect(policyFlags(managed: nil, user: json(#"{"disableAllHooks": true}"#)).hooksBlocked?.contains("disableAllHooks") == true)
    #expect(policyFlags(managed: json(#"{"allowManagedHooksOnly": true}"#), user: nil).hooksBlocked?.contains("allowManagedHooksOnly") == true)
    #expect(policyFlags(managed: nil, user: json(#"{"allowManagedHooksOnly": true}"#)).hooksBlocked == nil)
}

@Test func policyFlagsAllowedHttpHookUrls() {
    let blocked = policyFlags(managed: json(#"{"allowedHttpHookUrls": ["https://hooks.example.com/*"]}"#), user: nil)
    #expect(blocked.hooksBlocked?.contains("allowedHttpHookUrls") == true)
    #expect(policyFlags(managed: json(#"{"allowedHttpHookUrls": []}"#), user: nil).hooksBlocked != nil)
    #expect(policyFlags(managed: json(#"{"allowedHttpHookUrls": ["http://127.0.0.1:*"]}"#), user: nil).hooksBlocked == nil)
    #expect(policyFlags(managed: json(#"{"allowedHttpHookUrls": ["*"]}"#), user: nil).hooksBlocked == nil)
}

@Test func policyFlagsGarbageIsDefault() {
    #expect(policyFlags(managed: nil, user: nil) == PolicyFlags())
    #expect(policyFlags(managed: json("not json {"), user: json("[1, 2]")) == PolicyFlags())
    #expect(policyFlags(managed: json("\"disableAutoMode\""), user: Data()) == PolicyFlags())
}

@Test func evaluatePreflightReportsDisabledAutoModeAsAWarning() {
    let p = evaluatePreflight(version: "2.1.318 (Claude Code)", auth: teamJSON,
                              policy: PolicyFlags(autoModeDisabled: true))
    #expect(check(p, "Auto mode")?.level == .warn)
    #expect(!p.blocking)
    let ok = evaluatePreflight(version: "2.1.318 (Claude Code)", auth: teamJSON, policy: PolicyFlags())
    #expect(check(ok, "Auto mode")?.level == .ok)
    let remoteOff = evaluatePreflight(version: "2.1.318 (Claude Code)", auth: teamJSON,
                                      policy: PolicyFlags(remoteDisabled: true))
    #expect(remoteOff.remoteUnavailable?.contains("disableRemoteControl") == true)
}

@Test func evaluatePreflightUnreadableAuthWarns() {
    let p = evaluatePreflight(version: "2.1.318 (Claude Code)", auth: nil, policy: PolicyFlags())
    #expect(check(p, "Login")?.level == .warn)
    #expect(!p.blocking)
    #expect(p.loggedOut)
}

// MARK: Version

@Test func parseClaudeVersionReadsTheNumber() {
    #expect(parseClaudeVersion("2.1.318 (Claude Code)") == [2, 1, 318])
    #expect(parseClaudeVersion("garbage") == nil)
    #expect(parseClaudeVersion("") == nil)
    #expect(parseClaudeVersion("7") == nil)
}

// MARK: Permission mode

@Test func permissionModeDefaultsToAutoAndRoundTrips() throws {
    var c = UserConfig(name: "P")
    #expect(c.permissionMode == .auto)
    c.permissionMode = .default
    #expect(c.extra["permissionMode"] == .string("default"))
    let back = try JSONDecoder().decode(UserConfig.self, from: JSONEncoder().encode(c))
    #expect(back.permissionMode == .default)
    #expect(back.extra["permissionMode"] == .string("default"))
    c.permissionMode = .auto
    #expect(c.extra["permissionMode"] == nil)
    let unknown = UserConfig(extra: ["permissionMode": .string("yolo")])
    #expect(unknown.permissionMode == .auto)
}

@Test func claudeArgsPassesThePermissionMode() {
    let spec = LaunchSpec(name: "t", dir: "/x", sessionID: "u1", task: "T", model: nil, role: .team)
    let args = claudeArgs(spec, resume: false, settingsPath: "/s.json", systemPrompt: "P",
                          vaultDir: "/v", initialPrompt: nil, permissionMode: .default)
    let i = args.firstIndex(of: "--permission-mode")
    #expect(i.map { args[$0 + 1] } == "default")
    #expect(!args.contains("auto"))
}

@Test func teamPromptMentionsAutoModeOnlyWhenOn() {
    var p = BossPaths(vault: "/v", user: "Peter", projectsDir: "/p")
    #expect(teamPrompt(name: "t", task: "x", p).contains("auto mode is on"))
    p.autoMode = false
    let off = teamPrompt(name: "t", task: "x", p)
    #expect(!off.contains("auto mode is on"))
    #expect(off.contains("auto mode is off"))
}

// MARK: Models and spawn replies

@Test func isPlausibleModelChecksFormatOnly() {
    for m in ["opus", "claude-opus-5-5", "opus[1m]", String(repeating: "a", count: 64)] {
        #expect(isPlausibleModel(m), "\(m)")
    }
    for m in ["", "op us", "a;rm", String(repeating: "a", count: 65), "opüs"] {
        #expect(!isPlausibleModel(m), "\(m)")
    }
}

@Test func spawnReplyPerOutcome() {
    let alive = spawnReply(name: "qa", .alive)
    #expect(alive.status == 200 && alive.fields["ok"] == "spawned qa" && alive.fields["state"] == "running")
    let slow = spawnReply(name: "qa", .timedOut)
    #expect(slow.status == 200 && slow.fields["ok"] == "spawned qa" && slow.fields["state"] == "starting")
    let died = spawnReply(name: "qa", .died("Not logged in"))
    #expect(died.status == 502)
    #expect(died.fields["ok"] == nil)
    #expect(died.fields["error"]?.contains("qa") == true && died.fields["error"]?.contains("Not logged in") == true)
}

// MARK: Hooks reach the app

@Test func hooksLookBlockedAfterSilence() {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    func blocked(after s: TimeInterval, prompted: Bool = true, seen: Bool = false, alive: Bool = true) -> Bool {
        hooksLookBlocked(launchedAt: t0, prompted: prompted, anyHookSeen: seen, alive: alive, now: t0 + s)
    }
    #expect(!blocked(after: hookSilenceSeconds - 0.001))
    #expect(blocked(after: hookSilenceSeconds))
    #expect(blocked(after: hookSilenceSeconds + 100))
    #expect(!blocked(after: hookSilenceSeconds + 100, prompted: false))
    #expect(!blocked(after: hookSilenceSeconds + 100, seen: true))
    #expect(!blocked(after: hookSilenceSeconds + 100, alive: false))
}

@Test func knownFailureSeesARefusedModelOnALiveScreen() {
    let screen = "╭──╮\n│ > hi │\n╰──╯\nThere's an issue with the selected model (zz). It may not exist or you may not have access to it.\n"
    #expect(knownFailure(screen: screen)?.contains("model") == true)
    #expect(knownFailure(screen: "╭──╮\n│ > hi │\n╰──╯\n✻ Working…\n") == nil)
}
