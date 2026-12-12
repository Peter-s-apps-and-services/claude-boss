import Foundation
import Testing
@testable import BossCore

// MARK: Tasks

@Test func parsesAllStatusesAndOptionalFields() {
    let text = """
    # Tasks
    - [ ] QA on web | web-qa | /Users/sam/Local Dev/web
    - [/] Improve identity | identity
    - [?] Pick a name
    - [x] Ship it
    - [X] Ship it too
    - [-] Dropped
    some prose line
    """
    let r = parseTasks(text)
    #expect(r.badLines.isEmpty)
    #expect(r.items.map(\.status) == [.todo, .running, .waiting, .done, .done, .cancelled])
    #expect(r.items[0].dir == "/Users/sam/Local Dev/web")
    #expect(r.items[0].team == "web-qa")
    #expect(r.items[1].dir == nil)
    #expect(r.items[2].team == nil)
}

@Test func reportsMalformedCheckboxLinesInsteadOfDropping() {
    let r = parseTasks("- [q] weird status\n- [ ]\n- [x]no space\n- [ ] ok")
    #expect(r.items.count == 1)
    #expect(r.badLines == [1, 2, 3])
}

@Test func filtersTreatCancelledAsDone() {
    #expect(TaskFilter.done.matches(.cancelled))
    #expect(!TaskFilter.running.matches(.todo))
    #expect(TaskFilter.all.matches(.waiting))
}

@Test func todoTabShowsQueuedTasksOnly() {
    #expect(TaskFilter.todo.matches(.todo))
    #expect(!TaskFilter.todo.matches(.running))
    #expect(!TaskFilter.todo.matches(.waiting))
    #expect(!TaskFilter.waiting.matches(.todo))   // WAIT means waiting on Alex only
}

@Test func numbersTasksByFilePositionSkippingNonTasks() {
    let text = "# Heading\n- [x] first\nprose\n- [q] bad\n- [/] second\n\n- [-] third\n- [ ] fourth"
    let r = parseTasks(text)
    #expect(r.items.map(\.number) == [1, 2, 3, 4])      // no gaps for headings, prose, bad lines
    #expect(r.items.map(\.title) == ["first", "second", "third", "fourth"])
    #expect(r.badLines == [4])
}

