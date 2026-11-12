import Foundation
import Testing
@testable import BossCore

private func tempDir() -> URL {
    let d = FileManager.default.temporaryDirectory.appendingPathComponent("lock-" + UUID().uuidString)
    try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    return d
}

/// Other tests spawn processes in parallel; a child between fork and exec briefly shares
/// the descriptor until O_CLOEXEC drops it, so allow a moment.
private func acquireSoon(_ dir: URL) -> Int32? {
    for _ in 0..<50 {
        if let fd = InstanceLock.acquire(in: dir) { return fd }
        usleep(20_000)
    }
    return nil
}

@Test func secondInstanceIsRefusedUntilFirstReleases() throws {
    let dir = tempDir().appendingPathComponent("not-yet-created")   // first run: no support dir
    let first = try #require(InstanceLock.acquire(in: dir))
    #expect(first >= 0)
    // flock is per open file description: a second open in this process counts as a second app.
    #expect(InstanceLock.acquire(in: dir) == nil)
    close(first)   // what the kernel does when the first app dies, even on kill -9
    let again = try #require(acquireSoon(dir))
    #expect(again >= 0)
    close(again)
}

/// Sessions are forked from the app: a child that outlives it must not keep the lock.
@Test func lockIsNotInheritedByChildren() throws {
    let dir = tempDir()
    let fd = try #require(InstanceLock.acquire(in: dir))
    // Plain posix_spawn like forkpty+exec: inherits every fd not marked close-on-exec
    // (Foundation's Process closes them all, so it would hide the bug).
    var pid: pid_t = 0
    let args: [UnsafeMutablePointer<CChar>?] = [strdup("/bin/sleep"), strdup("5"), nil]
    defer { args.forEach { free($0) } }
    #expect(posix_spawn(&pid, "/bin/sleep", nil, nil, args, environ) == 0)
    defer { kill(pid, SIGKILL); var st: Int32 = 0; waitpid(pid, &st, 0) }
    close(fd)   // the app quits; its child lives on
    let next = acquireSoon(dir)   // 1s: far less than the 5s child, so a leak still fails
    #expect(next != nil)
    if let next, next >= 0 { close(next) }
}

@Test func unwritableFolderDoesNotBlockLaunch() {
    #expect(InstanceLock.acquire(in: URL(fileURLWithPath: "/dev/null/nope")) == -1)
}
