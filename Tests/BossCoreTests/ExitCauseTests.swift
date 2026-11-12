import Testing
@testable import BossCore

/// Screens end with the literal text Claude Code 2.1.317 prints (from its binary).
private func reason(_ last: String, code: Int32? = 1) -> String {
    exitReason(code: code, screen: "╭────╮\n│ > hello │\n╰────╯\n\(last)\n")
}

@Test func exitReasonNamesKnownClaudeFailures() {
    let cases: [(String, String)] = [
        ("Not logged in · Please run /login", "Not logged in"),
        ("OAuth token revoked · Please run /login", "Not logged in"),
        ("Login expired · Please run /login", "Not logged in"),
        ("Session expired. Please run /login to sign in again.", "Not logged in"),
        ("Failed to authenticate: OAuth token revoked. Please log in again or contact your administrator.", "Not logged in"),
        ("API Error: 401 OAuth token has expired", "Not logged in"),
        ("Invalid API key · Fix external API key", "Invalid API key"),
        ("Your credit balance is too low to access the Anthropic API. Please go to Plans & Billing to upgrade or purchase credits", "Credit balance"),
        ("API Error: 403 This organization has been disabled.", "organization is disabled"),
        ("Usage limit reached · continuing automatically", "Usage limit"),
        ("API Error: Request rejected (429) · this may be a temporary capacity issue.", "Rate limited"),
        ("Unable to connect to API. Check your internet connection", "Cannot reach"),
        ("No conversation found with session ID: 3f2a", "cannot be resumed"),
        ("Error: Session ID 3f2a is already in use.", "already uses this session ID"),
        ("There's an issue with the selected model (opus-9). It may not exist or you may not have access to it.", "model is not available"),
        ("A newer version (2.2.0 or higher) is required to continue.", "too old"),
        ("Claude Code 2.1.0 is older than the minimum version required by your organization (2.1.300).", "too old"),
        ("auto mode is unavailable for your plan", "Auto mode"),
        ("auto mode unavailable for this model", "Auto mode"),
        ("Error: Invalid permission mode 'auto'. Valid modes: default, plan", "Auto mode"),
        ("Remote Control is disabled by your organization's policy. Contact your organization admin for access.", "Remote Control"),
        ("Remote Control is only available with claude.ai subscriptions. Please use `/login` to sign in with your claude.ai account.", "Remote Control"),
        ("Error: You must be logged in to use Remote Control.", "Remote Control"),
    ]
    for (screen, expected) in cases {
        let r = reason(screen)
        #expect(r.contains(expected), "\(screen) -> \(r)")
        #expect(!r.contains("exited with code"), "\(screen) fell through")
    }
}

@Test func exitReasonFallsBackToTheExitCode() {
    #expect(exitReason(code: 127, screen: "zsh: command not found: claude").contains("not found on the login shell's PATH"))
    #expect(exitReason(code: 126, screen: "").contains("not executable"))
    #expect(exitReason(code: nil, screen: "working…").contains("killed by a signal"))
    #expect(reason("Error: something new broke", code: 3) == "claude exited with code 3. Last line: 'Error: something new broke'")
    #expect(exitReason(code: 3, screen: "") == "claude exited with code 3")
    #expect(exitReason(code: 3, screen: "\n  \n╰──╯\n") == "claude exited with code 3")
}

@Test func exitReasonLastLineSkipsAnsiBlanksAndBordersAndIsCapped() {
    let screen = "│ real last words │\n\u{1B}[0m\n   \n╰──────╯\n\u{1B}[2K\n"
    #expect(exitReason(code: 1, screen: screen) == "claude exited with code 1. Last line: 'real last words'")
    let long = String(repeating: "x", count: 300)
    #expect(exitReason(code: 1, screen: long) == "claude exited with code 1. Last line: '\(String(repeating: "x", count: 120))'")
}

@Test func exitReasonOnlyReadsTheLast10Lines() {
    func screen(_ after: Int) -> String {
        "Not logged in · Please run /login\n" + (1...after).map { "line \($0)" }.joined(separator: "\n")
    }
    #expect(exitReason(code: 1, screen: screen(10)) == "claude exited with code 1. Last line: 'line 10'")
    #expect(exitReason(code: 1, screen: screen(9)).hasPrefix("Not logged in"))
}

@Test func startFailureNamesTheFolder() {
    let r = startFailure("posix_spawn failed", dir: "/tmp/gone")
    #expect(r.contains("/tmp/gone") && r.contains("posix_spawn failed"))
}
