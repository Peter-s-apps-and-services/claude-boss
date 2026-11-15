import Foundation

/// What Claude Code's prompt box holds, read from the screen.
public enum PromptBox: Equatable, Sendable { case notFound, empty, draft }

/// `rows`: the visible screen, with dim cells blanked (the empty box shows a dim placeholder).
/// The box is a `❯` row right under a `────` rule, up to the next rule. With `--name` (every
/// Boss session) the top rule carries the name, `──── mgr ─`.
public func promptBox(rows: [String]) -> PromptBox {
    let rows = rows.map { $0.replacingOccurrences(of: "\0", with: " ") }   // unwritten cells
    func isRule(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        return t.count >= 10 && t.allSatisfy { $0 == "─" }
    }
    func isTopRule(_ s: String) -> Bool {
        isRule(s) || s.trimmingCharacters(in: .whitespaces).hasPrefix(String(repeating: "─", count: 10))
    }
    guard let start = rows.indices.last(where: { i in
        i > 0 && isTopRule(rows[i - 1]) && rows[i].trimmingCharacters(in: .whitespaces).hasPrefix("❯")
    }), let end = rows[start...].firstIndex(where: isRule) else { return .notFound }
    let text = rows[start..<end].joined(separator: "\n")
        .trimmingCharacters(in: .whitespaces).dropFirst()   // the ❯
    return text.contains { !$0.isWhitespace } ? .draft : .empty
}

/// Bytes the terminal view sends on its own (focus, mouse, replies to queries), not keys the user hit.
public func isTyping(_ b: [UInt8]) -> Bool {
    guard b.count > 2, b[0] == 0x1b else { return !b.isEmpty }
    if b[1] == UInt8(ascii: "]") || b[1] == UInt8(ascii: "P") { return false }   // OSC / DCS replies
    guard b[1] == UInt8(ascii: "[") else { return true }
    if b[2] == UInt8(ascii: "<") || b[2] == UInt8(ascii: "M") { return false }   // mouse
    if b.count == 3, b[2] == UInt8(ascii: "I") || b[2] == UInt8(ascii: "O") { return false }   // focus
    let final = b.last!
    if [UInt8(ascii: "R"), UInt8(ascii: "c"), UInt8(ascii: "n"), UInt8(ascii: "y")].contains(final) { return false }
    if final == UInt8(ascii: "u"), b[2] == UInt8(ascii: "?") { return false }      // kitty flags reply
    return true
}

/// Ctrl+S, legacy or kitty-encoded: Claude Code's chat:stash.
func isStashKey(_ b: [UInt8]) -> Bool { b == [0x13] || b == Array("\u{1b}[115;5u".utf8) }

/// Delivers app messages ([BOSS] lines) into a claude terminal without touching the user's draft.
/// Box empty: type + Enter. Draft in the box: Claude Code's own Ctrl+S stash (keeps text, cursor,
/// mode and pastes), type + Enter, and Claude Code puts the draft back on submit. Keys the user hits
/// meanwhile are held and replayed after. Cannot see the box with a draft, or the user has a stash
/// of his own (Ctrl+S would overwrite it): hold until that clears; `heldSince` drives the badge.
@MainActor
public final class Courier {
    public static let badgeAfter: TimeInterval = 120

    public private(set) var outbox: [String] = []
    public private(set) var delivering = false
    /// When the oldest message started waiting on the user's draft (fallback only).
    public private(set) var heldSince: Date?
    /// Why the outbox is held (no message text); nil when not held. Shown under the badge.
    public private(set) var holdReason: String?
    var heldKeys: [UInt8] = []
    var lastKey = Date.distantPast
    /// The user typed since their last submit, so a box we cannot see may hold their text.
    var dirty = false
    /// The user pressed Ctrl+S since their last submit: their own stash may exist.
    // ponytail: a second Ctrl+S (pop) still counts as stashed; the submit clears it.
    var userStash = false
    /// A Ctrl+S of ours did not clear the box. Never press it again before a submit:
    /// if it stashed after all (slow redraw), a second one would overwrite that stash.
    var stashFailed = false
    /// Our note is typed and not yet finished: a submit now is ours, not the user's.
    var typing = false
    /// Notes we submitted whose UserPromptSubmit has not come yet (a busy claude queues them).
    // ponytail: grows only if a hook never comes; reset() clears it with the process.
    var sent: [String] = []
    /// One hold-retry timer at a time (hooks call flush() all the time).
    var retryPending = false

    let write: ([UInt8]) -> Void
    let screen: () -> PromptBox
    /// Session-level gate: alive, no dialog or permission up.
    let ready: () -> Bool
    let onChange: () -> Void
    /// Hold and release transitions, for boss.log. Never message text.
    let log: (String) -> Void
    /// Scaled down in tests.
    let tick: TimeInterval

    public init(tick: TimeInterval = 1, write: @escaping ([UInt8]) -> Void, screen: @escaping () -> PromptBox,
                ready: @escaping () -> Bool, onChange: @escaping () -> Void = {}, log: @escaping (String) -> Void = { _ in }) {
        self.tick = tick; self.write = write; self.screen = screen; self.ready = ready; self.onChange = onChange; self.log = log
    }

    public var isBusy: Bool { delivering || !outbox.isEmpty }

    public func showsBadge(now: Date = Date()) -> Bool {
        heldSince.map { now.timeIntervalSince($0) >= Self.badgeAfter } ?? false
    }

    public func send(_ text: String) {
        precondition(!text.isEmpty)
        outbox.append(text)
        onChange()
        flush()
    }

