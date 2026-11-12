import SwiftUI
import BossCore

/// AWAKE: keeps the Mac and display awake like `caffeinate -i -d` (BossCore/KeepAwake.swift).
extension Store {
    /// OFF, ON forever (`hours` nil) or for `hours`, or AUTO. Saved at once, so UPDATE keeps it.
    func setAwake(_ mode: AwakeMode, hours: Double? = nil) {
        awake.mode = mode
        awake.until = mode == .on ? hours.map { Date().addingTimeInterval($0 * 3600) } : nil
        if mode != .off { awake.last = mode }
        checkAwake()
        persist()
    }

    /// Click: OFF -> the last mode used (ON without a timer); anything else -> OFF.
    func toggleAwake() { setAwake(awake.mode == .off ? awake.last : .off) }

    /// Every 2s and on change: end a timed ON, then hold or release to match the mode.
    /// AUTO holds while any live tile is WORKING (not `isBusy`: that is true for exited tiles) or AFK is on.
    func checkAwake() {
        let now = Date()
        if awake.expired(now: now) {
            setAwake(.off)
            notices.post(String(localized: "Keep-awake timer ended: the Mac sleeps normally again"), level: .info, now: now)
            return
        }
        let working = ([manager] + teams).contains { $0?.state == .working }
        if let err = keepAwake.update(awake.requests(now: now, anyWorking: working, afk: afk)) {
            notices.post(String(localized: "Keep-awake failed (IOKit \(String(err))): switched off"), now: now)
            awake.mode = .off
            persist()
        }
        if awakeHeld != keepAwake.isHeld { awakeHeld = keepAwake.isHeld }
    }
}

/// "AWAKE OFF | ON | 1:42 | AUTO | AUTO·ON". Click toggles, right-click picks a mode or a timer.
struct AwakeButton: View {
    let store: Store

    var body: some View {
        // ponytail: 20s refresh is enough for an h:mm countdown.
        TimelineView(.periodic(from: .now, by: 20)) { ctx in
            Button { store.toggleAwake() } label: {
                Text(store.awake.label(held: store.awakeHeld, now: ctx.date))
                    .topBarLabel(active: store.awakeHeld, fill: Theme.activeRed)
            }
            .buttonStyle(.plain)
            .help("Keeps the Mac and display awake, like caffeinate -i -d. Right-click for a timer or AUTO (awake while any tile is WORKING or AFK is on). Does not work with the lid closed on battery.")
            .contextMenu {
                Button("Off") { store.setAwake(.off) }
                Button("On") { store.setAwake(.on) }
                Button("On for 1 hour") { store.setAwake(.on, hours: 1) }
                Button("On for 2 hours") { store.setAwake(.on, hours: 2) }
                Button("On for 4 hours") { store.setAwake(.on, hours: 4) }
                Button("Auto: while a team works or AFK") { store.setAwake(.auto) }
            }
        }
        .padding(.trailing, 8)
    }
}
