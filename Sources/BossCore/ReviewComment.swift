import Foundation

/// A note the user sent about one review item, and where it went (a team tile or the manager).
public struct ReviewComment: Codable, Equatable, Sendable {
    public let text: String
    public let to: String
    public let at: Date
    public init(text: String, to: String, at: Date) { self.text = text; self.to = to; self.at = at }
}

/// Sent comments per review item path, newest last.
public typealias ReviewComments = [String: [ReviewComment]]

public let reviewCommentKeep = 5

/// The line typed into a tile. To the team itself, or (its tile not running) to the manager
/// with the team name so it can respawn the team or route the note. Nil: nothing to send.
public func reviewCommentMessage(path: String, text: String, team: String, user: String, toManager: Bool) -> String? {
    guard let note = typedAnswer(text), let path = typedAnswer(path), let team = typedAnswer(team) else { return nil }
    if toManager {
        return "[BOSS] REVIEW COMMENT from \(user) for team \"\(team)\" (its tile is not running; respawn it with this note or route it) on \(path): \(note)"
    }
    // Self-explaining: teams started before this message existed have no prompt line for it.
    return "[BOSS] REVIEW COMMENT from \(user) on \(path) (an item you listed; act on it: fix, redo or answer, then log it): \(note)"
}

/// Appends `c` under `path`, keeping the last `reviewCommentKeep`.
public func addReviewComment(_ c: ReviewComment, path: String, to all: inout ReviewComments) {
    precondition(path.hasPrefix("/"))
    all[path, default: []].append(c)
    all[path] = Array(all[path]!.suffix(reviewCommentKeep))
    assert(all[path]!.count <= reviewCommentKeep)
}

/// Missing or unreadable file: no history (it is a convenience, never worth an error).
public func loadReviewComments(_ url: URL) -> ReviewComments {
    guard let d = try? Data(contentsOf: url) else { return [:] }
    let dec = JSONDecoder()
    dec.dateDecodingStrategy = .iso8601
    return (try? dec.decode(ReviewComments.self, from: d)) ?? [:]
}

public func saveReviewComments(_ all: ReviewComments, to url: URL) throws {
    let enc = JSONEncoder()
    enc.dateEncodingStrategy = .iso8601
    enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    try enc.encode(all).write(to: url, options: .atomic)
}
