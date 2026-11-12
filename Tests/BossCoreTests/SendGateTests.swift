import Foundation
import Testing
@testable import BossCore

@Test func sendGateDedupesAndClearsOnReply() {
    var g = SendGate()
    let t0 = Date(timeIntervalSince1970: 1000)
    #expect(g.status("a", now: t0) == .none)
    let r1 = g.send("a", message: "RESUME a", busy: false, at: t0)
    #expect(r1)
    #expect(g.status("a", now: t0) == .sent)
    // Same RESUME again inside the window: refused. Another key or message: allowed.
    let r2 = g.send("a", message: "RESUME a", busy: false, at: t0 + 30)
    #expect(!r2)
    let r3 = g.send("b", message: "RESUME b", busy: false, at: t0 + 1)
    #expect(r3)
    // Manager activity before our line was submitted (its ongoing turn) does not clear.
    g.managerActed(at: t0 + 2)
    #expect(g.status("a", now: t0 + 2) == .sent)
    g.promptSubmitted(at: t0 + 3)
    g.managerActed(at: t0 + 4)
    #expect(g.status("a", now: t0 + 4) == .none)
    let r4 = g.send("a", message: "RESUME a", busy: false, at: t0 + 5)
    #expect(r4)
}

@Test func sendGateQueuedWhenBusyAndExpires() {
    var g = SendGate()
    let t0 = Date(timeIntervalSince1970: 1000)
    let r5 = g.send("a", message: "m", busy: true, at: t0)
    #expect(r5)
    #expect(g.status("a", now: t0 + 10) == .queued)
    g.promptSubmitted(at: t0 + 20)
    #expect(g.status("a", now: t0 + 20) == .sent)
    // Never answered: gone after the window, and the same message may be sent again.
    #expect(g.status("a", now: t0 + SendGate.window) == .none)
    let r6 = g.prune(t0 + SendGate.window)
    #expect(r6)
    let r7 = g.prune(t0 + SendGate.window)
    #expect(!r7)
    let r8 = g.send("a", message: "m", busy: false, at: t0 + SendGate.window)
    #expect(r8)
    g.cancel("a")
    #expect(g.status("a", now: t0 + SendGate.window) == .none)
}