    /// A new process: whatever was queued for the old one is stale.
    public func reset() {
        hold(nil, "reset")
        outbox = []; sent = []; heldSince = nil; dirty = false; userStash = false; stashFailed = false
        onChange()
    }

    /// The user's keys. False: held for now (a delivery is in flight), replayed after it.
    public func key(_ b: [UInt8]) -> Bool {
        guard isTyping(b) else { return true }
        if delivering { heldKeys += b; return false }
        lastKey = Date()
        dirty = true
        if isStashKey(b) { userStash = true }
        // His submit pops his stash. Cleared here, not on the hook: a prompt queued to a busy claude
        // reports its submit late, maybe after a new Ctrl+S. Only on a draft: Enter on an empty box
        // submits nothing. An Enter held during a delivery is checked the same way when finish() replays it.
        if b == [0x0d] || b == Array("\u{1b}[13u".utf8), screen() == .draft { userStash = false }
        return true
    }

    /// UserPromptSubmit: the box was submitted (and Claude Code popped any stash).
    /// A note queued to a busy claude reports its submit later, after `delivering`: matched by
    /// text so it never clears the user's stash flag. Queued prompts may arrive joined into one.
    public func promptSubmitted(_ prompt: String? = nil) {
        if let p = prompt {
            var rest = p
            sent.removeAll { t in
                guard let r = rest.range(of: t) else { return false }
                rest.removeSubrange(r); return true
            }
            if rest.allSatisfy(\.isWhitespace), rest.count < p.count { return }   // only our notes
        }
        guard !typing else { return }   // our own note (a held retry types nothing: the user's)
        dirty = false; stashFailed = false
        flush()
    }

    /// The badge's DELIVER NOW: the user vouches the box they cannot see us see is empty. A box read
    /// as a draft still never gets typed into without a stash that cleared it.
    public func deliverNow() {
        log("courier: deliver now (\(outbox.count) queued)")
        dirty = false
        flush()
    }

    public func flush() {
        guard !delivering, !outbox.isEmpty else { return }
        guard ready() else {
            // A dialog or permission, not the user's draft: no badge for it.
            if heldSince != nil { hold(nil, "not ready (dialog or permission)"); heldSince = nil; onChange() }
            return
        }
        delivering = true   // from here the user's keys are held, so the screen cannot change under us
        Task { await deliver() }
    }

    private func pause(_ ticks: Double) async { try? await Task.sleep(for: .seconds(ticks * tick)) }

    private func wait(_ ticks: Double, until ok: () -> Bool) async -> Bool {
        for _ in 0..<Int(ticks * 10) { if ok() { return true }; await pause(0.1) }
        return ok()
    }

    private func deliver() async {
        // A key just sent may not be drawn yet.
        let quiet = Date().timeIntervalSince(lastKey)
        if quiet < 0.3 * tick { await pause(0.3 - quiet / tick) }
        let box = screen()
        if box == .empty { dirty = false }   // seen empty: no draft, whatever keys came before
        let canType = box == .empty || (box == .notFound && !dirty)
        let canStash = box == .draft && !userStash && !stashFailed
        guard ready() else { return await finish(held: false) }
        guard canType || canStash else {
            hold(box == .notFound ? "prompt box not visible and you typed since your last submit"
                 : userStash ? "draft in the box and you have your own Ctrl+S stash"
                 : "draft in the box and an earlier Ctrl+S did not clear it", "box \(box)")
            return await finish(held: true)
        }
        let text = outbox.removeFirst()
        if canStash {
            write([0x13])
            guard await wait(2, until: { screen() == .empty }) else {
                outbox.insert(text, at: 0)   // stash did not clear the box: never type over it
                stashFailed = true
                hold("Ctrl+S did not clear the draft", "box \(box)")
                return await finish(held: true)
            }
        }
        typing = true
        sent.append(text)
        write(Array(text.utf8))
        await pause(0.4)   // Enter apart: in one burst the TUI reads it as part of a paste
        write([0x0d])
        if canStash, await !wait(3, until: { screen() == .draft }) {
            // Restore did not show: an empty box + our stash, so Ctrl+S pops it back.
            if screen() == .empty { write([0x13]); _ = await wait(1, until: { screen() == .draft }) }
        }
        await pause(0.6)   // one message per beat so queued lines never merge
        await finish(held: false)
    }

    /// Logs only transitions (start, reason change, release), never each retry.
    private func hold(_ reason: String?, _ detail: String) {
        guard reason != holdReason else { return }
        log(reason.map { "courier: hold, \($0) (\(detail), \(outbox.count) queued)" } ?? "courier: release (\(detail))")
        holdReason = reason
    }

    private func finish(held: Bool) async {
        if !held { hold(nil, ready() ? "delivered" : "not ready (dialog or permission)") }
        heldSince = held ? (heldSince ?? Date()) : nil
        typing = false
        if !heldKeys.isEmpty { lastKey = Date(); dirty = true }
        // Replay the user's keys; an Enter goes apart from the text before it, as above.
        while let i = heldKeys.firstIndex(of: 0x0d) {
            if i > 0 { write(Array(heldKeys[..<i])); await pause(0.4) }
            if screen() == .draft { userStash = false }   // his submit pops his stash, as in key()
            write([0x0d]); heldKeys.removeFirst(i + 1)
        }
        if !heldKeys.isEmpty { write(heldKeys); heldKeys = [] }
        delivering = false
        onChange()
        if !held { return flush() }
        guard !retryPending else { return }
        retryPending = true
        Task { await pause(1); retryPending = false; flush() }
    }
}
