import Foundation

/// `boss ask-run`: the manager asks the user to run a command; the user clicks RUN in a popup.
public struct AskRunRequest: Codable, Sendable {
    public let cmd: String
    public let why: String
    public let interactive: Bool
    public init(cmd: String, why: String, interactive: Bool) { self.cmd = cmd; self.why = why; self.interactive = interactive }
}

public let askRunTimeout: TimeInterval = 300
/// `--interactive`: how long to wait for the user to finish in the Terminal window (logins take a while).
public let askRunTerminalTimeout: TimeInterval = 3600
public let askRunOutputCap = 4096
public let askRunMaxCmd = 20_000
public let askRunMaxQueue = 5

private let secretPatterns: [String] = [
    #"(?i)\b(authorization|api[_-]?key|secret|token|password|passwd|pwd)(["']?\s*[:=]\s*["']?)(bearer\s+)?[^\s"',;]+"#,
    #"(?i)bearer\s+[A-Za-z0-9._~+/=-]{8,}"#,
    #"\b(sk|pk|rk)-[A-Za-z0-9_-]{16,}"#,
    #"\b(ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}"#,
    #"\bxox[abprs]-[A-Za-z0-9-]{10,}"#,
    #"\bAKIA[0-9A-Z]{16}\b"#,
    #"\bAIza[0-9A-Za-z_-]{30,}"#,
    #"\bya29\.[A-Za-z0-9._-]{20,}"#,
    #"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]*"#,
    #"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(-----END [A-Z ]*PRIVATE KEY-----|$)"#,
    #"\b[A-Fa-f0-9]{40,}\b"#,
    #"\b[A-Za-z0-9+/_-]{48,}={0,2}"#,
]

/// Replaces anything that looks like a credential with `[masked]`. Heuristic, not a guarantee.
public func maskSecrets(_ text: String) -> String {
    var out = text
    for p in secretPatterns {
        guard let re = try? NSRegularExpression(pattern: p) else { continue }
        out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out),
                                          withTemplate: p.hasPrefix("(?i)\\b(authorization") ? "$1$2[masked]" : "[masked]")
    }
    return out
}

/// Keeps the tail (errors come last), drops control characters (output must never inject
/// keystrokes into the manager's terminal), and flattens lines: Enter would submit the message.
public func flattenOutput(_ raw: String, cap: Int = askRunOutputCap) -> String {
    var s = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    s = String(s.unicodeScalars.filter { $0 == "\n" || $0 == "\t" || !CharacterSet.controlCharacters.contains($0) })
    s = maskSecrets(s)
    if s.count > cap { s = "…" + String(s.suffix(cap)) }
    let lines = s.split(separator: "\n", omittingEmptySubsequences: true).map { $0.trimmingCharacters(in: .whitespaces) }
    return lines.joined(separator: " ⏎ ")
}

public func runResultMessage(id: String, exit: Int32, output: String?) -> String {
    let head = "[BOSS] RUN RESULT \(id): exit \(exit)"
    guard let output, case let body = flattenOutput(output), !body.isEmpty else { return head }
    return head + " — " + body
}

public func runCancelledMessage(id: String) -> String { "[BOSS] RUN CANCELLED \(id)" }
