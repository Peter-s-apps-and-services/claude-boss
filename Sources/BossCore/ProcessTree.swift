import Darwin
import Foundation

/// A session's process tree (the PTY shell, `claude`, and every MCP/dev server below it,
/// whatever process group they moved to), snapshotted so it can be torn down without
/// orphaning anything or hitting an unrelated process that later reused a pid.
public struct ProcessTree: Sendable {
    /// `start` is the process start time in microseconds; a pid whose start time changed
    /// belongs to a different process and is never signalled.
    public struct Proc: Hashable, Sendable {
        public let pid: pid_t
        public let start: UInt64
    }

    public let procs: [Proc]

    public init(procs: [Proc]) { self.procs = procs }

    /// Snapshot root + all descendants NOW (before signalling: once a parent dies its kids
    /// reparent to launchd). Empty for a dead root, pid <= 1, or this process itself.
    public static func snapshot(root: pid_t) -> ProcessTree {
        guard root > 1, root != getpid(), let first = info(root) else { return ProcessTree(procs: []) }
        var procs = [first.proc]
        var seen: Set<pid_t> = [root]
        var queue = [root]
        while !queue.isEmpty {
            let parent = queue.removeFirst()
            for kid in children(of: parent) where kid > 1 && kid != getpid() && !seen.contains(kid) {
                // Re-check the parent link: the child list and the info read are not atomic.
                guard let i = info(kid), i.ppid == parent else { continue }
                seen.insert(kid)
                procs.append(i.proc)
                queue.append(kid)
            }
        }
        return ProcessTree(procs: procs)
    }

    /// Signal every proc still alive with the same start time. Skips pid <= 1 and getpid();
    /// never kill(0/-1), never killpg.
    public func signal(_ sig: Int32) {
        for p in targets { kill(p.pid, sig) }
    }

    /// Alive = exists, same start time, not a zombie.
    public var alive: [Proc] {
        procs.filter { p in
            guard let i = Self.info(p.pid) else { return false }
            return i.proc.start == p.start && !i.zombie
        }
    }

    /// SIGTERM all, poll up to `grace` seconds, SIGKILL survivors. Returns the procs that
    /// were SIGKILLed. Blocking (usleep, no RunLoop) so it is safe during app quit.
    @discardableResult public func reap(grace: TimeInterval) -> [Proc] {
        guard !alive.isEmpty else { return [] }
        signal(SIGTERM)
        let deadline = Date().addingTimeInterval(grace)
        while !alive.isEmpty, Date() < deadline { usleep(50_000) }
        let survivors = alive
        guard !survivors.isEmpty else { return [] }
        ProcessTree(procs: survivors).signal(SIGKILL)
        // SIGKILL is delivered asynchronously; give the kernel a moment so callers see them gone.
        let killDeadline = Date().addingTimeInterval(1)
        while !alive.isEmpty, Date() < killDeadline { usleep(10_000) }
        return survivors
    }

    /// The procs `signal` would hit: alive, and never pid <= 1 or this process.
    var targets: [Proc] {
        alive.filter { $0.pid > 1 && $0.pid != getpid() }
    }

    /// The live process `pid` with its start time, so a later check can tell a reused pid apart.
    public static func proc(_ pid: pid_t) -> Proc? { info(pid)?.proc }

    /// Q16: whether `root` (still the same process) or one of its descendants holds the loopback
    /// TCP socket `clientPort -> serverPort`, i.e. made that connection. The kernel's fd table
    /// can't be forged by another process, unlike a token in an environment.
    public static func ownsConnection(root: Proc, clientPort: UInt16, serverPort: UInt16) -> Bool {
        guard let r = info(root.pid), r.proc.start == root.start else { return false }
        // snapshot() leaves out this process; a root that is this process (tests) still counts itself.
        let pids = Set([root.pid] + snapshot(root: root.pid).procs.map(\.pid))
        return pids.contains { holdsSocket($0, local: clientPort, remote: serverPort) }
    }

