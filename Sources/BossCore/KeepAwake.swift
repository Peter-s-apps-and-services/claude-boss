import Foundation
import IOKit.pwr_mgt

/// The AWAKE button: OFF, ON (forever or until a time), or AUTO (while a tile works or AFK is on).
public enum AwakeMode: String, Codable, Sendable { case off, on, auto }

/// What state.json keeps, so a relaunch or UPDATE comes back in the same mode.
public struct AwakeSetting: Codable, Equatable, Sendable {
    public var mode: AwakeMode = .off
    /// Timed ON ends here; nil = until switched off.
    public var until: Date?
    /// What a plain click switches back on from OFF.
    public var last: AwakeMode = .on

    public init(mode: AwakeMode = .off, until: Date? = nil, last: AwakeMode = .on) {
        self.mode = mode; self.until = until; self.last = last
    }

    /// Unknown modes in an older or hand-edited file read as OFF, never as ON.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mode = (try? c.decode(AwakeMode.self, forKey: .mode)) ?? .off
        until = try? c.decode(Date.self, forKey: .until)
        last = (try? c.decode(AwakeMode.self, forKey: .last)) ?? .on
    }

    /// A timed ON that has run out.
    public func expired(now: Date) -> Bool { mode == .on && until.map { $0 <= now } ?? false }

    /// Which requests the button makes right now.
    public func requests(now: Date, anyWorking: Bool, afk: Bool) -> Set<KeepAwake.Request> {
        switch mode {
        case .off: return []
        case .on: return expired(now: now) ? [] : [.manual]
        case .auto: return anyWorking || afk ? [.auto] : []
        }
    }

    /// "AWAKE OFF", "AWAKE ON", "AWAKE 1:42" (time left, rounded up), "AWAKE AUTO", "AWAKE AUTO·ON".
    public func label(held: Bool, now: Date) -> String {
        switch mode {
        case .off: return "AWAKE OFF"
        case .auto: return held ? "AWAKE AUTO·ON" : "AWAKE AUTO"
        case .on:
            guard let until else { return "AWAKE ON" }
            let m = max(0, Int((until.timeIntervalSince(now) / 60).rounded(.up)))
            return "AWAKE \(m / 60):" + String(format: "%02d", m % 60)
        }
    }
}

/// Same as `caffeinate -i -d`: native IOKit assertions that stop idle system and display sleep.
/// The OS drops them if the app dies, so a crash never leaves the Mac stuck awake. A closed
/// lid on battery still sleeps (needs root `pmset disablesleep`; deliberately not done).
/// Requests are counted (idea from pogiii/cappuccino): held while any is open, released when
/// the last one goes. A failed release keeps its id and is retried on the next `update`.
public final class KeepAwake {
    public enum Request: Hashable, Sendable { case manual, auto }

    public static let types = [kIOPMAssertionTypePreventUserIdleSystemSleep,
                               kIOPMAssertionTypePreventUserIdleDisplaySleep]
    /// (type, name) -> (IOReturn, id); id -> IOReturn. Injected by tests.
    let create: (String, String) -> (Int32, UInt32)
    let release: (UInt32) -> Int32
    public let name: String
    public private(set) var requests: Set<Request> = []
    public private(set) var ids: [UInt32] = []

    /// True while any assertion is held (also one whose release failed and waits for a retry).
    public var isHeld: Bool { !ids.isEmpty }

    public init(name: String = "Claude Boss: keep awake",
                create: @escaping (String, String) -> (Int32, UInt32) = { type, name in
                    var id: IOPMAssertionID = 0
                    let r = IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                        name as CFString, &id)
                    return (r, id)
                },
                release: @escaping (UInt32) -> Int32 = { IOPMAssertionRelease($0) }) {
        self.name = name; self.create = create; self.release = release
    }

    /// Holds both assertions while `want` is non-empty, none otherwise. Idempotent: call it on
    /// every tick. Returns the IOKit error when taking them failed (nothing is held then).
    @discardableResult
    public func update(_ want: Set<Request>) -> Int32? {
        requests = want
        if want.isEmpty {
            ids = ids.filter { release($0) != 0 }   // keep failures, retry next call
            return nil
        }
        guard ids.count < Self.types.count else { return nil }
        ids = ids.filter { release($0) != 0 }   // a half-held set (retry leftovers) starts clean
        for type in Self.types {
            let (r, id) = create(type, name)
            guard r == 0 else {
                ids = ids.filter { release($0) != 0 }
                return r
            }
            ids.append(id)
        }
        return nil
    }
}
