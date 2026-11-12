import Foundation
import Testing
@testable import BossCore

private let t0 = Date(timeIntervalSince1970: 0)

@Test func afkToggleBackBeforeDeliverySendsNothing() {
    var d = AfkDelivery()
    d.fresh("mgr", afk: false, now: t0); d.fresh("a", afk: false, now: t0)
    d.set(true, sessions: ["mgr", "a"], now: t0)
    d.set(false, sessions: ["mgr", "a"], now: t0 + 1)   // Peter toggled ON then OFF while busy
    #expect(d.step(now: t0 + 2, isQuiet: { _ in true }).isEmpty)
    #expect(d.pending.isEmpty)
}

@Test func afkDeliversOnlyLatestStateWhenQuiet() {
    var d = AfkDelivery()
    d.set(true, sessions: ["mgr"], now: t0)
    #expect(d.step(now: t0, isQuiet: { _ in false }).isEmpty)   // busy: nothing typed
    d.set(false, sessions: ["mgr"], now: t0 + 1)
    d.set(true, sessions: ["mgr"], now: t0 + 2)
    let sent = d.step(now: t0 + 3, isQuiet: { _ in true })
    #expect(sent.count == 1 && sent[0].name == "mgr" && sent[0].on)   // one message, never ON+OFF+ON
    #expect(d.told["mgr"] == true)
    // Toggled OFF right after: it waits out the gap, then goes alone.
    d.set(false, sessions: ["mgr"], now: t0 + 4)
    #expect(d.step(now: t0 + 4, isQuiet: { _ in true }).isEmpty)
    let off = d.step(now: t0 + 3 + AfkDelivery.gap, isQuiet: { _ in true })
    #expect(off.count == 1 && !off[0].on)
}

@Test func afkOverdueIsNotedOnceAndStaysPending() {
    var d = AfkDelivery()
    d.set(true, sessions: ["a", "b"], now: t0)
    _ = d.step(now: t0, isQuiet: { $0 == "a" })
    #expect(d.overdue(now: t0 + 119).isEmpty)
    #expect(d.overdue(now: t0 + 120) == ["b"])
    #expect(d.overdue(now: t0 + 130).isEmpty)   // noted once
    #expect(d.step(now: t0 + 300, isQuiet: { _ in true }).map(\.name) == ["b"])   // retried on next idle
}

@Test func afkFreshSessionKnowsNothing() {
    var d = AfkDelivery()
    d.set(true, sessions: ["mgr"], now: t0)
    _ = d.step(now: t0, isQuiet: { _ in true })
    d.fresh("mgr", afk: true, now: t0 + 1)   // relaunched manager must hear ON again
    #expect(d.step(now: t0 + 1, isQuiet: { _ in true }).map(\.on) == [true])
    d.fresh("x", afk: false, now: t0)        // fresh with AFK off: nothing to say
    #expect(d.pending["x"] == nil)
    // A session restored on app launch has unknown state: OFF must still be sent.
    var r = AfkDelivery()
    r.set(false, sessions: ["old"], now: t0)
    #expect(r.step(now: t0, isQuiet: { _ in true }).map(\.on) == [false])
}

@Test func noticesReplaceSameKindAndFade() {
    var n = Notices()
    n.post("RELOAD skipped (not idle within 2 min): a", level: .warning, now: t0)
    n.post("RELOAD skipped (not idle within 2 min): b", level: .warning, now: t0 + 1)
    #expect(n.active.count == 1 && n.current?.text.hasSuffix(": b") == true)
    n.post("Cannot read Tasks.md: gone", now: t0 + 2)
    #expect(n.current?.level == .error && n.history.count == 3)
    n.post("Cannot read Tasks.md: gone", now: t0 + 4)   // retried every tick: no new entry
    #expect(n.history.count == 3)
    let faded = n.expire(now: t0 + 61)
    #expect(faded)
    #expect(n.active.map(\.kind) == ["Cannot read Tasks.md"])   // errors stay
    n.clear(prefix: "Cannot read Tasks.md")
    #expect(n.current == nil)
    for i in 0..<25 { n.post("m\(i)", level: .info, now: t0) }
    #expect(n.history.count == Notices.historyLimit && n.history.first?.text == "m24")
    n.dismiss(n.current!.id)
    #expect(n.active.allSatisfy { $0.text != "m24" })
}

@Test func onlyMainAgentEventsClearDialog() throws {
    func payload(_ event: String, agent: String? = nil) throws -> HookPayload {
        var j: [String: String] = ["session_id": "s", "hook_event_name": event]
        j["agent_id"] = agent
        return try JSONDecoder().decode(HookPayload.self, from: JSONEncoder().encode(j))
    }
    #expect(clearsDialog(try payload("PostToolUse")))
    #expect(clearsDialog(try payload("Stop")))
    #expect(!clearsDialog(try payload("PostToolUse", agent: "sub1")))   // a subagent's tool use
    #expect(!clearsDialog(try payload("Notification")))
}
