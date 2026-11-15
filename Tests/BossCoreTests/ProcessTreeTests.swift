import Darwin
import Foundation
import Testing
@testable import BossCore

/// A spawned "fake claude" shim plus the two children it reports (one in its own process group).
private struct Shim {
    let process: Process
    let kids: [pid_t]
    let dir: URL

    /// `stubborn` ignores SIGTERM everywhere, like a hung session or a dev server that traps it.
    static func start(stubborn: Bool) throws -> Shim {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ProcessTreeTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let trap = stubborn ? "trap '' TERM;" : ""
        let script = """
        #!/bin/sh
        \(trap)
        sh -c "\(trap) sleep 30" &
        echo $! > "$1/pids.tmp"
        /usr/bin/perl -e 'setpgrp; exec @ARGV' sh -c "\(trap) sleep 30" &
        echo $! >> "$1/pids.tmp"
        mv "$1/pids.tmp" "$1/pids"
        wait
        """
        let shim = dir.appendingPathComponent("fake-claude")
        try script.write(to: shim, atomically: true, encoding: .utf8)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = [shim.path, dir.path]
        try p.run()
        let pidFile = dir.appendingPathComponent("pids")
        let deadline = Date().addingTimeInterval(5)
        while !FileManager.default.fileExists(atPath: pidFile.path), Date() < deadline { usleep(20_000) }
        let kids = (try String(contentsOf: pidFile, encoding: .utf8))
            .split(separator: "\n").compactMap { pid_t($0) }
        usleep(100_000) // let the backgrounded sh/perl exec into their final commands
        return Shim(process: p, kids: kids, dir: dir)
    }

    /// Kill whatever is left, using a snapshot taken while the tree was intact.
    func cleanup(_ tree: ProcessTree) {
        tree.signal(SIGKILL)
        process.waitUntilExit()
        try? FileManager.default.removeItem(at: dir)
    }
}

/// Exists and is not a zombie, ignoring start time.
private func rawAlive(_ pid: pid_t) -> Bool {
    var bsd = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, size) == size else { return false }
    return bsd.pbi_status != UInt32(SZOMB)
}

