import Foundation
import Testing
@testable import BossCore

/// A stand-in for claude in a real pty: raw mode, a ruled prompt box, Ctrl+S stash and
/// restore-on-submit like Claude Code 2.1, each submission logged as one JSON line.
private let fakeClaude = #"""
import json, os, sys, tty
tty.setraw(0)
log, value, stash = sys.argv[1], "", None
def draw():
    rule = "─" * 40
    os.write(1, ("\x1b[2J\x1b[H" + "fake claude\r\n" + rule + "\r\n❯ " + value + "\r\n" + rule + "\r\n").encode())
draw()
buf = b""
while True:
    buf += os.read(0, 1024)
    try: s = buf.decode(); buf = b""
    except UnicodeDecodeError: continue
    for c in s:
        if c == "\x13":
            if value: stash, value = value, ""
            elif stash is not None: value, stash = stash, None
        elif c == "\r":
            open(log, "a").write(json.dumps(value) + "\n"); value, stash = stash or "", None
        else: value += c
    draw()
"""#

private final class Screen: @unchecked Sendable {
    private let lock = NSLock()
    private var text = ""
    func append(_ d: Data) { lock.withLock { text += String(decoding: d, as: UTF8.self) } }
    /// Rows of the last full frame.
    var rows: [String] {
        lock.withLock {
            let frame = text.components(separatedBy: "\u{1b}[2J\u{1b}[H").last ?? ""
            return frame.components(separatedBy: "\r\n")
        }
    }
}

@Test @MainActor func ptyDraftAndNoteAreSeparateSubmissions() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("courier-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let script = dir.appendingPathComponent("claude.py"), log = dir.appendingPathComponent("prompts.log")
    try fakeClaude.write(to: script, atomically: true, encoding: .utf8)

    var master: Int32 = 0, slave: Int32 = 0
    #expect(openpty(&master, &slave, nil, nil, nil) == 0)
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    p.arguments = ["-I", script.path, log.path]
    let tty = FileHandle(fileDescriptor: slave, closeOnDealloc: true)
    p.standardInput = tty; p.standardOutput = tty; p.standardError = tty
    try p.run()
    defer { p.terminate() }
    let screen = Screen()
    let out = FileHandle(fileDescriptor: master, closeOnDealloc: true)
    out.readabilityHandler = { screen.append($0.availableData) }
    defer { out.readabilityHandler = nil }

    func toPty(_ b: [UInt8]) { _ = b.withUnsafeBufferPointer { write(master, $0.baseAddress, $0.count) } }
    func wait(_ ok: () -> Bool) async { for _ in 0..<200 where !ok() { try? await Task.sleep(for: .milliseconds(20)) } }
    let c = Courier(tick: 0.3, write: toPty, screen: { promptBox(rows: screen.rows) }, ready: { true })
    func userTypes(_ s: String) { for ch in s { let b = Array(String(ch).utf8); if c.key(b) { toPty(b) } } }

    await wait { promptBox(rows: screen.rows) == .empty }
    userTypes("hello wor")
    await wait { screen.rows.contains("❯ hello wor") }
    c.send("[BOSS] RUN RESULT f0752c85: exit 0")
    userTypes("ld")   // Sam keeps typing while the note goes out
    await wait { !c.isBusy }
    await wait { screen.rows.contains("❯ hello world") }
    #expect(screen.rows.contains("❯ hello world"))
    toPty([0x0d])   // Sam sends his finished draft
    await wait { ((try? String(contentsOf: log, encoding: .utf8)) ?? "").contains("hello world") }
    let lines = try String(contentsOf: log, encoding: .utf8).split(separator: "\n").map(String.init)
    #expect(lines == ["\"[BOSS] RUN RESULT f0752c85: exit 0\"", "\"hello world\""])
}
