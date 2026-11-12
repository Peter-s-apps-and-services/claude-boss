import Foundation
import BossCore

/// GCLOUD AUTH button and its status dot. gcloud's own browser flow needs no terminal input
/// (stdin is /dev/null, so a surprise prompt fails with a message instead of hanging).
/// ponytail: no in-app SwiftTerm sheet fallback; add it if a gcloud step ever needs typing.
extension Store {
    private static var gcloudLastCheck: Date?

    /// Called every 2s: resolves gcloud once, then re-checks the credentials every 10 min.
    /// Opt-in (setup): when off, gcloud is never run and the button is hidden.
    /// Never in Home: gcloud has one login per Mac user, so a Home login would replace the work one.
    func checkGcloud() {
        guard files.config.gcloud, !appEdition.isHome else {
            if gcloudPath != nil || gcloudOK != nil { gcloudPath = nil; gcloudOK = nil }
            Self.gcloudLastCheck = nil   // turning it on checks at once
            return
        }
        guard gcloudBusy == nil else { return }
        if let last = Self.gcloudLastCheck, Date().timeIntervalSince(last) < gcloudCheckInterval { return }
        Self.gcloudLastCheck = Date()
        Task.detached {
            let path = Self.findGcloud()
            let ok = path.map { p in gcloudCheckSteps.allSatisfy { Self.runGcloud(p, $0).status == 0 } }
            await MainActor.run { self.gcloudPath = path; self.gcloudOK = ok }
        }
    }

    func startGcloudAuth() {
        guard gcloudBusy == nil, let path = gcloudPath else { return }
        gcloudBusy = String(localized: "browser…")
        Self.login.reset()
        Task.detached {
            var failure: String?
            for (i, step) in gcloudLoginSteps.enumerated() {
                guard !Self.login.cancelled else { break }
                await MainActor.run { self.gcloudBusy = "\(i + 1)/\(gcloudLoginSteps.count)" }
                let r = Self.run(path, step, timeout: gcloudLoginTimeout, track: true)
                if Self.login.cancelled { break }   // CANCEL is not a failure: no red notice
                if r.status != 0 { failure = "GCLOUD \(step.joined(separator: " ")): " + gcloudShortError(r.stderr); break }
            }
            let ok = gcloudCheckSteps.allSatisfy { Self.runGcloud(path, $0).status == 0 }
            let result = failure
            await MainActor.run {
                self.gcloudBusy = nil; self.gcloudOK = ok
                Self.gcloudLastCheck = Date()
                if let result { self.error = result } else { self.notices.clear(prefix: "GCLOUD") }
            }
        }
    }

    /// CANCEL: kills the running login step (and anything it spawned) and skips the rest.
    /// The button resets when the login task sees the process exit.
    func cancelGcloudAuth() {
        guard gcloudBusy != nil else { return }
        gcloudBusy = "cancelling…"
        Self.login.cancel()
    }

    nonisolated private static let login = LoginRun()

    nonisolated private static func findGcloud() -> String? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let fixed = ["/opt/homebrew/bin/gcloud", "/usr/local/bin/gcloud", "\(home)/google-cloud-sdk/bin/gcloud"]
        if let p = fixed.first(where: fm.isExecutableFile) { return p }
        // Custom installs: ask the login shell, same as Launch does for claude.
        let r = run("/bin/zsh", ["-lc", "command -v gcloud"])
        let p = r.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return r.status == 0 && fm.isExecutableFile(atPath: p) ? p : nil
    }

    nonisolated private static func runGcloud(_ path: String, _ args: [String]) -> (status: Int32, stdout: String, stderr: String) {
        run(path, args)
    }

    nonisolated private static func run(_ exe: String, _ args: [String], timeout: TimeInterval = 60,
                                        track: Bool = false) -> (status: Int32, stdout: String, stderr: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["CLAUDE_CONFIG_DIR"] = nil
        p.environment = env
        p.standardInput = FileHandle.nullDevice
        let out = Pipe(), err = Pipe()
        p.standardOutput = out; p.standardError = err
        do { try p.run() } catch { return (-1, "", "\(error.localizedDescription)") }
        if track { login.track(p) }
        defer { if track { login.track(nil) } }
        // Drain stderr on another thread so a chatty gcloud cannot fill the pipe and deadlock.
        // A step stuck waiting for input or a browser callback is killed and reported, never left blocking.
        let timedOut = ErrBox()
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
            if p.isRunning { timedOut.flag = true; killTree(p.processIdentifier) }
        }
        let box = ErrBox(), done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async { box.data = err.fileHandleForReading.readDataToEndOfFile(); done.signal() }
        let outData = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit(); done.wait()
        var errData = box.data
        if timedOut.flag { errData.append(Data("timed out after \(Int(timeout))s (waiting for the browser or for input?)".utf8)) }
        return (p.terminationStatus, String(decoding: outData, as: UTF8.self), String(decoding: errData, as: UTF8.self))
    }
}

private final class ErrBox: @unchecked Sendable { var data = Data(); var flag = false }

/// The gcloud login process CANCEL can reach from the main thread.
private final class LoginRun: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var isCancelled = false
    var cancelled: Bool { lock.withLock { isCancelled } }
    func reset() { lock.withLock { isCancelled = false; process = nil } }
    func track(_ p: Process?) {
        let kill = lock.withLock { process = p; return isCancelled && p != nil }
        if kill, let p { killTree(p.processIdentifier) }   // cancelled between steps
    }
    func cancel() {
        let p = lock.withLock { isCancelled = true; return process }
        if let p, p.isRunning { killTree(p.processIdentifier) }
    }
}

/// SIGTERM to the process and every descendant (gcloud may start helpers that keep the pipes
/// open), then SIGKILL after 3 s for anything still alive. Q26: a libproc snapshot, no pgrep
/// subprocess to wait on, so CANCEL never blocks the main thread; start times guard pid reuse.
private func killTree(_ pid: pid_t) {
    let tree = ProcessTree.snapshot(root: pid)
    tree.signal(SIGTERM)
    DispatchQueue.global().asyncAfter(deadline: .now() + 3) { tree.signal(SIGKILL) }
}