@Test func snapshotFindsRootAndChildrenAcrossProcessGroups() throws {
    let shim = try Shim.start(stubborn: true)
    let tree = ProcessTree.snapshot(root: shim.process.processIdentifier)
    defer { shim.cleanup(tree) }
    #expect(shim.kids.count == 2)
    #expect(getpgid(shim.kids[1]) != getpgid(shim.kids[0]))
    let pids = Set(tree.procs.map(\.pid))
    #expect(pids.contains(shim.process.processIdentifier))
    for kid in shim.kids { #expect(pids.contains(kid)) }
    #expect(Set(tree.alive) == Set(tree.procs))
}

@Test func reapSigkillsChildrenThatIgnoreTerm() throws {
    let shim = try Shim.start(stubborn: true)
    let tree = ProcessTree.snapshot(root: shim.process.processIdentifier)
    defer { shim.cleanup(tree) }
    let killed = tree.reap(grace: 0.4)
    #expect(tree.alive.isEmpty)
    let killedPids = Set(killed.map(\.pid))
    #expect(killedPids.contains(shim.process.processIdentifier))
    for kid in shim.kids {
        #expect(killedPids.contains(kid))
        #expect(!rawAlive(kid))
    }
}

@Test func reapOfWellBehavedTreeNeedsNoSigkill() throws {
    let shim = try Shim.start(stubborn: false)
    let tree = ProcessTree.snapshot(root: shim.process.processIdentifier)
    defer { shim.cleanup(tree) }
    #expect(tree.procs.count >= 3)
    #expect(tree.reap(grace: 2) == [])
    #expect(tree.alive.isEmpty)
    for kid in shim.kids { #expect(!rawAlive(kid)) }
}

@Test func neverSignalsLaunchdGroupWildcardsOrSelf() throws {
    for root in [pid_t(0), -1, 1, getpid()] {
        let tree = ProcessTree.snapshot(root: root)
        #expect(tree.procs.isEmpty)
        tree.signal(SIGTERM) // no-op on an empty tree
    }
    // Hand-built trees with real start times still never target these pids.
    let me = try #require(ProcessTree.snapshotSelfForTesting())
    let unsafe = ProcessTree(procs: [me, .init(pid: 0, start: 0), .init(pid: -1, start: 0), .init(pid: 1, start: 0)])
    #expect(unsafe.targets.isEmpty)
    ProcessTree(procs: [me]).signal(SIGTERM) // would end the test run if self were not skipped
    #expect(rawAlive(getpid()))
}

@Test func pidReuseGuardSkipsWrongStartTime() throws {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sleep")
    p.arguments = ["30"]
    try p.run()
    let real = ProcessTree.snapshot(root: p.processIdentifier)
    defer { real.signal(SIGKILL); p.waitUntilExit() }
    let proc = try #require(real.procs.first)
    let impostor = ProcessTree(procs: [.init(pid: proc.pid, start: proc.start + 1)])
    #expect(impostor.alive.isEmpty)
    impostor.signal(SIGKILL)
    #expect(impostor.reap(grace: 0) == [])
    usleep(100_000)
    #expect(rawAlive(proc.pid))
    #expect(real.alive == [proc])
}

extension ProcessTree {
    /// This test process as a Proc with its real start time (snapshot refuses self by design).
    fileprivate static func snapshotSelfForTesting() -> Proc? {
        var bsd = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(getpid(), PROC_PIDTBSDINFO, 0, &bsd, size) == size else { return nil }
        return Proc(pid: getpid(), start: UInt64(bsd.pbi_start_tvsec) * 1_000_000 + UInt64(bsd.pbi_start_tvusec))
    }
}

/// What a SIGKILLed Boss leaves behind: `claude --resume <id> --settings <its settings>` and a
/// child, reparented to launchd.
private func startOrphan(id: String, settings: String) throws -> pid_t {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("orphan-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    // The outer sh exits at once, so the inner one (the "claude") is orphaned; `; :` keeps
    // sh from exec'ing sleep, so the orphan has a child to reap too.
    p.arguments = ["-c", "/bin/sh -c 'sleep 30; :' claude --resume \"$1\" --settings \"$3\" & echo $! > \"$2/pid\"",
                   "sh", id, dir.path, settings]
    try p.run()
    p.waitUntilExit()
    let pid = pid_t(try String(contentsOf: dir.appendingPathComponent("pid"), encoding: .utf8)
        .trimmingCharacters(in: .whitespacesAndNewlines))!
    usleep(200_000)   // let it reparent to launchd and fork its sleep
    return pid
}

@Test func reapsOnlyThisInstancesOrphanedSessions() throws {
    let work = "/w/Claude Boss/settings.json", home = "/w/Claude Boss Home/settings.json"
    let mine = UUID().uuidString, homes = UUID().uuidString, userIDs = UUID().uuidString
    let a = try startOrphan(id: mine, settings: work)
    let b = try startOrphan(id: homes, settings: home)        // the Home edition's session
    let c = try startOrphan(id: userIDs, settings: "/elsewhere") // Sam's own claude
    let all = ProcessTree(procs: [a, b, c].flatMap { ProcessTree.snapshot(root: $0).procs })
    defer { all.signal(SIGKILL) }
    let kid = ProcessTree.snapshot(root: a).procs.map(\.pid).filter { $0 != a }
    #expect(kid.count == 1)

    #expect(ProcessTree.orphans(sessionIDs: [mine], settingsPath: work) == [a])
    // Each edition passes only the ids it saved and its own settings: never the other's.
    #expect(ProcessTree.orphans(sessionIDs: [homes], settingsPath: work).isEmpty)
    #expect(ProcessTree.orphans(sessionIDs: [mine], settingsPath: home).isEmpty)
    #expect(ProcessTree.orphans(sessionIDs: [userIDs], settingsPath: work).isEmpty)
    #expect(ProcessTree.orphans(sessionIDs: [], settingsPath: work).isEmpty)

    #expect(ProcessTree.reapOrphans(sessionIDs: [mine], settingsPath: work, grace: 2) == [a])
    #expect(!rawAlive(a) && !rawAlive(kid[0]))
    #expect(rawAlive(b) && rawAlive(c))
}
