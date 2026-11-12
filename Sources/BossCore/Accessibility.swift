import Foundation

/// What VoiceOver reads for a tile: "Team 3, api-fix" as the label, then the state, the
/// reason when it needs you, and the task as the value. Upper-case labels read letter by
/// letter in some voices, so the state is lower-cased.
public func tileAccessibility(index: Int, name: String, state: String, reason: String?, task: String) -> (label: String, value: String) {
    precondition(index >= 1)
    let parts = [state.lowercased(), reason ?? "", task.isEmpty ? "" : String(localized: "task: \(task)")].filter { !$0.isEmpty }
    return (String(localized: "Team \(index), \(name)"), parts.joined(separator: ", "))
}

/// Spoken once when a tile turns red. Short: the reason can be a paragraph, so only its first line.
public func needsYouAnnouncement(name: String, reason: String?) -> String {
    let first = reason?.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
    let text = first.isEmpty ? String(localized: "\(name) needs you") : String(localized: "\(name) needs you: \(first)")
    return text.count > 160 ? String(text.prefix(159)) + "…" : text
}

/// Keyboard cycling between terminals (manager first, then tiles): the one after or before
/// `current`, wrapping. No current terminal starts at the first (forward) or last (back).
public func cycledIndex(from current: Int?, count: Int, forward: Bool) -> Int {
    precondition(count > 0)
    guard let c = current, (0..<count).contains(c) else { return forward ? 0 : count - 1 }
    let next = (c + (forward ? 1 : count - 1)) % count
    assert((0..<count).contains(next))
    return next
}
