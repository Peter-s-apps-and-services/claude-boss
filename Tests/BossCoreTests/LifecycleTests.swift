import Foundation
import Testing
@testable import BossCore

/// Q8: FINISH then a crash before DAY CLOSED must resume the teams on the next launch.
@Test func onlyDayClosedAfterFinishClosesTheDay() {
    // FINISH typed, manager still collecting LOGGED: not closed.
    #expect(!closesDay(event: "UserPromptSubmit", lastMessage: nil, finishSent: true))
    #expect(!closesDay(event: "Stop", lastMessage: "Waiting for 2 teams to log", finishSent: true))
    // A mention of DAY CLOSED outside a FINISH (explaining the routine) must not close it.
    #expect(!closesDay(event: "Stop", lastMessage: "At FINISH I reply DAY CLOSED", finishSent: false))
    #expect(closesDay(event: "Stop", lastMessage: "All teams logged. DAY CLOSED", finishSent: true))
}

/// Q10: a manager that dies on its own within the start window is a failed start.
@Test func earlyManagerExitIsAFailedStart() {
    #expect(managerFailedToStart(uptime: 1.5, endedByBoss: false))        // claude missing, model refused
    #expect(!managerFailedToStart(uptime: 1.5, endedByBoss: true))        // START / REMOTE relaunch killed it
    #expect(!managerFailedToStart(uptime: 3600, endedByBoss: false))      // a later crash: tile shows it
    let remote = managerStartFailureNotice(reason: "not logged in", remoteTurnedOff: true)
    #expect(remote.contains("REMOTE is now off") && remote.contains("not logged in"))
    #expect(managerStartFailureNotice(reason: nil, remoteTurnedOff: false).contains("press START"))
}

/// §4.2 with a fake `claude` on PATH, launched exactly like a tile (`shellWrapped`: zsh -lic,
/// BOSS_BIN first on PATH, exec claude). The shim ignores SIGTERM and starts a dev server in
/// its own process group: × / RESTART / quit (Session.terminate, the quit reap) must leave nothing.
@Test func stubbornSessionTreeIsReapedWithNoOrphan() throws {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent("lifecycle-" + UUID().uuidString)
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    let shim = dir.appendingPathComponent("claude")
    try """
    #!/bin/sh
    trap '' TERM
    /usr/bin/perl -e 'setpgrp; exec @ARGV' sh -c "trap '' TERM; sleep 30" &
    echo $! > "$BOSS_TEST_DIR/server.pid"
    echo "$@" > "$BOSS_TEST_DIR/args"
    wait
    """.write(to: shim, atomically: true, encoding: .utf8)
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: shim.path)

    let wrapped = shellWrapped(["--session-id", "x"], edition: .work)
    let p = Process()
    p.executableURL = URL(fileURLWithPath: wrapped.exe)
    p.arguments = wrapped.args
    // ZDOTDIR: never run Peter's .zshrc; BOSS_BIN is how the app puts `boss` (here: claude) first.
    p.environment = ["HOME": dir.path, "ZDOTDIR": dir.path, "BOSS_BIN": dir.path,
                     "BOSS_TEST_DIR": dir.path, "PATH": "/usr/bin:/bin"]
    p.standardInput = FileHandle.nullDevice   // -i without a tty: no job control, still runs
    try p.run()
    let pidFile = dir.appendingPathComponent("server.pid")
    let deadline = Date().addingTimeInterval(10)
    while !fm.fileExists(atPath: pidFile.path), Date() < deadline { usleep(20_000) }
    usleep(150_000)   // let perl exec into sleep
    let server = try #require(pid_t(String(contentsOf: pidFile, encoding: .utf8)
        .trimmingCharacters(in: .whitespacesAndNewlines)))
    defer { kill(server, SIGKILL); kill(p.processIdentifier, SIGKILL); p.waitUntilExit() }
    #expect(try String(contentsOf: dir.appendingPathComponent("args"), encoding: .utf8).contains("--session-id x"))

    let tree = ProcessTree.snapshot(root: p.processIdentifier)
    #expect(tree.procs.map(\.pid).contains(server), "the dev server must be in the snapshot")
    // Only SIGTERM (what Session.terminate did before Q9): everything survives.
    tree.signal(SIGTERM)
    usleep(300_000)
    #expect(tree.alive.count == tree.procs.count)
    // The escalation: nothing is left, including the server in its own process group.
    #expect(!tree.reap(grace: 0.3).isEmpty)
    #expect(tree.alive.isEmpty)
    #expect(ProcessTree.snapshot(root: server).procs.isEmpty)
}

/// Q11: a failed listener is retried with backoff, gives up after five tries, and a success resets it.
@Test func serverRestartBacksOffThenGivesUp() {
    var r = ServerRestart()
    #expect((0..<5).map { _ in r.failed() } == [1, 2, 4, 8, 16])
    #expect(r.failed() == nil)
    r.recovered()
    #expect(r.failed() == 1)
}

/// Q11 on a real socket: after the listener goes away, a new server rebinds the SAME port
/// (sessions have it in BOSS_PORT and the hook settings) and answers there.
@Test func serverRebindsTheSamePortAfterCancel() async throws {
    let k = String(repeating: "k", count: 32), s = sessionToken(for: "a", key: k)
    func ready(_ server: BossServer) async -> UInt16? {
        await withCheckedContinuation { c in server.start { c.resume(returning: try? $0.get()) } }
    }
    let first = try BossServer(key: k) { _, _, reply in reply.send(200) }
    let port = try #require(await ready(first))
    first.cancel()
    try await Task.sleep(nanoseconds: 100_000_000)
    let second = try BossServer(key: k, port: port) { _, _, reply in
        reply.send(200, Data("again".utf8))
    }
    #expect(await ready(second) == port)
    var req = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/hook")!)
    req.setValue(s, forHTTPHeaderField: "X-Boss-Token")
    req.setValue("a", forHTTPHeaderField: "X-Boss-Session")
    let (data, _) = try await URLSession.shared.data(for: req)
    #expect(String(decoding: data, as: UTF8.self) == "again")
    second.cancel()
}