@Test func taskNumbersAreStableAcrossFilters() {
    let r = parseTasks("- [x] a\n- [ ] b\n- [/] c\n- [?] d\n- [-] e")
    let byTitle = Dictionary(uniqueKeysWithValues: r.items.map { ($0.title, $0.number) })
    for f in TaskFilter.allCases {
        for t in r.items.filter({ f.matches($0.status) }) { #expect(t.number == byTitle[t.title]) }
    }
    #expect(r.items.filter { TaskFilter.done.matches($0.status) }.map(\.number) == [1, 5])
    #expect(r.items.filter { TaskFilter.todo.matches($0.status) }.map(\.number) == [2])
}

@Test func emptyOrTasklessFileHasNoNumbers() {
    #expect(parseTasks("").items.isEmpty)
    #expect(parseTasks("# Tasks\nnothing yet\n- [z] bad").items.isEmpty)
}

// MARK: Usage

private let assistantLine = """
{"type":"assistant","timestamp":"2026-11-01T09:00:00.000Z","message":{"id":"msg_1","model":"claude-opus-5-5","usage":{"input_tokens":10,"cache_creation_input_tokens":100,"cache_read_input_tokens":5000,"output_tokens":50}}}
"""

@Test func parsesUsageAndDedupesRepeatedMessageLines() throws {
    let r = try #require(parseUsageLine(Substring(assistantLine)))
    #expect(r.tokens.counted == 160)
    #expect(r.tokens.cacheRead == 5000)
    var ledger = UsageLedger(dayStart: Date(timeIntervalSince1970: 0))
    let first = ledger.add(r, team: "identity", dir: "/p")
    let second = ledger.add(r, team: "identity", dir: "/p")
    #expect(first)
    #expect(!second)   // same message id on a second content-block line
    #expect(ledger.total.counted == 160)
    #expect(ledger.byModel["opus 5.5"]?.counted == 160)
    #expect(ledger.byDir["/p"]?.counted == 160)
}

@Test func ignoresNonAssistantMalformedAndOldUsage() throws {
    #expect(parseUsageLine("{\"type\":\"user\",\"usage\":1}") == nil)
    #expect(parseUsageLine("not json \"usage\"") == nil)
    #expect(parseUsageLine("{\"type\":\"assistant\"}") == nil)   // no usage key at all
    let synthetic = assistantLine.replacingOccurrences(of: "claude-opus-5-5", with: "<synthetic>")
    #expect(parseUsageLine(Substring(synthetic)) == nil)
    let r = try #require(parseUsageLine(Substring(assistantLine)))
    var ledger = UsageLedger(dayStart: r.timestamp.addingTimeInterval(1))
    let added = ledger.add(r, team: "x", dir: "/p")
    #expect(!added)   // before today
    #expect(ledger.total.counted == 0)
}

@Test func shortensModelNames() {
    #expect(shortModel("claude-opus-5-5") == "opus 5.5")
    #expect(shortModel("claude-haiku-4-5-20251001") == "haiku 4.5")
    #expect(shortModel("weird") == "weird")
}

@Test func mapsCwdToTranscriptDir() {
    #expect(transcriptDirName(for: "/Users/sam/Local Dev/web") == "-Users-sam-Local-Dev-web")
    #expect(transcriptDirName(for: "/a/b_c.d") == "-a-b-c-d")
    // Claude keys transcripts by the real path: /tmp is a symlink to /private/tmp.
    #expect(transcriptDirName(for: "/tmp") == "-private-tmp")
}

@Test func findsTranscriptAndJoinsWrappedRows() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("tx-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: home) }
    let id = "0b9a3c1e-7d2f-4c5a-9e8b-1f2a3b4c5d6e"
    let own = home.appendingPathComponent("projects/-Users-sam-Local-Dev-x")
    try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
    #expect(transcriptFile(claudeHome: home, cwd: "/Users/sam/Local Dev/x", sessionID: id) == nil)
    let other = home.appendingPathComponent("projects/-shortened-123")
    try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
    try Data().write(to: other.appendingPathComponent(id + ".jsonl"))
    #expect(transcriptFile(claudeHome: home, cwd: "/Users/sam/Local Dev/x", sessionID: id)?.lastPathComponent == id + ".jsonl")
    try Data().write(to: own.appendingPathComponent(id + ".jsonl"))
    #expect(transcriptFile(claudeHome: home, cwd: "/Users/sam/Local Dev/x", sessionID: id)?.deletingLastPathComponent().lastPathComponent == "-Users-sam-Local-Dev-x")
    #expect(transcriptFile(claudeHome: home, cwd: "/Users/sam/Local Dev/x", sessionID: "../../etc/passwd") == nil)

    let rows: [(text: String, isWrapped: Bool)] = [("Error: model not ", false), ("found   ", true), ("", false), ("> ", false), ("  ", false)]
    #expect(joinScreenRows(rows) == "Error: model not found\n\n>")
    #expect(joinScreenRows(rows, limit: 3) == ">")
}

// MARK: Hooks

private func payload(_ event: String, type: String? = nil, last: String? = nil) -> HookPayload {
    var json: [String: String] = ["session_id": "s1", "hook_event_name": event]
    if let type { json["notification_type"] = type }
    if let last { json["last_assistant_message"] = last }
    return try! JSONDecoder().decode(HookPayload.self, from: JSONEncoder().encode(json))
}

@Test func stateMachineHappyPath() {
    #expect(nextState(.starting, event: payload("UserPromptSubmit")) == .working)
    #expect(nextState(.working, event: payload("Stop", last: "All done.")) == .idle)
    #expect(nextState(.working, event: payload("SessionEnd")) == .exited)
}

@Test func needsYouOnlyWhenExplicit() {
    let red = nextState(.working, event: payload("Stop", last: "Report\nNEEDS-HUMAN: which DB?"))
    #expect(red == .asking("which DB?"))
    #expect(red.isNeedsYou && red.reason == "which DB?")
    // Background agents' tool calls must not clear a question...
    #expect(nextState(red, event: payload("PostToolUse")) == red)
    // ...but they do clear dialog-red, and a new prompt clears the question.
    #expect(nextState(.needsYou("dialog"), event: payload("PostToolUse")) == .working)
    #expect(nextState(red, event: payload("UserPromptSubmit")) == .working)
    #expect(nextState(.idle, event: payload("Notification", type: "idle_prompt")) == .idle)
    #expect(nextState(.working, event: payload("Notification", type: "permission_prompt")).isNeedsYou)
    #expect(nextState(.working, event: payload("SomeFutureEvent")) == .working)
}

@Test func permissionResponsesMatchHookSchema() throws {
    let allow = try JSONDecoder().decode(JSONValue.self, from: permissionResponse(.allow, suggestions: nil))
    #expect(allow["hookSpecificOutput"]?["decision"]?["behavior"] == .string("allow"))
    #expect(allow["hookSpecificOutput"]?["hookEventName"] == .string("PermissionRequest"))
    let deny = try JSONDecoder().decode(JSONValue.self, from: permissionResponse(.deny, suggestions: nil))
    #expect(deny["hookSpecificOutput"]?["decision"]?["behavior"] == .string("deny"))
    let rule: JSONValue = .array([.object(["type": .string("addRules")])])
    let always = try JSONDecoder().decode(JSONValue.self, from: permissionResponse(.always, suggestions: rule))
    #expect(always["hookSpecificOutput"]?["decision"]?["updatedPermissions"] == rule)
    let alwaysNoRule = try JSONDecoder().decode(JSONValue.self, from: permissionResponse(.always, suggestions: nil))
    #expect(alwaysNoRule["hookSpecificOutput"]?["decision"]?["updatedPermissions"] == nil)
}

@Test func toolInputSummaryPrefersCommand() {
    let v: JSONValue = .object(["command": .string("npm test"), "description": .string("run")])
    #expect(v.summary == "npm test")
    #expect(JSONValue.object(["x": .number(1)]).summary == "{\"x\":1}")
}

@Test func toolInputReadableShowsEverything() {
    let bash: JSONValue = .object(["command": .string("a\nb"), "description": .string("run"), "timeout": .number(5)])
    #expect(bash.readable == "command:\na\nb\n\ndescription:\nrun\n\ntimeout:\n5")
    let ask: JSONValue = .object(["questions": .array([.object([
        "header": .string("Move"), "question": .string("Stop it?"), "multiSelect": .bool(false),
        "options": .array([.object(["label": .string("Yes"), "description": .string("respawn")]),
                           .object(["label": .string("No")])])])])])
    #expect(ask.readable == "1. Move — Stop it?\n   a) Yes\n      respawn\n   b) No")
}

@Test func askUserQuestionAnsweredThroughTheHook() {
    let input: JSONValue = .object(["questions": .array([.object([
        "question": .string("Pick?"), "multiSelect": .bool(true),
        "options": .array([.object(["label": .string("Red")]), .object(["label": .string("Blue")])])])])])
    #expect(askPrompts(input) == [AskPrompt(question: "Pick?", multi: true, options: ["Red", "Blue"], notes: ["", ""])])
    #expect(askPrompts(.object(["command": .string("ls")])).isEmpty)
    let done = askAnswered(input, ["Pick?": "Blue"])
    let r = try! JSONDecoder().decode(JSONValue.self, from: permissionResponse(.allow, suggestions: nil, updatedInput: done))
    #expect(r["hookSpecificOutput"]?["decision"]?["updatedInput"]?["answers"]?["Pick?"] == .string("Blue"))
    #expect(r["hookSpecificOutput"]?["decision"]?["updatedInput"]?["questions"] == input["questions"])
}

// MARK: HTTP

@Test func parsesCompleteIncompleteAndInvalidRequests() {
    let full = Data("POST /hook HTTP/1.1\r\nHost: x\r\nContent-Length: 2\r\nX-Boss-Token: t\r\n\r\n{}".utf8)
    guard case .complete(let r) = parseHTTP(full) else { Issue.record("not complete"); return }
    #expect(r.path == "/hook" && r.body == Data("{}".utf8) && r.headers["x-boss-token"] == "t")
    #expect(parseHTTP(full.prefix(full.count - 1)) == .incomplete)
    #expect(parseHTTP(Data("POST /hook HTTP/1.1\r\n".utf8)) == .incomplete)
    #expect(parseHTTP(Data("GARBAGE\r\n\r\n".utf8)) == .invalid("bad request line"))
    let huge = Data("POST / HTTP/1.1\r\nContent-Length: 999999999\r\n\r\n".utf8)
    #expect(parseHTTP(huge) == .invalid("body too large"))
}

@Test func tokenComparison() {
    #expect(tokensMatch("abc", "abc"))
    #expect(!tokensMatch("abc", "abd"))
    #expect(!tokensMatch("", ""))
    #expect(!tokensMatch("abc", "abcd"))
}

// MARK: Launch

@Test func freshAndResumeArgs() {
    let spec = LaunchSpec(name: "web-qa", dir: "/x", sessionID: "u1", task: "QA", model: "sonnet", role: .team)
    let fresh = claudeArgs(spec, resume: false, settingsPath: "/s.json", systemPrompt: "P",
                           initialPrompt: "go")
    #expect(Array(fresh.prefix(4)) == ["--session-id", "u1", "--name", "web-qa"])
    #expect(fresh.last == "go")
    #expect(fresh.contains("auto"))
    let resumed = claudeArgs(spec, resume: true, settingsPath: "/s.json", systemPrompt: "P",
                             initialPrompt: nil)
    #expect(Array(resumed.prefix(4)) == ["--resume", "u1", "--name", "web-qa"])
    #expect(!resumed.contains("--session-id"))
    #expect(!resumed.contains("--plugin-dir"))
    let plug = claudeArgs(spec, resume: true, settingsPath: "/s.json", systemPrompt: "P",
                          initialPrompt: nil, pluginDir: "/App/plugin/boss")
    #expect(plug.firstIndex(of: "--plugin-dir").map { plug[$0 + 1] } == "/App/plugin/boss")
    // The vault comes through the settings (additionalDirectories): --add-dir raises Claude Code's dialog.
    #expect(!fresh.contains("--add-dir") && !resumed.contains("--add-dir"))
}

@Test func remoteControlOnlyForManager() {
    let mgr = LaunchSpec(name: "mgr", dir: "/x", sessionID: "m1", task: "GM", model: nil, role: .manager)
    let team = LaunchSpec(name: "web-qa", dir: "/x", sessionID: "t1", task: "QA", model: nil, role: .team)
    let on = claudeArgs(mgr, resume: true, settingsPath: "/s.json", systemPrompt: "P",
                        initialPrompt: "go", remoteControl: true)
    let i = on.firstIndex(of: "--remote-control")
    #expect(i != nil)
    #expect(on[i! + 1] == remoteSessionName)
    #expect(on.last == "go")   // the optional flag value never swallows the prompt
    #expect(Array(on.prefix(4)) == ["--resume", "m1", "--name", "mgr"])   // mgr stays the address
    let off = claudeArgs(mgr, resume: true, settingsPath: "/s.json", systemPrompt: "P",
                         initialPrompt: nil, remoteControl: false)
    #expect(!off.contains("--remote-control"))
    let teamOn = claudeArgs(team, resume: false, settingsPath: "/s.json", systemPrompt: "P",
                            initialPrompt: "go", remoteControl: true)
    #expect(!teamOn.contains("--remote-control"))
}

@Test func quietForRelaunch() {
    #expect(isQuietForRelaunch(.idle, pendingPermissions: 0, dialogOpen: false))
    #expect(isQuietForRelaunch(.asking("q"), pendingPermissions: 0, dialogOpen: false))
    #expect(!isQuietForRelaunch(.working, pendingPermissions: 0, dialogOpen: false))
    #expect(!isQuietForRelaunch(.starting, pendingPermissions: 0, dialogOpen: false))
    #expect(!isQuietForRelaunch(.needsYou("d"), pendingPermissions: 0, dialogOpen: false))
    #expect(!isQuietForRelaunch(.exited, pendingPermissions: 0, dialogOpen: false))
    #expect(!isQuietForRelaunch(.idle, pendingPermissions: 1, dialogOpen: false))
    #expect(!isQuietForRelaunch(.idle, pendingPermissions: 0, dialogOpen: true))
}

@Test func teamNameValidation() {
    #expect(isValidTeamName("web-qa"))
    #expect(!isValidTeamName("mgr"))
    #expect(!isValidTeamName(""))
    #expect(!isValidTeamName("has space"))
    #expect(!isValidTeamName("Upper"))
    #expect(!isValidTeamName(String(repeating: "a", count: 25)))
}

@Test func settingsCarryHooksAndTokenEnvOnly() throws {
    let v = try JSONDecoder().decode(JSONValue.self, from: sessionSettingsJSON(port: 4000, statusLineCommand: "/b/sl"))
    #expect(v["crossSessionInbound"] == .string("accept"))
    #expect(v["theme"] == .string("light-ansi"))   // every Claude Code color comes from the app palette
    #expect(v["theme"] != .string("light"))   // truecolor theme: its message box ignores the palette
    let raw = String(decoding: sessionSettingsJSON(port: 4000, statusLineCommand: "/b/sl"), as: UTF8.self)
    #expect(raw.contains("$BOSS_TOKEN") && raw.contains("$BOSS_SESSION"))   // per-session token from env, never on disk
    #expect(v["hooks"]?["PermissionRequest"] != nil)
    #expect(v["hooks"]?["SubagentStart"] != nil && v["hooks"]?["SubagentStop"] != nil)
    // The vault as an additional directory, merged with a test instance's deny list.
    let both = try JSONDecoder().decode(JSONValue.self, from: sessionSettingsJSON(port: 1, statusLineCommand: "/s",
                                        deny: ["Bash(x)"], additionalDirectories: ["/v/AI/Claude Boss"]))
    #expect(both["permissions"]?["deny"] == .array([.string("Bash(x)")]))
    #expect(both["permissions"]?["additionalDirectories"] == .array([.string("/v/AI/Claude Boss")]))
    let dirsOnly = try JSONDecoder().decode(JSONValue.self, from: sessionSettingsJSON(port: 1, statusLineCommand: "/s",
                                            additionalDirectories: ["/v"]))
    #expect(dirsOnly["permissions"]?["deny"] == nil && dirsOnly["permissions"]?["additionalDirectories"] == .array([.string("/v")]))
}

@Test func statusLineHandsOffToUsersOwnCommand() throws {
    let home = "/Users/sam/.claude"
    let fallback = ownStatusLineShell(settingsJSON: nil, claudeHome: home)
    #expect(fallback.contains("\(home)/statusline.sh"))
    #expect(ownStatusLineShell(settingsJSON: Data("{}".utf8), claudeHome: home) == fallback)
    #expect(ownStatusLineShell(settingsJSON: Data("not json".utf8), claudeHome: home) == fallback)
    // Claude Boss's own injected command would call itself.
    let boss = #"{"statusLine":{"type":"command","command":"'/x/Application Support/bin/boss-statusline'"}}"#
    #expect(ownStatusLineShell(settingsJSON: Data(boss.utf8), claudeHome: home) == fallback)
    // A command elsewhere (ccusage, own script) runs as written, quotes and all, fed the status JSON.
    let user = #"{"statusLine":{"type":"command","command":"echo \"it's $(cat)\""}}"#
    let line = ownStatusLineShell(settingsJSON: Data(user.utf8), claudeHome: home)
    #expect(!line.contains("statusline.sh"))
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", "input=abc\n" + line]
    let out = Pipe()
    p.standardOutput = out
    try p.run()
    p.waitUntilExit()
    #expect(String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) == "it's abc\n")
}

// MARK: Format

@Test func countdownFormats() {
    let now = Date(timeIntervalSince1970: 0)
    #expect(countdown(from: now, to: now.addingTimeInterval(2 * 3600 + 14 * 60 + 8)) == "2h 14m 08s")
    #expect(countdown(from: now, to: now.addingTimeInterval(3 * 86400 + 6 * 3600 + 51 * 60)) == "3d 06h 51m")
    #expect(countdown(from: now, to: now.addingTimeInterval(-5)) == "now")
}

/// Q37: locale-aware, and the en_US output is what the hand-built format printed.
@Test func numbersFollowTheLocale() {
    let us = Locale(identifier: "en_US")
    #expect(compactTokens(41_234_567, locale: us) == "41.2M")
    #expect(compactTokens(9_800, locale: us) == "9.8K")
    #expect(compactTokens(3_456_789_012, locale: us) == "3.5B")
    #expect(compactTokens(512, locale: us) == "512")
    #expect(usd(12.34, locale: us) == "$12.34")
    #expect(usd(1234.5, locale: us) == "$1234.50")
    #expect(usd(0, digits: 4, locale: us) == "$0.0000")
    let de = Locale(identifier: "de_DE")
    #expect(compactTokens(41_234_567, locale: de).hasPrefix("41,2"))
    #expect(usd(1234.5, locale: de).hasPrefix("1234,50"))
    #expect(usd(12.34, locale: Locale(identifier: "en_IL")) == "$12.34")
}

@Test func launchShellPinsWorkAccount() {
    let w = shellWrapped(["--help"])
    #expect(w.exe == "/bin/zsh")
    #expect(w.args[1].hasPrefix("unset CLAUDE_CONFIG_DIR;"))
    #expect(w.args.last == "--help")
}

@Test func personalFolderGuardResistsBypasses() {
    let home = "/Users/sam"
    #expect(isForbiddenDir("/Users/sam/Documents/Private", blocked: [home + "/Documents/Private"]))
    #expect(isForbiddenDir("/Users/sam/Documents/Private/Projects/x", blocked: [home + "/Documents/Private"]))
    #expect(isForbiddenDir("/Users/sam/documents/private/Projects/x", blocked: [home + "/Documents/Private"]))
    #expect(isForbiddenDir("/Users/sam/Documents//Private/x", blocked: [home + "/Documents/Private"]))
    #expect(isForbiddenDir("/Users/sam/Documents/../Documents/Private/x", blocked: [home + "/Documents/Private"]))
    #expect(!isForbiddenDir("/Users/sam/Documents/PrivateNotes", blocked: [home + "/Documents/Private"]))
    #expect(!isForbiddenDir("/Users/sam/Local Dev/web", blocked: [home + "/Documents/Private"]))
    #expect(!isForbiddenDir("/Users/sam/Documents/Private", blocked: []))   // nothing blocked by default
}

@Test func recognisesOnlyTheTrustDialog() {
    #expect(isTrustPrompt("Accessing workspace:\n❯ No, exit\n  Yes, I trust this folder"))
    #expect(!isTrustPrompt("I trust this folder is fine"))
    #expect(!isTrustPrompt(""))
}

@Test func recognisesTheTrustDialogWrappedInANarrowTile() {
    // Captured from a 15-tile grid (~24 columns): the option wraps after "this".
    #expect(isTrustPrompt(" Security guide\n ❯ No, exit\n   Yes, I trust this\n   folder\n Enter to confirm · Esc\n to cancel"))
    // Narrower still: a word broken mid-way.
    #expect(isTrustPrompt("❯ No,\n exit\n Yes, I\n trust th\n is folder"))
    // Prose that mentions the words without the dialog's two options stays unmatched.
    #expect(!isTrustPrompt("Yes, I trust this\nfolder, but there is no way out here"))
    #expect(!isTrustPrompt("No, exit\nI trust this folder"))
}

@Test func recognisesTheTrustDialogWithoutItsYesLine() {
    // Captured at ~6 columns in a 15-tile grid on the 1100pt minimum window (Claude Code 2.1.323):
    // the short tile only fits "No, exit", so the dialog's heading has to stand in for the Yes line.
    let sixColumns = " Quick\n safety\n\n check:\n Is\n this a\n proje\n ct you\n creat\n ed or\n one\n you\n trust?\n (Like\n your\n own\n code,\n a well\n -known\n open\n source\n proje\n ct, or\n work\n from\n your\n team).\n If\n not,\n take a\n\n moment\n to\n review\n\n what's\n in\n this\n folder\n\n first.\n\n Claude\n Code'\n ll be\n able\n to\n read,\n edit,\n and ex\n ecute\n files\n here.\n\n Securi\n ty\n guide\n\n ❯ No,\n   exit\n\n Enter\n to con\n firm ·\n Esc\n to\n cancel"
    #expect(isTrustPrompt(sixColumns))
    // The live screen of that tile is ~6 rows: the footer only. After a trust the scrollback
    // still holds the dialog while the live screen shows Claude Code's own UI.
    #expect(isTrustPrompt(sixColumns, visible: " Enter\n to con\n firm ·\n Esc\n to\n cancel"))
    #expect(!isTrustPrompt(sixColumns, visible: " ▐▛███▛█\n❯ [BOSS\n  ] STA\n  RT:"))
    #expect(!isTrustPrompt("Quick safety check: is this a project you created or one you trust?"))
    // The bypass-permissions warning also offers "No, exit": arrow down + Return there would accept it.
    #expect(!isTrustPrompt("WARNING: Claude Code running in Bypass Permissions mode\n❯ 1. No, exit\n  2. Yes, I accept"))
}

@Test func recognisesTheTrustDialogFromItsProgramStatusOnly() {
    // Captured from Claude Code 2.1.326 (OSC 7501, msg decoded): the folder-trust dialog, then a tool prompt.
    #expect(isFolderTrustStatus([(state: "blocked", message: "trust this folder")]))
    #expect(isFolderTrustStatus([(state: "idle", message: nil), (state: "blocked", message: "trust this folder")]))
    #expect(!isFolderTrustStatus([(state: "blocked", message: "approve Bash: curl -sI https://example.com")]))
    #expect(!isFolderTrustStatus([(state: "idle", message: nil)]))
    #expect(!isFolderTrustStatus([(state: "working", message: "trust this folder")]))   // only while it blocks
    #expect(!isFolderTrustStatus([(state: "blocked", message: "trust this folder too")]))
    #expect(!isFolderTrustStatus([]))   // cleared, or no report (title reports off)
}

@Test func trustAnswerIsOneArrowDownThenReturn() {
    // "No, exit" is the default; one arrow down lands on "Yes, I trust this folder", a second wraps back.
    #expect(trustAnswerKeys.down == "\u{1b}[B")
    #expect(trustAnswerKeys.confirm == "\r")
}

// MARK: Catalog (rules / skills / MCP viewers)

@Test func parsesPlainQuotedAndFoldedSkillFrontmatter() {
    let folded = parseSkillFrontmatter("---\nname: mole\ndescription: >\n  Clean the Mac\n  with mo.\n---\n# body")
    #expect(folded.name == "mole")
    #expect(folded.description == "Clean the Mac with mo.")
    let quoted = parseSkillFrontmatter("---\nname: xlsx\ndescription: \"Use for \\\"sheets\\\"\"\nlicense: x\n---")
    #expect(quoted.description == "Use for \"sheets\"")
    let plain = parseSkillFrontmatter("---\ndescription: Just text: with colon\n---")
    #expect(plain.name == nil)
    #expect(plain.description == "Just text: with colon")
}

@Test func skillFrontmatterRejectsMissingBlockAndIgnoresBody() {
    #expect(parseSkillFrontmatter("# no frontmatter\nname: fake").name == nil)
    let r = parseSkillFrontmatter("---\nname: a\n---\nname: b\ndescription: body")
    #expect(r.name == "a")
    #expect(r.description == "")
}

@Test func scansSkillFoldersAndSkipsOnesWithoutSkillMd() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("skills-\(UUID())").path
    defer { try? FileManager.default.removeItem(atPath: root) }
    for d in ["b-skill", "a-skill", "empty", ".hidden"] {
        try FileManager.default.createDirectory(atPath: "\(root)/\(d)", withIntermediateDirectories: true)
    }
    try "---\nname: alpha\ndescription: first\n---".write(toFile: "\(root)/a-skill/SKILL.md", atomically: true, encoding: .utf8)
    try "no frontmatter".write(toFile: "\(root)/b-skill/SKILL.md", atomically: true, encoding: .utf8)
    try "---\nname: hidden\n---".write(toFile: "\(root)/.hidden/SKILL.md", atomically: true, encoding: .utf8)
    let r = scanSkills(root: root, source: "user")
    #expect(r.map(\.name) == ["alpha", "b-skill"])   // folder name when frontmatter lacks one
    #expect(r[0].description == "first")
    #expect(scanSkills(root: root + "/missing", source: "user").isEmpty)
}

