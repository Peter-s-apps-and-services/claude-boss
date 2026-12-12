import AppKit
import SwiftUI
import BossCore

// One binary, two faces: `ClaudeBoss cli ...` is the `boss` command the manager runs;
// anything else launches the app.
if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "cli" {
    exit(BossCLI.run(Array(CommandLine.arguments.dropFirst(2))))
}
if let why = appLaunchRefusal(env: ProcessInfo.processInfo.environment,
                              executable: Bundle.main.executableURL?.path ?? CommandLine.arguments[0],
                              bundleID: Bundle.main.bundleIdentifier) {
    fputs("ClaudeBoss: \(why)\n", stderr)
    exit(64)
}
// N2: one app per support folder. A second copy would rewrite the hook settings with its
// own port and token and resume the same sessions twice: bring the running one forward.
if InstanceLock.acquire(in: AppFiles.make().support) == nil {
    fputs("ClaudeBoss: already running; activating that copy\n", stderr)
    let me = ProcessInfo.processInfo.processIdentifier
    let other = Bundle.main.bundleIdentifier.map { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }
    if ProcessInfo.processInfo.environment["BOSS_BACKGROUND"] != "1" {   // a background test instance stays behind
        other?.first { $0.processIdentifier != me }?.activate()
    }
    exit(0)
}

/// BOSS_BACKGROUND=1 (set by scripts/test-instance.sh): start and stay behind other apps.
let launchInBackground = ProcessInfo.processInfo.environment["BOSS_BACKGROUND"] == "1"

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var fontKeys: Any?
    private var backgroundLevel: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated { BossApp.store.startDiagnostics() }
        NSSetUncaughtExceptionHandler { e in Log.error(Diagnostics.event("exception", ["type": e.name.rawValue])) }
        // Needed when run as a bare SwiftPM executable; harmless inside the .app bundle.
        DropBox.cleanup()
        // A background test instance is an accessory app: no Dock icon, no bounce.
        NSApp.setActivationPolicy(launchInBackground ? .accessory : .regular)
        if launchInBackground {
            // Test instance (scripts/test-instance.sh): never take focus or cover Alex's front app.
            // One level below normal, so no window (sheets ride on their parent) can rise above his;
            // re-applied on every update, since SwiftUI creates windows after launch.
            // ponytail: walks NSApp.windows per event-loop update; test instances only.
            let behind = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1)
            backgroundLevel = NotificationCenter.default.addObserver(forName: NSApplication.didUpdateNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { NSApp.windows.filter { $0.level == .normal }.forEach { $0.level = behind } }
            }
            DispatchQueue.main.async { NSApp.windows.forEach { $0.orderBack(nil) } }
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        // A local monitor, not a menu item: it sees the key before the focused terminal
        // does, and one place can accept both Cmd+= and Cmd++ (Shift+=) without two menu rows.
        fontKeys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if MainActor.assumeIsolated({ BossApp.store.needKey(event) }) { return nil }
            guard let step = fontStep(event) else { return event }
            MainActor.assumeIsolated { BossApp.store.stepFont(step) }
            return nil
        }
        assert(fontKeys != nil, "keyDown monitor not installed")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        // Sessions are resumable (state.json); end the processes cleanly rather than orphan them.
        MainActor.assumeIsolated {
            let store = BossApp.store
            store.persist()
            store.files.launchMarker.finish()   // a clean quit is no reason for safe mode
            let live = ([store.manager] + store.teams).compactMap { $0 }
            // Q29: an exit seen now would persist the teams as gone, and the next launch resumes nothing.
            for s in live { s.onExit = nil }
            // Blocking on purpose: the app must not exit before MCP and dev servers are gone.
            // ponytail: 3s then SIGKILL; quit waits at most ~4s.
            ProcessTree(procs: live.flatMap(\.processTree.procs)).reap(grace: 3)
            store.endDiagnostics()
            store.keepAwake.update([])   // courtesy: the OS drops them at exit anyway
        }
    }
}

struct BossApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @MainActor static let store = Store()

    var body: some Scene {
        Window(appEdition.appName, id: "main") {
            ContentView(store: BossApp.store)
                .frame(minWidth: 1100, minHeight: 640)
                .onAppear { BossApp.store.boot() }
        }
        .windowStyle(.hiddenTitleBar)
        .commands { BossCommands() }
        .commands {
            CommandGroup(after: .help) {
                Button("Send Diagnostics…") { BossApp.store.exportDiagnostics() }
            }
        }
        // Opened only by the NEEDS YOU button; never at launch.
        Window("NEEDS YOU", id: needsWindowID) {
            NeedsWindowView(store: BossApp.store)
                .frame(minWidth: 640, minHeight: 460)
        }
        .defaultSize(width: 1100, height: 680)
        .commandsRemoved()   // no Window menu item: only the button opens it (off by default)
        .windowResizability(.contentMinSize)
    }
}

/// Cmd+= or Cmd++ bigger, Cmd+- smaller, Cmd+0 reset; nil for every other key.
func fontStep(_ event: NSEvent) -> TerminalFontSize.Step? {
    precondition(event.type == .keyDown)
    // Shift is allowed (it is how "+" is typed); Option/Control mean another shortcut.
    let mods = event.modifierFlags.intersection([.command, .option, .control])
    guard mods == .command else { return nil }
    let key = event.charactersIgnoringModifiers ?? ""
    assert(event.modifierFlags.contains(.command))
    switch key {
    case "=", "+": return .bigger
    case "-": return .smaller
    case "0": return .reset
    default: return nil
    }
}

// SIGTERM/SIGINT/SIGHUP would end the app at once, skipping applicationWillTerminate, and
// orphan every session's claude ("session ID in use" on the next launch). Take the quit path
// instead; like relaunch(), force it if a sheet or modal vetoes terminate.
let quitSignals: [DispatchSourceSignal] = [SIGTERM, SIGINT, SIGHUP].map { sig in
    // A no-op handler, not SIG_IGN: an ignored signal stays ignored across exec, so every
    // claude, MCP and dev server would shrug off SIGTERM. A caught one resets to default.
    signal(sig) { _ in }
    let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    src.setEventHandler {
        Log.info("signal \(sig): quitting")
        NSApp.terminate(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            NSApp.delegate?.applicationWillTerminate?(Notification(name: NSApplication.willTerminateNotification))
            exit(0)
        }
    }
    src.resume()
    return src
}
preferOverlayScrollers()   // before any scroll view exists
BossApp.main()
