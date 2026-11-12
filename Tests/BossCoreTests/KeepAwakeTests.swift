import Foundation
import Testing
@testable import BossCore

private let t0 = Date(timeIntervalSince1970: 1_000_000)

/// A fake power manager: ids it handed out and still holds, and switches to make calls fail.
private final class FakePower {
    var held: [UInt32: String] = [:]
    var next: UInt32 = 1
    var failCreate: String?
    var failRelease = false
    func keep() -> KeepAwake {
        KeepAwake(create: { type, _ in
            if type == self.failCreate { return (-1, 0) }
            defer { self.next += 1 }
            self.held[self.next] = type
            return (0, self.next)
        }, release: { id in
            if self.failRelease { return -2 }
            self.held[id] = nil
            return 0
        })
    }
}

@Test func holdsBothAssertionsWhileAnyRequestIsOpen() {
    let p = FakePower(), k = p.keep()
    #expect(k.update([.manual]) == nil)
    #expect(Set(p.held.values) == Set(KeepAwake.types) && k.isHeld)
    k.update([.manual, .auto])
    k.update([.auto])                       // one request left: still held, nothing re-created
    #expect(p.held.count == 2 && p.next == 3)
    k.update([])
    #expect(p.held.isEmpty && !k.isHeld)
}

@Test func failedReleaseIsKeptAndRetried() {
    let p = FakePower(), k = p.keep()
    k.update([.manual])
    p.failRelease = true
    k.update([])
    #expect(k.isHeld && p.held.count == 2)  // honest: still held, so the button says so
    p.failRelease = false
    k.update([])                            // the next tick retries
    #expect(!k.isHeld && p.held.isEmpty)
}

@Test func failedCreateHoldsNothingAndReportsTheCode() {
    let p = FakePower(), k = p.keep()
    p.failCreate = KeepAwake.types[1]
    #expect(k.update([.manual]) == -1)
    #expect(!k.isHeld && p.held.isEmpty)    // the first one was rolled back
}

@Test func requestsFollowTheMode() {
    var s = AwakeSetting()
    #expect(s.requests(now: t0, anyWorking: true, afk: true).isEmpty)
    s.mode = .on
    #expect(s.requests(now: t0, anyWorking: false, afk: false) == [.manual])
    s.until = t0 + 60
    #expect(s.requests(now: t0 + 59, anyWorking: false, afk: false) == [.manual])
    #expect(s.requests(now: t0 + 60, anyWorking: false, afk: false).isEmpty && s.expired(now: t0 + 60))
    s = AwakeSetting(mode: .auto)
    #expect(s.requests(now: t0, anyWorking: false, afk: false).isEmpty)
    #expect(s.requests(now: t0, anyWorking: true, afk: false) == [.auto])
    #expect(s.requests(now: t0, anyWorking: false, afk: true) == [.auto])
}

@Test func labelShowsModeAndTimeLeft() {
    #expect(AwakeSetting().label(held: false, now: t0) == "AWAKE OFF")
    #expect(AwakeSetting(mode: .on).label(held: true, now: t0) == "AWAKE ON")
    #expect(AwakeSetting(mode: .on, until: t0 + 102 * 60).label(held: true, now: t0) == "AWAKE 1:42")
    #expect(AwakeSetting(mode: .on, until: t0 + 10).label(held: true, now: t0) == "AWAKE 0:01")
    #expect(AwakeSetting(mode: .auto).label(held: false, now: t0) == "AWAKE AUTO")
    #expect(AwakeSetting(mode: .auto).label(held: true, now: t0) == "AWAKE AUTO·ON")
}

@Test func awakeSurvivesStateRoundTripAndJunkReadsAsOff() throws {
    var s = SavedState()
    s.awake = AwakeSetting(mode: .on, until: t0, last: .auto)
    let back = try JSONDecoder().decode(SavedState.self, from: JSONEncoder().encode(s))
    #expect(back.awake == s.awake && back.skipped == 0)
    let old = try JSONDecoder().decode(SavedState.self, from: Data("{}".utf8))
    #expect(old.awake == AwakeSetting())    // files from before 0.10.x: OFF
    let junk = try JSONDecoder().decode(SavedState.self, from: Data(#"{"awake": {"mode": "always"}}"#.utf8))
    #expect(junk.awake.mode == .off)
}

/// The real IOKit path: what `pmset -g assertions` shows is what we hold.
@Test func realAssertionsAreTakenAndReleased() throws {
    let name = "BossCoreTests keep awake \(UUID().uuidString.prefix(8))"
    let k = KeepAwake(name: name)
    #expect(k.update([.manual]) == nil)
    #expect(try pmsetCount(name) == 2)
    k.update([])
    #expect(try pmsetCount(name) == 0)
}

private func pmsetCount(_ name: String) throws -> Int {
    let p = Process(), out = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
    p.arguments = ["-g", "assertions"]
    p.standardOutput = out
    try p.run()
    let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    p.waitUntilExit()
    return text.components(separatedBy: "\"\(name)\"").count - 1
}
