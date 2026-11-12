import Foundation
import Testing
@testable import BossCore

@Test func bossStateStampsOnlyOnChange() throws {
    var s = BossState()
    let t0 = Date(timeIntervalSince1970: 0)
    s.update(afk: false, remote: false, dayClosed: false, now: t0)
    #expect(s.afkSince == nil && s.remoteSince == nil && s.dayClosedSince == nil)   // nothing changed
    s.update(afk: true, remote: false, dayClosed: false, now: t0)
    #expect(s.afk && s.afkSince == "1970-01-01T00:00:00Z")
    s.update(afk: true, remote: true, dayClosed: false, now: t0 + 60)
    #expect(s.afkSince == "1970-01-01T00:00:00Z" && s.remoteSince == "1970-01-01T00:01:00Z")
    // The mgr prompt and email-watch read these exact keys.
    let keys = try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]
    #expect(Set(keys.keys).isSuperset(of: ["afk", "remote", "dayClosed", "afkSince", "remoteSince"]))
}
