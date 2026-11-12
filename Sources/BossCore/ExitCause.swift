import Foundation

/// Why a session's claude process ended, for its red box: a known failure on the last
/// screen first, then the exit code. No trailing period: Session adds the ↻/× hint.
/// Patterns are literal text printed by Claude Code 2.1.317 (see ExitCauseTests).
public func exitReason(code: Int32?, screen: String) -> String {
    // ponytail: substring match on the last 10 lines; conversation text quoting an error there
    // can still mislead. Startup errors print at the bottom, so a narrow window loses nothing.
    let lines = screenLines(screen).suffix(10)
    if let known = knownFailure(screen: screen) { return known }
    guard let code else { return "claude was killed by a signal" }
    if code == 127 { return "claude was not found on the login shell's PATH: install it or fix PATH in ~/.zshrc, then ↻" }
    if code == 126 { return "claude is not executable: reinstall it, then ↻" }
    guard let last = lines.last else { return "claude exited with code \(code)" }
    return "claude exited with code \(code). Last line: '\(String(last.prefix(120)))'"
}

/// A known failure printed on the last 10 lines of a still-running session, or nil.
/// Used while `boss spawn` waits: a refused model leaves claude alive at its prompt.
public func knownFailure(screen: String) -> String? {
    let tail = screenLines(screen).suffix(10).joined(separator: "\n").lowercased()
    return exitPatterns.first { $0.0.contains(where: tail.contains) }?.1
}

/// For a process that never started (SwiftTerm's processFailedToStart).
public func startFailure(_ error: String, dir: String) -> String {
    precondition(!dir.isEmpty)
    return "claude could not start in \(dir) (\(error)): check the folder still exists"
}

/// Lowercased substrings, first match wins. Remote Control precedes login: its
/// "sign in with your claude.ai account" errors also mention /login.
private let exitPatterns: [([String], String)] = [
    (["remote control is disabled", "remote control was turned off", "remote control is only available",
      "must be logged in to use remote control"],
     "Remote Control is not available for this account: turn REMOTE off or /login with a claude.ai account, then ↻"),
    (["no conversation found"],
     "The saved conversation is gone, so it cannot be resumed: × and start the team again"),
    (["error: session id"],   // "Error: Session ID <id> is already in use."
     "Another claude process already uses this session ID: close it, then ↻"),
    (["or higher) is required to continue", "older than the minimum version", "or newer is required"],
     "Claude Code is too old: run `claude update` in a terminal, then ↻"),
    (["issue with the selected model", "invalid model name"],
     "The model is not available to this account: pick another model, then ↻"),
    (["auto mode is unavailable", "auto mode unavailable", "auto mode disabled by settings", "invalid permission mode"],
     "Auto mode is unavailable for this account or model: check plan, model and settings, then ↻"),
    (["invalid api key"],
     "Invalid API key: fix ANTHROPIC_API_KEY or apiKeyHelper, then ↻"),
    (["organization has been disabled"],
     "The organization is disabled: ask its admin, then ↻"),
    (["credit balance is too low"],
     "Credit balance is too low: add credits in Plans & Billing, then ↻"),
    (["usage limit reached"],
     "Usage limit reached: ↻ after it resets"),
    (["request rejected (429)", "rate limit exceeded"],
     "Rate limited by the API: wait a minute, then ↻"),
    (["not logged in", "please run /login", "login expired", "oauth token revoked",
      "oauth token has been revoked", "oauth token has expired", "authentication required"],
     "Not logged in: run `claude` in a terminal and /login, then ↻"),
    (["unable to connect to api"],
     "Cannot reach the Anthropic API: check the network or proxy, then ↻"),
]

/// Non-empty screen lines with ANSI escapes and box-drawing borders removed.
/// Terminal rows as screen text, the way a select-all copy reads: a soft-wrapped row continues
/// the line above it, trailing blanks are trimmed, and only the last `limit` lines are kept.
public func joinScreenRows(_ rows: [(text: String, isWrapped: Bool)], limit: Int = 80) -> String {
    precondition(limit > 0)
    var lines: [String] = []
    for row in rows {
        if row.isWrapped, !lines.isEmpty { lines[lines.count - 1] += row.text } else { lines.append(row.text) }
    }
    let trimmed = lines.suffix(limit).map { String($0.reversed().drop(while: { $0 == " " }).reversed()) }
    return trimmed.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
}

private func screenLines(_ screen: String) -> [String] {
    let plain = screen.replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[ -/]*[@-~]", with: "", options: .regularExpression)
    let junk = CharacterSet.whitespacesAndNewlines
        .union(CharacterSet(charactersIn: "\u{2500}"..."\u{257F}"))
        .union(.controlCharacters)
    return plain.split(whereSeparator: \.isNewline)
        .map { $0.trimmingCharacters(in: junk) }
        .filter { !$0.isEmpty }
}