@Test func pluginRootsOnlyForEnabledInstalledPlugins() {
    let installed = Data("""
    {"plugins":{"pony@m":[{"installPath":"/p/pony"}],"off@m":[{"installPath":"/p/off"}],"bad@m":[{}]}}
    """.utf8)
    let settings = Data(#"{"enabledPlugins":{"pony@m":true,"off@m":false,"bad@m":true}}"#.utf8)
    let r = pluginSkillRoots(installed: installed, settings: settings)
    #expect(r.map(\.plugin) == ["pony"])
    #expect(r.first?.path == "/p/pony/skills")
    #expect(pluginSkillRoots(installed: Data("nope".utf8), settings: settings).isEmpty)
}

@Test func pluginRootsIncludeDisabledWhenAsked() {
    let installed = Data(#"{"plugins":{"pony@m":[{"installPath":"/p/pony"}],"off@m":[{"installPath":"/p/off"}]}}"#.utf8)
    let settings = Data(#"{"enabledPlugins":{"pony@m":true,"off@m":false}}"#.utf8)
    let r = pluginSkillRoots(installed: installed, settings: settings, includeDisabled: true)
    #expect(r.map(\.plugin) == ["off", "pony"])
    #expect(r.map(\.enabled) == [false, true])
    // One non-Bool value keeps the rest; the user-scope install wins; a disabled project-only plugin is left out.
    let inst2 = Data(#"{"plugins":{"a@m":[{"scope":"project","installPath":"/p/old"},{"scope":"user","installPath":"/p/a"}],"proj@m":[{"scope":"project","installPath":"/p/proj"}]}}"#.utf8)
    let r2 = pluginSkillRoots(installed: inst2, settings: Data(#"{"enabledPlugins":{"a@m":true,"x@m":"yes"}}"#.utf8), includeDisabled: true)
    #expect(r2.map(\.path) == ["/p/a/skills"])
    #expect(r2.first?.enabled == true)
}

@Test func skillModePrecedence() {
    func u(_ n: String) -> SkillInfo { SkillInfo(name: n, description: "", source: "user") }
    let user = ["a": "off", "b": "name-only", "c": "user-invocable-only", "d": "off", "e": "name-only",
                "f": "weird", "epic": "off", "cy:sk": "name-only"]
    let boss = ["d": "off", "e": "off", "g": "off", "plan": "off"]
    #expect(skillMode(u("a"), user: user, boss: boss) == .off)
    #expect(skillMode(u("b"), user: user, boss: boss) == .nameOnly)
    #expect(skillMode(u("c"), user: user, boss: boss) == .slashOnly)
    #expect(skillMode(u("d"), user: user, boss: boss) == .off)        // off everywhere beats hidden in Boss
    #expect(skillMode(u("e"), user: user, boss: boss) == .hidden)     // Boss session settings win over name-only
    #expect(skillMode(u("f"), user: user, boss: boss) == .on)         // unknown value
    #expect(skillMode(u("g"), user: user, boss: boss) == .hidden)
    #expect(skillMode(u("z"), user: [:], boss: [:]) == .on)
    #expect(skillMode(SkillInfo(name: "epic", description: "", source: "cy"), user: user, boss: boss) == .on)   // bare key misses plugins
    #expect(skillMode(SkillInfo(name: "sk", description: "", source: "cy"), user: user, boss: boss) == .nameOnly)
    #expect(skillMode(SkillInfo(name: "sk", description: "", source: "cy"), pluginEnabled: false, user: user, boss: boss) == .pluginOff)
    #expect(skillMode(SkillInfo(name: "plan", description: "", source: "boss"), user: ["plan": "off"], boss: boss) == .always)
    #expect(skillMode(u("x"), user: [:], boss: [:]).isOn && !SkillMode.hidden.isOn && SkillMode.nameOnly.isOn)
    #expect(skillOverrides(Data(#"{"skillOverrides":{"a":"off"}}"#.utf8)) == ["a": "off"])
    #expect(skillOverrides(Data("nope".utf8)).isEmpty)
    #expect(skillOverrides(Data(#"{"skillOverrides":{"a":"off","b":3,"c":{"x":1}}}"#.utf8)) == ["a": "off"])   // one odd value keeps the rest
    // Plugin skills by folder or name; synced also under anthropic-skills:; boss:plan can be turned off.
    let epic = SkillInfo(name: "epic-prd", description: "", source: "cy", dir: "epic")
    #expect(skillMode(epic, user: ["cy:epic": "off"], boss: [:]) == .off)
    #expect(skillMode(epic, user: ["cy:epic-prd": "name-only"], boss: [:]) == .nameOnly)
    #expect(skillMode(SkillInfo(name: "docx", description: "", source: "synced"), user: ["anthropic-skills:docx": "off"], boss: [:]) == .off)
    #expect(skillMode(SkillInfo(name: "plan", description: "", source: "boss"), user: ["boss:plan": "off"], boss: [:]) == .off)
}

@Test func parsesMcpListLinesAndIgnoresBanner() {
    let text = """
    Checking MCP server health…

    claude.ai Gmail: https://gmailmcp.googleapis.com/mcp/v1 - ✔ Connected
    context7: npx -y @upstash/context7-mcp@2.1.7 - ✔ Connected
    gemini: https://x.dev/mcp (HTTP) - ✘ Failed to connect — not found
    weird line without separators
    """
    let r = parseMcpList(text)
    #expect(r.map(\.name) == ["claude.ai Gmail", "context7", "gemini"])
    #expect(r[1].target == "npx -y @upstash/context7-mcp@2.1.7")
    #expect(r[0].connected)
    #expect(!r[2].connected)
    #expect(parseMcpList("No MCP servers configured.").isEmpty)
}

// MARK: Import

private let sid = "0ab49288-a888-42a8-abc2-ce6edbdf7db5"

@Test func pastSessionPrefersRenameThenAITitleThenPrompt() {
    let head = """
    {"type":"custom-title","customTitle":"old","sessionId":"x"}
    {"type":"user","isMeta":true,"message":{"role":"user","content":"meta"},"cwd":"/Users/sam/proj"}
    {"type":"user","message":{"role":"user","content":"<command-name>/clear</command-name>"}}
    {"type":"user","message":{"role":"user","content":[{"type":"tool_result"}]}}
    {"type":"user","message":{"role":"user","content":"fix the\\nlogin bug"}}
    {"type":"ai-title","aiTitle":"Login fix"}
    {"type":"custom-title","customTitle":"renamed"}
    {"type":"user","message":{"content":"tru
    """
    let d = Date(timeIntervalSince1970: 1000)
    let s = parsePastSession(head: head, id: sid, modified: d)
    #expect(s == PastSession(id: sid, dir: "/Users/sam/proj", title: "renamed", lastActivity: d))
    let noRename = head.replacingOccurrences(of: "custom-title", with: "x").replacingOccurrences(of: "customTitle", with: "y")
    #expect(parsePastSession(head: noRename, id: sid, modified: d)?.title == "Login fix")
    let promptOnly = noRename.replacingOccurrences(of: "aiTitle", with: "z")
    #expect(parsePastSession(head: promptOnly, id: sid, modified: d)?.title == "fix the login bug")
}

@Test func pastSessionNeedsCwdAndSomeTitle() {
    let d = Date()
    #expect(parsePastSession(head: #"{"type":"user","message":{"content":"hi"}}"#, id: sid, modified: d) == nil)
    #expect(parsePastSession(head: #"{"type":"mode","cwd":"/a"}"#, id: sid, modified: d) == nil)
    #expect(parsePastSession(head: "", id: sid, modified: d) == nil)
    #expect(parsePastSession(head: #"{"type":"user","cwd":"rel","message":{"content":"hi"}}"#, id: sid, modified: d) == nil)
}

@Test func sessionIDsMustBeUUIDs() {
    #expect(isValidSessionID(sid))
    #expect(!isValidSessionID("../../etc/passwd"))
    #expect(!isValidSessionID(""))
    #expect(!isValidSessionID(sid + "x"))
}

@Test func recentSessionsReadsNewestFirstAndSkipsJunk() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let proj = home.appendingPathComponent("projects/-a")
    try FileManager.default.createDirectory(at: proj.appendingPathComponent(sid + "/subagents"),
                                            withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    let old = "11111111-1111-1111-1111-111111111111", new = "22222222-2222-2222-2222-222222222222"
    let line = #"{"type":"user","cwd":"/a","message":{"content":"P"}}"#
    for (id, age) in [(old, 500.0), (new, 10.0)] {
        let f = proj.appendingPathComponent(id + ".jsonl")
        try (line + "\n").write(to: f, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: f.path)
    }
    try "{}".write(to: proj.appendingPathComponent("not-a-uuid.jsonl"), atomically: true, encoding: .utf8)
    try "{}".write(to: proj.appendingPathComponent(sid + ".jsonl"), atomically: true, encoding: .utf8)   // empty session
    let list = recentSessions(claudeHome: home)
    #expect(list.map(\.id) == [new, old])
    #expect(mayBeOpenElsewhere(list[0]))
    #expect(!mayBeOpenElsewhere(list[1]))
    #expect(findSession(id: old, claudeHome: home)?.dir == "/a")
    #expect(findSession(id: "../x", claudeHome: home) == nil)
    #expect(recentSessions(claudeHome: home.appendingPathComponent("missing")).isEmpty)
}

@Test func suggestedTeamNamesAreValid() {
    #expect(suggestTeamName("Boss Viewers!") == "boss-viewers")
    #expect(suggestTeamName("  --x__y  ") == "x-y")
    #expect(suggestTeamName("mgr") == "mgr-2")
    #expect(suggestTeamName("日本") == "")
    #expect(isValidTeamName(suggestTeamName(String(repeating: "ab-", count: 20))))
}

@Test func importListFiltersByTitleAndFolder() {
    let now = Date()
    let a = PastSession(id: "a", dir: "/x/claude-boss", title: "Fix the Import sheet", lastActivity: now)
    let b = PastSession(id: "b", dir: "/x/gemini-notes", title: "Résumé café 日本", lastActivity: now)
    #expect(filterSessions([a, b], query: "") == [a, b])
    #expect(filterSessions([a, b], query: "   ") == [a, b])
    #expect(filterSessions([a, b], query: "import") == [a])
    #expect(filterSessions([a, b], query: "IMPORT SH") == [a])
    #expect(filterSessions([a, b], query: "GEMINI") == [b])          // folder name
    #expect(filterSessions([a, b], query: "/x") == [])               // only the last component
    #expect(filterSessions([a, b], query: "CAFÉ") == [b])
    #expect(filterSessions([a, b], query: "日本") == [b])
    #expect(filterSessions([a, b], query: "nope") == [])
    #expect(filterSessions([], query: "x") == [])
}

@Test func importTeamNameComesFromTitle() {
    let p = BossPaths(vault: "/v", user: "Alex", projectsDir: "/p")
    #expect(importTeamName(title: "Fix the Import sheet!", folder: "boss", taken: [], p) == "fix-the-import-sheet")
    #expect(importTeamName(title: "", folder: "Claude Boss", taken: [], p) == "claude-boss")
    #expect(importTeamName(title: "日本語", folder: "日本", taken: [], p) == "imported")
    #expect(importTeamName(title: "mgr", folder: "x", taken: [], p) == "mgr-2")
    let long = importTeamName(title: String(repeating: "abcdef ", count: 11), folder: "x", taken: [], p)
    #expect(long.count == 24 && isValidTeamName(long) && !long.hasSuffix("-"))
    // Collisions with live tiles get -2, -3, trimmed so the suffix still fits.
    #expect(importTeamName(title: "qa", folder: "x", taken: ["qa"], p) == "qa-2")
    #expect(importTeamName(title: "qa", folder: "x", taken: ["qa", "qa-2"], p) == "qa-3")
    #expect(importTeamName(title: "qa", folder: "x", taken: ["other"], p) == "qa")
    let full = String(repeating: "x", count: 24)
    #expect(importTeamName(title: full, folder: "x", taken: [full], p) == String(repeating: "x", count: 22) + "-2")
}

@Test func importTeamNameFitsTheTestPrefix() {
    let p = BossPaths(vault: "/scratch", user: "Alex", projectsDir: "/p", isTest: true)
    let name = importTeamName(title: String(repeating: "y", count: 40), folder: "x", taken: [], p)
    #expect(name.count == 19)
    #expect(isValidTeamName(teamSessionName(name, p), manager: p.managerName))
    #expect(importTeamName(title: "qa", folder: "x", taken: ["test-qa"], p) == "qa-2")
    #expect(importTeamName(title: "qa", folder: "x", taken: ["qa"], p) == "qa")   // prod name, no clash
}

@Test func defaultVaultKeepsMgrNames() {
    let p = BossPaths(vault: "/v", user: "Alex", projectsDir: "/p")
    #expect(p.managerName == "mgr")
    #expect(teamSessionName("qa", p) == "qa")
    #expect(teamPrompt(name: "qa", task: "T", p).contains("session named \"mgr\""))
    #expect(managerPrompt(p).contains("GENERAL MANAGER (\"mgr\")"))
    #expect(!managerPrompt(p).contains("test-"))
    #expect(finishTeamMessage(p).contains("message mgr "))
}

@Test func testVaultUsesOwnNames() {
    let p = BossPaths(vault: "/scratch", user: "Alex", projectsDir: "/p", isTest: true)
    #expect(p.managerName == "mgr-test")
    #expect(teamSessionName("qa", p) == "test-qa")
    #expect(teamSessionName("test-qa", p) == "test-qa")   // never double-prefixed
    let team = teamPrompt(name: "test-qa", task: "T", p)
    #expect(team.contains("session named \"mgr-test\""))
    #expect(!team.contains("\"mgr\""))
    #expect(!team.contains("to mgr ") && !team.contains("message mgr "))
    let mgr = managerPrompt(p)
    #expect(mgr.contains("GENERAL MANAGER (\"mgr-test\")"))
    #expect(mgr.contains("they message you as \"mgr-test\""))
    #expect(mgr.contains("starts with \"test-\""))
    #expect(finishTeamMessage(p).contains("message mgr-test "))
    #expect(!isValidTeamName("mgr-test", manager: p.managerName))
    #expect(isValidTeamName("mgr", manager: p.managerName))
    #expect(suggestTeamName("mgr-test", manager: p.managerName) == "mgr-test-2")
}

@Test func importBriefCarriesTheTeamRules() {
    let b = importBrief(name: "test-x", task: "fix it", BossPaths(vault: "/scratch", user: "Alex", projectsDir: "/p", isTest: true))
    #expect(b.hasPrefix("[BOSS] IMPORTED"))
    #expect(b.contains(needsHumanMarker))
    #expect(b.contains("TEAM MANAGER \"test-x\""))
    #expect(b.contains("fix it"))
    #expect(b.contains("mgr-test"))
    #expect(!b.contains("session named \"mgr\""))
    #expect(!b.contains("\n"))
}

@Test func managerPromptTellsManagerToFlagItself() {
    let m = managerPrompt(BossPaths(vault: "/scratch", user: "Alex", projectsDir: "/p", isTest: false))
    // The marker appears twice: once describing teams, once telling the manager to use it itself.
    #expect(m.components(separatedBy: needsHumanMarker).count == 3)
    #expect(m.contains("When YOU need Alex's answer"))
    #expect(m.contains("Don't use either for FYIs"))
    #expect(m.contains("boss ask --question") && m.contains("ANSWER Q<id>"))
    #expect(!teamPrompt(name: "x", task: "t", BossPaths(vault: "/scratch", user: "Alex", projectsDir: "/p", isTest: false)).contains("When YOU need"))
}

// MARK: Answers

@Test func typedAnswerKeepsPlainAnswers() {
    #expect(typedAnswer("yes") == "yes")
    #expect(typedAnswer("  use the staging DB, not prod  ") == "use the staging DB, not prod")
    #expect(typedAnswer("é ✓ 日本") == "é ✓ 日本")
}

@Test func typedAnswerFlattensKeysThatWouldDriveTheTUI() {
    #expect(typedAnswer("first\nsecond\r\nthird") == "first second  third")
    #expect(typedAnswer("a\u{1B}[Ab\u{03}c\tz") == "a [Ab c z")
}

@Test func typedAnswerRejectsEmpty() {
    #expect(typedAnswer("") == nil)
    #expect(typedAnswer("   ") == nil)
    #expect(typedAnswer("\n\r\t\u{1B}") == nil)
}

// MARK: Terminal font size

@Test func fontSizeStepsAndResets() {
    #expect(TerminalFontSize.apply(.bigger, to: 12) == 13)
    #expect(TerminalFontSize.apply(.smaller, to: 12) == 11)
    #expect(TerminalFontSize.apply(.reset, to: 17) == 12)
    #expect(TerminalFontSize.apply(.reset, to: 9) == TerminalFontSize.standard)
}

@Test func fontSizeClampsAtBothEnds() {
    #expect(TerminalFontSize.apply(.bigger, to: 18) == 18)
    #expect(TerminalFontSize.apply(.smaller, to: 9) == 9)
    #expect(TerminalFontSize.apply(.bigger, to: 17) == 18)
    #expect(TerminalFontSize.apply(.smaller, to: 10) == 9)
}

@Test func fontSizeSanitizesBadStoredValues() {
    // 0 is UserDefaults' "missing key": standard size, not the minimum.
    #expect(TerminalFontSize.sanitize(0) == 12)
    #expect(TerminalFontSize.sanitize(-5) == 12)
    #expect(TerminalFontSize.sanitize(100) == 18)
    #expect(TerminalFontSize.sanitize(3) == 9)
    #expect(TerminalFontSize.sanitize(14) == 14)
    // A step from garbage starts from the sanitized value.
    #expect(TerminalFontSize.apply(.bigger, to: 100) == 18)
    #expect(TerminalFontSize.apply(.smaller, to: 0) == 11)
}

@Test func tileSizeIsOneUnderButNeverBelowMinimum() {
    #expect(TerminalFontSize.tile(13) == 12)
    #expect(TerminalFontSize.tile(12) == 11)
    #expect(TerminalFontSize.tile(18) == 17)
    #expect(TerminalFontSize.tile(10) == 9)
    // At the minimum both tiers are equal rather than leaving the range.
    #expect(TerminalFontSize.tile(9) == 9)
    // Garbage is sanitized first: out-of-range clamps, 0 means "never set" (12).
    #expect(TerminalFontSize.tile(100) == 17)
    #expect(TerminalFontSize.tile(3) == 9)
    #expect(TerminalFontSize.tile(0) == 11)
}

@Test func reloadRunWaitsForQuietAndTimesOut() {
    let t0 = Date(timeIntervalSince1970: 0)
    var run = ReloadRun(sessions: ["mgr", "a", "b"], now: t0)
    #expect(run.label == "RELOAD 0/3")
    #expect(run.step(now: t0, isQuiet: { $0 == "mgr" }) == ["mgr"])
    #expect(run.label == "RELOAD 1/3")
    // Already reloaded sessions are never typed into twice.
    #expect(run.step(now: t0 + 10, isQuiet: { $0 != "b" }) == ["a"])
    #expect(run.label == "RELOAD 2/3" && !run.finished)
    #expect(run.step(now: t0 + 119, isQuiet: { _ in false }).isEmpty)
    #expect(run.step(now: t0 + 120, isQuiet: { _ in false }).isEmpty)
    #expect(run.finished && run.skipped == ["b"] && run.reloaded == 2)
    #expect(run.label == "RELOAD")
    // A session that turns quiet on the timeout tick still gets reloaded.
    var late = ReloadRun(sessions: ["x"], now: t0)
    #expect(late.step(now: t0 + 200, isQuiet: { _ in true }) == ["x"])
    #expect(late.skipped.isEmpty)
    #expect(ReloadRun(sessions: [], now: t0).finished)
}

@Test func gcloudShortErrorTakesLastLineAndCaps() {
    #expect(gcloudShortError("a\n\nERROR: bad grant\n \n") == "ERROR: bad grant")
    #expect(gcloudShortError("") == "failed")
    #expect(gcloudShortError(String(repeating: "x", count: 500)).count == 121)
}

@Test func gridShapeGrowsWithTiles() {
    for (n, s) in [(0, (2, 2)), (4, (2, 2)), (5, (3, 2)), (6, (3, 2)), (7, (3, 3)), (9, (3, 3)), (10, (4, 3)), (12, (4, 3)), (13, (5, 3)), (15, (5, 3))] {
        #expect(gridShape(n) == s)
        #expect(gridShape(n).cols * gridShape(n).rows >= n)
    }
}

@Test func mascotScenesDifferAcrossSlotsAndRotate() {
    for epoch in [-3, 0, 1, 7] {
        #expect(Set((0..<3).map { mascotScene(slot: $0, epoch: epoch, count: 12) }).count == 3)
        #expect((0..<14).allSatisfy { (0..<12).contains(mascotScene(slot: $0, epoch: epoch, count: 12)) })
    }
    #expect(mascotScene(slot: 0, epoch: 0, count: 5) != mascotScene(slot: 0, epoch: 1, count: 5))
}

// MARK: ask-run

@Test func askRunMasksSecretsAndFlattens() {
    let raw = "ok\nAuthorization: Bearer abc123def456ghi\nexport GITHUB_TOKEN=ghp_abcdefghijklmnopqrstuvwx\nkey sk-ant-api03-abcdefghijklmnop\n\u{1B}[31mred"
    let m = runResultMessage(id: "r1", exit: 1, output: raw)
    #expect(!m.contains("\n") && !m.contains("\u{1B}"))
    #expect(!m.contains("abc123def456") && !m.contains("ghp_abc") && !m.contains("sk-ant-api03"))
    #expect(m.hasPrefix("[BOSS] RUN RESULT r1: exit 1 — ok ⏎ "))
}

@Test func askRunKeepsTailWithinCap() {
    let out = String(repeating: "a b ", count: 3000) + "THE END"
    let f = flattenOutput(out)
    #expect(f.hasSuffix("THE END") && f.count <= askRunOutputCap + 2)
    #expect(runResultMessage(id: "r2", exit: 0, output: "  ") == "[BOSS] RUN RESULT r2: exit 0")
}

@Test func statusLineCarriesModelName() throws {
    let j = #"{"session_id":"s","model":{"id":"claude-sonnet-5-5","display_name":"Sonnet 5.5"}}"#
    #expect(try JSONDecoder().decode(StatusLine.self, from: Data(j.utf8)).model?.display_name == "Sonnet 5.5")
    #expect(try JSONDecoder().decode(StatusLine.self, from: Data(#"{"session_id":"s"}"#.utf8)).model == nil)
}

@Test func parsesWaitingField() {
    let r = parseTasks("""
    - [?] a | t | /d | waiting: Alex - decide who owns the fix
    - [?] b | t | /d | waiting: team-x
    - [?] c | t | /d
    - [?] d | | | waiting: Ann - pick a | b
    - [?] e | t | /d | bogus
    - [?] f | t | /d | waiting:
    """)
    #expect(r.badLines == [5, 6])
    #expect(r.items.map(\.title) == ["a", "b", "c", "d"])
    #expect(r.items[0].waiting == Waiting(who: "Alex", what: "decide who owns the fix"))
    #expect(r.items[1].waiting == Waiting(who: "team-x", what: ""))
    #expect(r.items[2].waiting == nil)
    #expect(r.items[3].waiting?.what == "pick a | b")
}

@Test func resumeAndAnswerMessages() {
    let t = parseTasks("- [ ] x\n- [?] Fix it | t").items[1]
    #expect(resumeMessage(t) == "[BOSS] RESUME task 2: Fix it")
    #expect(answerMessage(t, "use A\nnow") == "[BOSS] ANSWER task 2 \"Fix it\": use A now")
    #expect(answerMessage(t, "a\r\nb\tc") == "[BOSS] ANSWER task 2 \"Fix it\": a  b c")
}

/// START replaces a live manager; it asks first only when a reply is in progress.
@Test func startConfirmsOnlyMidTurn() {
    #expect(startNeedsConfirm(.working, pendingPermissions: 0))
    #expect(startNeedsConfirm(.idle, pendingPermissions: 1))
    #expect(!startNeedsConfirm(.idle, pendingPermissions: 0))
    #expect(!startNeedsConfirm(.asking("q"), pendingPermissions: 0))
    #expect(!startNeedsConfirm(.needsYou("d"), pendingPermissions: 0))
    #expect(!startNeedsConfirm(.starting, pendingPermissions: 0))
    #expect(!startNeedsConfirm(.exited, pendingPermissions: 0))
}

/// While a login runs the cell is CANCEL, so a closed browser never leaves it stuck.
@Test func gcloudButtonIsCancelWhileBusy() {
    #expect(gcloudButtonLabel(busy: "1/2", ok: true) == "CANCEL GCLOUD 1/2")
    #expect(gcloudButtonLabel(busy: nil, ok: true) == "GCLOUD AUTH ●")
    #expect(gcloudButtonLabel(busy: nil, ok: false) == "GCLOUD AUTH ○")
    #expect(gcloudButtonLabel(busy: nil, ok: nil) == "GCLOUD AUTH")
    #expect(gcloudLoginTimeout <= 300)
}

@Test func nextMascotSceneCyclesAndNeverRepeats() {
    #expect(nextMascotScene(after: 0, count: 12) == 1)
    #expect(nextMascotScene(after: 11, count: 12) == 0)
    #expect((0..<12).allSatisfy { nextMascotScene(after: $0, count: 12) != $0 })
    var seen: Set<Int> = [], cur = 0
    for _ in 0..<12 { seen.insert(cur); cur = nextMascotScene(after: cur, count: 12) }
    #expect(seen.count == 12)
}

@Test func failedSendToManagerTurnsTileRed() throws {
    func ev(to: String, success: Bool, tool: String = "SendMessage") throws -> HookPayload {
        let j: JSONValue = .object(["session_id": .string("s"), "hook_event_name": .string("PostToolUse"), "tool_name": .string(tool),
            "tool_input": .object(["to": .string(to), "message": .string("x")]),
            "tool_response": .object(["success": .bool(success),
                "message": .string("No agent named '\(to)' is reachable.\nCheck the spelling, or use the agent ID from a background agent's spawn result.")])])
        return try JSONDecoder().decode(HookPayload.self, from: JSONEncoder().encode(j))
    }
    #expect(managerUnreachable(try ev(to: "mgr-test", success: false), manager: "mgr-test") == "Can't reach mgr-test: No agent named 'mgr-test' is reachable.")
    #expect(managerUnreachable(try ev(to: "mgr-test", success: true), manager: "mgr-test") == nil)
    #expect(managerUnreachable(try ev(to: "other-team", success: false), manager: "mgr-test") == nil)
    #expect(managerUnreachable(try ev(to: "mgr-test", success: false, tool: "Bash"), manager: "mgr-test") == nil)
}

@Test func trustTextInHistoryDoesNotMatchALaterDialog() {
    let trust = "Quick safety check\n❯ No, exit\nEnter to confirm · Esc to cancel\n"
    let mcp = "New MCP server found in .mcp.json: demo\n❯ 1. Use this and all future MCP servers\n  2. Continue without\nEnter to confirm · Esc to cancel"
    #expect(!isTrustPrompt(trust + mcp, visible: "Enter to confirm · Esc to cancel"))   // another dialog is live
    #expect(isTrustPrompt(mcp + "\n" + trust, visible: "Esc to cancel"))                  // trust is the live one
    #expect(isTrustPrompt(trust + trust, visible: "Esc to cancel"))                       // a redraw of the same dialog
    #expect(showsDialog(" Enter\n to con\n firm ·\n Esc\n to\n cancel") && !showsDialog("❯ ok\n esc to interrupt"))
}

@Test func trustScanOf400RowsHoldsTheDialogAtThreeColumnsPerRow() {
    // F2: the narrowest captured dialog (~6 grid columns) is ~70 lines. Rewrapped at 3 terminal
    // columns it is still well under the 400-row trust read, heading included.
    let text = " Quick safety check: Is this a project you created or one you trust? (Like your own code, a well-known open source project, or work from your team). If not, take a moment to review what's in this folder first. Claude Code'll be able to read, edit, and execute files here. Security guide ❯ No, exit Enter to confirm · Esc to cancel"
    let chars = Array(text)
    let rows = stride(from: 0, to: chars.count, by: 3).map { (text: String(chars[$0..<min($0 + 3, chars.count)]), isWrapped: false) }
    #expect(rows.count < 400)
    #expect(isTrustPrompt(joinScreenRows(rows, limit: 400), visible: "Esc to\ncancel"))
}

@Test func trustDialogOpenPrefersTheReportOverTheScreen() {
    // 2.1.326: the report decides, the screen is never read.
    #expect(trustDialogOpen(reported: true, blocked: true, startedAgo: 0.3) { false })
    #expect(!trustDialogOpen(reported: true, blocked: false, startedAgo: 30) { Issue.record("screen read"); return true })
    // No report this launch (2.1.317-2.1.325, or not yet): the screen, from 2 s.
    #expect(!trustDialogOpen(reported: false, blocked: false, startedAgo: 1) { Issue.record("screen read"); return true })
    #expect(trustDialogOpen(reported: false, blocked: false, startedAgo: 3) { true })
    #expect(!trustDialogOpen(reported: false, blocked: false, startedAgo: 3) { false })
}

@Test func trustKeysReadTheCursorOnlyOnARedTile() {
    let both = [trustAnswerKeys.down, trustAnswerKeys.confirm]
    #expect(trustKeys(visible: "", awaiting: false) == both)   // fresh prompt: cursor on the default
    #expect(trustKeys(visible: " ❯ No,\n   exit\n   Yes, I trust", awaiting: true) == both)
    #expect(trustKeys(visible: "   No, exit\n ❯ Yes, I trust this folder", awaiting: true) == [trustAnswerKeys.confirm])
    #expect(trustKeys(visible: "❯ 2. Yes, I trust", awaiting: true) == [trustAnswerKeys.confirm])
    #expect(trustKeys(visible: " Enter\n to con\n firm ·\n Esc", awaiting: true) == nil)   // cursor off screen: stay red
}
