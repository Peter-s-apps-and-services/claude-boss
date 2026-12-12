import AppKit
import Foundation
import BossCore

/// One command the manager wants Alex to run. Nothing runs until RUN is clicked.
struct PendingRun: Identifiable {
    let id: String
    let req: AskRunRequest
}

/// `boss ask-run`: popup, run, result typed back into the manager's terminal.
extension Store {
    func askRunRoute(_ body: Data, _ reply: Reply) {
        guard let r = try? JSONDecoder().decode(AskRunRequest.self, from: body),
              !r.cmd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            reply.send(400, askRunError("expected JSON {cmd, why, interactive}")); return
        }
        guard r.cmd.count <= askRunMaxCmd else { reply.send(400, askRunError("cmd too long")); return }
        guard runQueue.count < askRunMaxQueue else { reply.send(409, askRunError("too many pending requests; wait for the user")); return }
        let id = String(UUID().uuidString.lowercased().prefix(8))
        runQueue.append(PendingRun(id: id, req: r))
        reply.send(200, (try? JSONEncoder().encode(["id": id])) ?? Data())
        bringToFront()
    }

    /// Any sheet other than the run popup; the popup queues behind it.
    var otherSheetOpen: Bool {
        catalog.open != nil || ThemeStore.shared.sheetOpen || updater.sheetOpen || setupDraft != nil || checksOpen || ImportModel.shared.open
            || ([manager].compactMap { $0 } + teams).contains { $0.readID != nil }   // a permission READ sheet
    }

    /// A run request must be seen: raise the window, and bounce the Dock icon until Alex
    /// looks (also when another sheet hides the popup for now).
    func bringToFront() {
        guard !launchInBackground, !afk else { return }   // AFK: held; toggleAFK raises it on return
        NSApp.activate(ignoringOtherApps: true)
        if let w = NSApp.windows.first(where: { $0.sheetParent == nil && $0.canBecomeMain && !isNeedsWindow($0) }) {
            if w.isMiniaturized { w.deminiaturize(nil) }
            w.makeKeyAndOrderFront(nil)
        }
        NSApp.requestUserAttention(.criticalRequest)
    }

    private func askRunError(_ s: String) -> Data { (try? JSONEncoder().encode(["error": s])) ?? Data() }

    func cancelRun(_ run: PendingRun) {
        runQueue.removeAll { $0.id == run.id }
        manager?.type(runCancelledMessage(id: run.id))
    }

    func startRun(_ run: PendingRun) {
        runQueue.removeAll { $0.id == run.id }
        let id = run.id, cmd = run.req.cmd, interactive = run.req.interactive
        // A GCD thread, not the Swift pool: an interactive run can wait up to an hour.
        DispatchQueue.global().async {
            let (code, out) = interactive ? Self.runInTerminal(id, cmd) : Self.runPlain(cmd)
            Task { @MainActor in self.manager?.type(runResultMessage(id: id, exit: code, output: out)) }
        }
    }

    /// Plain process in Alex's login shell, no Claude, no Boss tokens. Output goes to a file
    /// (not a pipe) so a backgrounded child holding it open cannot hang us.
    nonisolated private static func runPlain(_ cmd: String) -> (Int32, String?) {
        let file = NSTemporaryDirectory() + "boss-run-\(UUID().uuidString).out"
        FileManager.default.createFile(atPath: file, contents: nil)
        defer { try? FileManager.default.removeItem(atPath: file) }
        guard let h = FileHandle(forWritingAtPath: file) else { return (-1, "cannot create output file") }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lc", cmd]
        p.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        p.environment = cleanEnv()
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = h; p.standardError = h
        do { try p.run() } catch { return (-1, error.localizedDescription) }
        let timedOut = Flag()
        DispatchQueue.global().asyncAfter(deadline: .now() + askRunTimeout) {
            if p.isRunning { timedOut.value = true; p.terminate() }
        }
        p.waitUntilExit()
        try? h.close()
        let text = (try? String(contentsOfFile: file, encoding: .utf8)) ?? ""
        return (p.terminationStatus, text + (timedOut.value ? "\ntimed out after \(Int(askRunTimeout))s" : ""))
    }

    /// A plain Terminal window (Alex types into it: logins, prompts), opened from a .command
    /// file with `open`: no AppleScript, so no Automation permission that a rebuilt or
    /// differently signed app may silently lack. Only the exit code comes back, via a file.
    nonisolated private static func runInTerminal(_ id: String, _ cmd: String) -> (Int32, String?) {
        let fm = FileManager.default
        let dir = NSTemporaryDirectory() + "boss-run-\(id)-\(UUID().uuidString)"
        // Private: 0700 folder, 0700 script. Removed only after the run ends: Terminal reads
        // the files after `open` returns.
        guard (try? fm.createDirectory(atPath: dir, withIntermediateDirectories: false,
                                       attributes: [.posixPermissions: 0o700])) != nil else { return (-1, "cannot create temp dir") }
        defer { try? fm.removeItem(atPath: dir) }
        let cmdFile = dir + "/cmd", exitFile = dir + "/exit", script = dir + "/run.command"
        // The command runs in its own zsh, so an `exit` inside it still reaches the echo.
        // Ctrl-C or closing the window still reports (130) instead of waiting out the deadline.
        let body = "#!/bin/zsh\ntrap \"echo 130 > '\(exitFile)'; exit 130\" INT HUP TERM\n/bin/zsh -lc \"$(cat '\(cmdFile)')\"\necho $? > '\(exitFile)'\nexit\n"
        guard fm.createFile(atPath: cmdFile, contents: Data(cmd.utf8), attributes: [.posixPermissions: 0o600]),
              fm.createFile(atPath: script, contents: Data(body.utf8), attributes: [.posixPermissions: 0o700])
        else { return (-1, "cannot write temp files") }
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        open.arguments = ["-a", "Terminal", script]
        let err = Pipe()
        open.standardError = err; open.standardOutput = FileHandle.nullDevice
        do { try open.run() } catch { return (-1, "cannot open Terminal: \(error.localizedDescription)") }
        let errText = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        open.waitUntilExit()
        guard open.terminationStatus == 0 else { return (-1, "cannot open Terminal: \(errText)") }
        let deadline = Date().addingTimeInterval(askRunTerminalTimeout)
        while !fm.fileExists(atPath: exitFile) {
            if Date() > deadline {
                return (-1, "no exit code after \(Int(askRunTerminalTimeout / 60)) min: the command in the Terminal window is still running")
            }
            Thread.sleep(forTimeInterval: 1)
        }
        Thread.sleep(forTimeInterval: 0.2)   // the echo may still be writing
        let code = Int32((try? String(contentsOfFile: exitFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? -1
        return (code, nil)
    }

    nonisolated private static func cleanEnv() -> [String: String] {
        var env = ProcessInfo.processInfo.environment.filter { k, _ in
            k != "CLAUDE_CONFIG_DIR" && !k.hasPrefix("BOSS_") && !k.hasPrefix("CLAUDE")
        }
        appEdition.apply(to: &env)   // a command that runs claude uses this app's account
        return env
    }
}

private final class Flag: @unchecked Sendable { var value = false }