    private static func holdsSocket(_ pid: pid_t, local: UInt16, remote: UInt16) -> Bool {
        let stride = MemoryLayout<proc_fdinfo>.stride
        let need = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard need > 0 else { return false }
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(need) / stride + 16)
        let got = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, Int32(fds.count * stride))
        guard got > 0 else { return false }
        func port(_ p: Int32) -> UInt16 { UInt16(bigEndian: UInt16(truncatingIfNeeded: p)) }
        for fd in fds.prefix(Int(got) / stride) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var si = socket_fdinfo()
            let size = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &si, size) == size,
                  si.psi.soi_kind == Int32(SOCKINFO_TCP) else { continue }
            let ini = si.psi.soi_proto.pri_tcp.tcpsi_ini
            if port(ini.insi_lport) == local && port(ini.insi_fport) == remote { return true }
        }
        return false
    }

    /// Orphan reaping: Boss sessions left behind by an app that died without its quit path
    /// (kill -9, crash, a signal before the handler). Their `claude` keeps the session ID, so a
    /// resume fails with "session ID in use". Matches only processes reparented to launchd
    /// (ppid 1: no live parent, so no Boss and no terminal owns them) whose argv resumes or starts
    /// one of `sessionIDs` AND passes `--settings <settingsPath>`, the hook settings file in this
    /// instance's own support folder (Work, Home and test instances each have their own).
    /// The user's own `claude --resume <id>` has neither. Not the environment: macOS hides another
    /// process's env from KERN_PROCARGS2.
    public static func orphans(sessionIDs: Set<String>, settingsPath: String) -> [pid_t] {
        guard !sessionIDs.isEmpty, !settingsPath.isEmpty else { return [] }
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(n) + 64)
        let got = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        return pids.prefix(max(got, 0)).filter { pid in
            guard pid > 1, pid != getpid(), let i = info(pid), i.ppid == 1, !i.zombie,
                  let argv = procArgs(pid) else { return false }
            let pairs = Array(zip(argv, argv.dropFirst()))
            return pairs.contains { $0 == ("--settings", settingsPath) }
                && pairs.contains { ($0.0 == "--resume" || $0.0 == "--session-id") && sessionIDs.contains($0.1) }
        }
    }

    /// Ends each orphan with its whole tree (MCP and dev servers below it) and returns the
    /// orphan pids it found. Blocking, up to `grace` + 1s.
    @discardableResult public static func reapOrphans(sessionIDs: Set<String>, settingsPath: String,
                                                      grace: TimeInterval = 3) -> [pid_t] {
        let found = orphans(sessionIDs: sessionIDs, settingsPath: settingsPath)
        guard !found.isEmpty else { return [] }
        ProcessTree(procs: found.flatMap { snapshot(root: $0).procs }).reap(grace: grace)
        return found
    }

    /// argv of a same-user process (KERN_PROCARGS2: argc, exec path, argv[, env]).
    static func procArgs(_ pid: pid_t) -> [String]? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0 else { return nil }
        let argc = Int(buf.withUnsafeBytes { $0.load(as: Int32.self) })
        // Strings after argc: exec path, NUL padding, then argv, then env, each NUL-terminated.
        let strings = buf[MemoryLayout<Int32>.size..<size].split(separator: 0, omittingEmptySubsequences: true)
            .map { String(decoding: $0, as: UTF8.self) }
        guard argc > 0, strings.count > argc else { return nil }   // argc 0 (posix_spawn with argv {NULL}): 1...0 traps
        // ponytail: the padding is skipped by omittingEmptySubsequences; an empty argv[i] shifts
        // the split, which only costs a missed match, never a wrong kill (both flags must agree).
        return Array(strings[1...argc])
    }

    private struct Info { let proc: Proc; let ppid: pid_t; let zombie: Bool }

    private static func info(_ pid: pid_t) -> Info? {
        guard pid > 0 else { return nil }
        var bsd = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, size) == size else { return nil }
        let start = UInt64(bsd.pbi_start_tvsec) * 1_000_000 + UInt64(bsd.pbi_start_tvusec)
        return Info(proc: Proc(pid: pid, start: start), ppid: pid_t(bsd.pbi_ppid),
                    zombie: bsd.pbi_status == UInt32(SZOMB))
    }

    private static func children(of pid: pid_t) -> [pid_t] {
        var buf = [pid_t](repeating: 0, count: 64)
        while true {
            // Returns a pid count; a full buffer may mean truncation, so grow and retry.
            let n = Int(proc_listchildpids(pid, &buf, Int32(buf.count * MemoryLayout<pid_t>.size)))
            if n < 0 { return [] }
            if n < buf.count { return Array(buf.prefix(n)) }
            buf = [pid_t](repeating: 0, count: buf.count * 2)
        }
    }
}
