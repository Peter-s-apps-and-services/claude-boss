import Foundation

/// One running app per support folder (N2). A second copy (both /Applications and
/// ~/Applications, or `open -n`) would rewrite the shared hook settings with its own port
/// and token and resume the same sessions twice. A test instance has its own support folder,
/// so it never collides with the real app.
///
/// flock, not a pid file: the kernel drops it when the process dies, even on kill -9,
/// so there is never a stale lock to clean up.
public enum InstanceLock {
    /// Takes the lock on `<dir>/instance.lock` and returns its fd (keep it open for the
    /// process lifetime), or nil only when another live process holds it. A folder we
    /// cannot write must not stop the app: then it runs unguarded (-1), as before N2.
    public static func acquire(in dir: URL) -> Int32? {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let path = dir.appendingPathComponent("instance.lock").path
        // O_CLOEXEC: sessions are forked from this process; an inherited fd would let a
        // leftover MCP or dev server keep the lock and refuse the next launch.
        let fd = open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return -1 }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            let busy = errno == EWOULDBLOCK
            close(fd)
            return busy ? nil : -1
        }
        return fd
    }
}
