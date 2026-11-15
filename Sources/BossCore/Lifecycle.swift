import Foundation

/// Q8: what closes the day. FINISH only asks everyone to log; the day is closed when the
/// manager answers that FINISH with DAY CLOSED (it says so only after every team said
/// LOGGED). A crash or quit in between must resume the teams on the next launch.
/// ponytail: `finishSent` lives in memory, so after a crash mid-FINISH the user presses FINISH
/// again; persist finishSentAt if that ever bites.
public func closesDay(event: String, lastMessage: String?, finishSent: Bool) -> Bool {
    // A reply that merely mentions DAY CLOSED outside a FINISH must not end the day:
    // the next launch would start fresh and not resume the teams.
    finishSent && event == "Stop" && lastMessage?.contains("DAY CLOSED") == true
}

/// Q10: a manager launched by Boss that dies on its own this soon never got going
/// (bad model, mode or Remote Control refused, claude missing): say so instead of a dead column.
public let managerStartWindow: TimeInterval = 15

public func managerFailedToStart(uptime: TimeInterval, endedByBoss: Bool) -> Bool {
    !endedByBoss && uptime >= 0 && uptime < managerStartWindow
}

/// The notice for a manager that died at start. `reason` is the tile's own explanation, if any.
public func managerStartFailureNotice(reason: String?, remoteTurnedOff: Bool) -> String {
    var text = "The manager exited right after starting, so teams run unmanaged."
    if remoteTurnedOff { text += " REMOTE is now off and it is relaunched once without Remote Control, the usual cause." }
    else { text += " Check its terminal, then press START." }
    if let reason, !reason.isEmpty { text += " (\(reason))" }
    return text
}

/// Q11: when the hook server's listener fails, rebind the same port (running sessions
/// have it baked into BOSS_PORT and the hook settings) with backoff: 1, 2, 4, 8, 16s,
/// then give up and say so. A success resets the count, so a later failure retries again.
public struct ServerRestart {
    public static let maxAttempts = 5
    public private(set) var failures = 0

    public init() {}

    /// Seconds to wait before the next bind attempt, or nil to give up.
    public mutating func failed() -> TimeInterval? {
        failures += 1
        guard failures <= Self.maxAttempts else { return nil }
        return Double(1 << (failures - 1))
    }

    public mutating func recovered() { failures = 0 }
}
