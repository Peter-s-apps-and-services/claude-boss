import Foundation

/// The fields we use from Claude Code hook payloads (all events share one shape;
/// absent fields are nil).
public struct HookPayload: Decodable, Sendable {
    public let session_id: String
    public let hook_event_name: String
    public let cwd: String?
    public let notification_type: String?
    public let message: String?
    public let last_assistant_message: String?
    /// UserPromptSubmit only: the submitted text.
    public let prompt: String?
    public let tool_name: String?
    public let agent_id: String?
    public let tool_input: JSONValue?
    /// PostToolUse only: the tool's result (SendMessage: {success, message}).
    public let tool_response: JSONValue?
    public let permission_suggestions: JSONValue?
}

/// Whether an event shows the main agent got past any dialog. Inside a subagent the
/// payload carries agent_id; its tool use says nothing about a dialog the main agent shows.
public func clearsDialog(_ p: HookPayload) -> Bool {
    p.agent_id == nil && ["UserPromptSubmit", "PostToolUse", "Stop"].contains(p.hook_event_name)
}

/// A team's SendMessage to the manager came back undelivered (Dana's "No agent named 'mgr'"):
/// returns the tile's red reason. Teams only report this in chat, so the tile would stay IDLE.
public func managerUnreachable(_ p: HookPayload, manager: String) -> String? {
    precondition(!manager.isEmpty)
    guard p.hook_event_name == "PostToolUse", p.tool_name == "SendMessage",
          case .object(let input)? = p.tool_input, input["to"] == .string(manager),
          case .object(let r)? = p.tool_response, r["success"] == .bool(false) else { return nil }
    let why: String
    if case .string(let m)? = r["message"] { why = m.split(separator: "\n").first.map(String.init) ?? m } else { why = "not delivered" }
    return "Can't reach \(manager): \(why)"
}

public enum TileState: Equatable, Sendable {
    case starting
    case working
    case idle
    /// A dialog or permission is blocking the session.
    case needsYou(String)
    /// The team ended a turn with NEEDS-HUMAN: a question only the user can answer.
    /// Unlike a dialog, its background agents keep working, so tool activity must not clear it.
    case asking(String)
    case exited

    public var label: String {
        switch self {
        case .starting: return "STARTING"
        case .working: return "WORKING"
        case .idle: return "IDLE"
        case .needsYou, .asking: return "NEEDS YOU"
        case .exited: return "EXITED"
        }
    }

    public var isNeedsYou: Bool {
        switch self {
        case .needsYou, .asking: return true
        default: return false
        }
    }

    /// The text shown in the red box, if any.
    public var reason: String? {
        switch self {
        case .needsYou(let r), .asking(let r): return r
        default: return nil
        }
    }
}

/// The marker team sessions are told to put in their final message when only
/// The user can unblock them. Idle alone is not "needs you": a team that finished
/// and reported to the manager is idle, and flashing it red would be noise.
public let needsHumanMarker = "NEEDS-HUMAN:"

/// Pure tile state machine. PermissionRequest is handled by the server
/// (it holds the HTTP request open), so it never reaches here.
public func nextState(_ current: TileState, event: HookPayload) -> TileState {
    precondition(!event.session_id.isEmpty)
    switch event.hook_event_name {
    case "UserPromptSubmit":
        // A new turn: the user (or mgr relaying them) answered. Teams repeat the marker each
        // turn until answered, so a turn started by something else re-raises it.
        return .working
    case "PreToolUse", "PostToolUse":
        if case .asking = current { return current }   // background agents still running
        return .working
    case "Stop":
        let last = event.last_assistant_message ?? ""
        if let r = last.range(of: needsHumanMarker) {
            let reason = last[r.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            return .asking(reason.isEmpty ? "Needs your input" : String(reason.prefix(300)))
        }
        return .idle
    case "Notification":
        switch event.notification_type {
        case "permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input":
            return .needsYou(event.message ?? "Needs your input")
        default:
            // idle_prompt, auth_success, agent_completed...: informational only.
            return current
        }
    case "SessionEnd":
        return .exited
    default:
        // Unknown events must not change state: newer Claude Code versions add events.
        return current
    }
}

public enum PermissionChoice: Sendable { case allow, deny, always }

/// Builds the PermissionRequest hook response body.
/// `always` passes Claude Code's own suggested rules back as updatedPermissions,
/// which is what its "don't ask again" option does in the terminal.
/// `updatedInput`: replaces the tool's input on allow (AskUserQuestion answered by click).
public func permissionResponse(_ choice: PermissionChoice, suggestions: JSONValue?, updatedInput: JSONValue? = nil) -> Data {
    var decision: [String: JSONValue]
    switch choice {
    case .allow:
        decision = ["behavior": .string("allow")]
    case .deny:
        decision = ["behavior": .string("deny"), "message": .string("Denied in Claude Boss.")]
    case .always:
        decision = ["behavior": .string("allow")]
        if case .array(let rules)? = suggestions, !rules.isEmpty {
            decision["updatedPermissions"] = .array(rules)
        }
    }
    if let updatedInput, choice != .deny { decision["updatedInput"] = updatedInput }
    let body: JSONValue = .object([
        "hookSpecificOutput": .object([
            "hookEventName": .string("PermissionRequest"),
            "decision": .object(decision),
        ]),
    ])
    let data = try! JSONEncoder().encode(body)   // encoding a JSONValue tree cannot fail
    assert(!data.isEmpty)
    return data
}

/// The parts of the status-line JSON we read.
public struct StatusLine: Decodable, Sendable {
    public struct Window: Decodable, Sendable {
        public let used_percentage: Double?
        public let resets_at: Double?
    }
    public struct Limits: Decodable, Sendable {
        public let five_hour: Window?
        public let seven_day: Window?
    }
    public struct Cost: Decodable, Sendable { public let total_cost_usd: Double? }
    public struct Model: Decodable, Sendable { public let display_name: String? }
    public let model: Model?
    public let session_id: String?
    public let rate_limits: Limits?
    public let cost: Cost?
}

/// Turns the user's answer to a NEEDS-HUMAN question into one line that is safe to type.
/// Newlines would press Enter mid-answer and control characters (Esc, Ctrl-C) would drive
/// the TUI instead of typing, so both become spaces. Nil means there is nothing to send.
public func typedAnswer(_ raw: String) -> String? {
    let flat = String(raw.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? " " : Character($0) })
    let line = flat.trimmingCharacters(in: .whitespaces)
    guard !line.isEmpty else { return nil }
    assert(!line.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) })
    return line
}
