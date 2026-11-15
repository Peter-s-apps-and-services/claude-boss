import Foundation
import SwiftTerm
import BossCore

// Real claude in a headless terminal, driven by the app's Courier. Args: <workdir> <log> idle|busy
// "the user" types a draft, an app note goes out, they types more mid-delivery, then submits.
// PASS: claude got exactly [note, "hello world"] as separate prompts (after the busy turn's own).
let a = CommandLine.arguments, dir = a[1], log = a[2], busy = a[3] == "busy"
try? "".write(toFile: log, atomically: true, encoding: .utf8)
let hook = "python3 -c \"import sys,json;open('\(log)','a').write(json.dumps(json.load(sys.stdin)['prompt'])+'\\\\n')\""
let settings = String(data: try! JSONSerialization.data(withJSONObject:
    ["hooks": ["UserPromptSubmit": [["hooks": [["type": "command", "command": hook]]]]]]), encoding: .utf8)!
nonisolated(unsafe) let term = HeadlessTerminal(options: TerminalOptions(cols: 100, rows: 30)) { _ in print("claude exited") }
var env = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CLAUDE") }
env["TERM"] = "xterm-256color"
let claude = (try? FileManager.default.destinationOfSymbolicLink(atPath: NSHomeDirectory() + "/.local/bin/claude")) ?? "claude"
term.process.startProcess(executable: claude, args: ["--name", "check-courier", "--model", "haiku", "--settings", settings],
                          environment: env.map { "\($0.key)=\($0.value)" }, currentDirectory: dir)

@MainActor func rows() -> [String] {
    term.terminalContentSnapshot(region: .history(maximumScrollbackRows: -1)).rows.map { r in
        r.cells.map { $0.attribute.style.contains(.dim) ? " " : ($0.text.isEmpty ? " " : $0.text) }.joined()
    }
}
@MainActor func raw(_ b: [UInt8]) { term.process.send(data: b[...]) }
@MainActor func sleep(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
@MainActor func wait(_ secs: Double, _ ok: () -> Bool) async -> Bool {
    for _ in 0..<Int(secs * 10) { if ok() { return true }; await sleep(0.1) }; return ok()
}
nonisolated(unsafe) let c = Courier(write: raw, screen: { promptBox(rows: rows()) }, ready: { true })
@MainActor func userTypes(_ s: String) { for ch in s { let b = Array(String(ch).utf8); if c.key(b) { raw(b) } } }
@MainActor func logged() -> [String] { ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }

await sleep(5)
if rows().joined().replacingOccurrences(of: "\0", with: " ").contains("trust this folder") { raw(Array("\u{1b}[B".utf8)); await sleep(0.4); raw([13]); await sleep(4) }
print("box at start:", promptBox(rows: rows()))
if busy {
    userTypes("Write a 600 word essay about trees."); await sleep(0.4); raw([13]); c.promptSubmitted(); await sleep(3)
}
userTypes("hello wor")
_ = await wait(3) { promptBox(rows: rows()) == .draft }
c.send("[BOSS] NOTE reply with just OK")
userTypes("ld")
_ = await wait(15) { !c.isBusy }
let restored = await wait(5) { rows().contains { $0.contains("❯") && $0.contains("hello world") } }
print("draft restored with keys:", restored, "held:", c.heldSince != nil)
raw([13])
_ = await wait(busy ? 60 : 30) { logged().count >= (busy ? 3 : 2) }
print("prompts:", logged())
term.process.terminate()
let want = (busy ? ["\"Write a 600 word essay about trees.\""] : []) + ["\"[BOSS] NOTE reply with just OK\"", "\"hello world\""]
let ok = logged() == want && restored
print(ok ? "PASS" : "FAIL")
exit(ok ? 0 : 1)
