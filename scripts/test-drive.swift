#!/usr/bin/env swift
// Drives a background test instance (scripts/test-instance.sh) without taking focus from the user's front app.
//   swift scripts/test-drive.swift wid  <pid>              window id of the app's main window
//   swift scripts/test-drive.swift shot <pid> <out.png>    screenshot of that window, even behind other windows
//   swift scripts/test-drive.swift type <pid> <text>       types text into the app's focused view
//   swift scripts/test-drive.swift key  <pid> <keycode>    one key (36 Return, 53 Escape, 48 Tab)
//   swift scripts/test-drive.swift check <pid>             isActive (must be false) and z-order of the window
//   swift scripts/test-drive.swift frame <pid>             the window's bounds (x y w h, top-left origin)
//   swift scripts/test-drive.swift click <pid> <x> <y> [n] n clicks (default 1) at x,y points from the window's top-left
//   swift scripts/test-drive.swift drag <pid> <x> <y> <dx> <dy>  drags from x,y (window coords) by dx,dy
//   swift scripts/test-drive.swift act <scratch> <action> [k=v ...]   test-only drive API (no pid, no Accessibility):
//     log task=<t0001|position|title> (LOG, or TASK when no team log) · task-start task=... · hover tile=<name> (plan popover)
//     expand tile=<name> · collapse · close · peek name=<session> · type name=<session> text=<text, \r = Return>
//     width manager=<px> · window width=<px> · scroll [to=top|bottom] · text size=<9...18> · permission tile=<name> [tool=ask] ·
//     click tile=<name> card=<APPROVE|DENY|ALWAYS|IN TERMINAL|READ|SEND|option> · spawn team=<name> [dir= task= brief= model=] · update · update-click · update-apply · update-state · shot path=/abs/out.png
//     Prints the app's JSON reply; exit 1 on {"error":...}. <scratch> is the dir given to test-instance.sh.
//     From zsh: `S=<scratch> scripts/act <action> [k=v ...]` (a `D="swift ... act $S"; $D` variable is not word-split).
// type/key are unverified (see README, Developing): prefer /api/action type for terminals.
// Never use System Events keystrokes or `activate` on a test instance: they go to whatever is frontmost.
import AppKit

let a = CommandLine.arguments
func die(_ s: String) -> Never { FileHandle.standardError.write(Data((s + "\n").utf8)); exit(64) }

// act: drop a request in the test app's drive folder (TestDrive.swift) and wait for its answer.
if a.count >= 4, a[1] == "act" {
    let dir = URL(fileURLWithPath: a[2]).appendingPathComponent("home/Library/Application Support/ClaudeBoss-test/drive")
    guard FileManager.default.fileExists(atPath: dir.path) else { die("no \(dir.path): is the test instance running?") }
    var req = ["action": a[3]]
    for kv in a.dropFirst(4) { let p = kv.split(separator: "=", maxSplits: 1); if p.count == 2 { req[String(p[0])] = String(p[1]) } else { die("bad k=v: \(kv)") } }
    let id = UUID().uuidString, out = dir.appendingPathComponent(id + ".out")
    let tmp = dir.appendingPathComponent(id + ".tmp")
    try! JSONEncoder().encode(req).write(to: tmp)
    try! FileManager.default.moveItem(at: tmp, to: dir.appendingPathComponent(id + ".json"))   // atomic: never read half-written
    for _ in 0..<300 {
        if let d = FileManager.default.contents(atPath: out.path) {
            try? FileManager.default.removeItem(at: out)
            let text = String(decoding: d, as: UTF8.self)
            print(text)
            exit(text.contains("\"error\"") ? 1 : 0)
        }
        usleep(100_000)
    }
    try? FileManager.default.removeItem(at: dir.appendingPathComponent(id + ".json"))   // never replayed later
    die("no answer in 30 s (app not running, or not a test instance)")
}
guard a.count >= 3, let pid = pid_t(a[2]) else { die("usage: test-drive.swift wid|shot|type|key|check <pid> [arg]") }

func windowID() -> CGWindowID {
    let all = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
    // Layer -1: a background instance keeps its windows one level below normal.
    let mine = all.filter { ($0[kCGWindowOwnerPID as String] as? pid_t) == pid && (-1...0).contains($0[kCGWindowLayer as String] as? Int ?? 99) }
    let area = { (w: [String: Any]) -> Double in
        let b = w[kCGWindowBounds as String] as? [String: Double] ?? [:]
        return (b["Width"] ?? 0) * (b["Height"] ?? 0)
    }
    guard let w = mine.max(by: { area($0) < area($1) }), let id = w[kCGWindowNumber as String] as? CGWindowID else { die("no window for pid \(pid)") }
    return id
}

func bounds() -> CGRect {
    let all = CGWindowListCopyWindowInfo([.optionIncludingWindow], windowID()) as? [[String: Any]] ?? []
    guard let d = all.first?[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: d) else { die("no bounds") }
    return r
}

func mouse(_ type: CGEventType, _ p: CGPoint, clicks: Int64 = 1) {
    guard CGPreflightPostEventAccess() else { die("no permission to post events: grant Accessibility to this terminal") }
    guard let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left) else { die("CGEvent failed") }
    e.setIntegerValueField(.mouseEventClickState, value: clicks)
    // Route to our window even when another window covers that point (91/92: window under pointer, and that can handle it).
    for f in [91, 92] { e.setIntegerValueField(CGEventField(rawValue: UInt32(f))!, value: Int64(windowID())) }
    e.postToPid(pid)
    usleep(20_000)
}

func post(_ code: CGKeyCode, _ text: String? = nil) {
    // Without this grant (Privacy > Accessibility for the terminal) macOS drops the events silently.
    guard CGPreflightPostEventAccess() else { die("no permission to post events: grant Accessibility to this terminal") }
    for down in [true, false] {
        guard let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { die("CGEvent failed") }
        if let t = text { let u = Array(t.utf16); e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u) }
        e.postToPid(pid)
        usleep(5_000)
    }
}

switch a[1] {
case "wid": print(windowID())
case "check":
    print("isActive:", NSRunningApplication(processIdentifier: pid)?.isActive ?? false)
    let on = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [])
        .filter { (-1...0).contains($0[kCGWindowLayer as String] as? Int ?? 99) }
    let i = on.firstIndex { ($0[kCGWindowOwnerPID as String] as? pid_t) == pid }
    print("z-order:", i.map { "\($0) of \(on.count) (0 = front)" } ?? "not on screen")
case "shot":
    guard a.count == 4 else { die("shot needs <out.png>") }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = ["-x", "-o", "-l", String(windowID()), a[3]]   // -o: no shadow, -x: no sound
    try p.run(); p.waitUntilExit(); exit(p.terminationStatus)
case "frame": let r = bounds(); print(Int(r.minX), Int(r.minY), Int(r.width), Int(r.height))
case "click":
    guard a.count >= 5, let x = Double(a[3]), let y = Double(a[4]) else { die("click needs <x> <y> [n]") }
    let r = bounds(), p = CGPoint(x: r.minX + x, y: r.minY + y)
    for n in 1...Int64(max(1, a.count > 5 ? Int(a[5]) ?? 1 : 1)) { mouse(.leftMouseDown, p, clicks: n); mouse(.leftMouseUp, p, clicks: n) }
case "drag":
    guard a.count == 7, let x = Double(a[3]), let y = Double(a[4]), let dx = Double(a[5]), let dy = Double(a[6]) else { die("drag needs <x> <y> <dx> <dy>") }
    let r = bounds(), p = CGPoint(x: r.minX + x, y: r.minY + y)
    mouse(.leftMouseDown, p)
    for i in 1...10 { mouse(.leftMouseDragged, CGPoint(x: p.x + dx * Double(i) / 10, y: p.y + dy * Double(i) / 10)) }
    mouse(.leftMouseUp, CGPoint(x: p.x + dx, y: p.y + dy))
case "type":
    guard a.count == 4 else { die("type needs <text>") }
    for ch in a[3] { post(0, String(ch)) }
case "key":
    guard a.count == 4, let k = CGKeyCode(a[3]) else { die("key needs <keycode>") }
    post(k)
default: die("unknown command \(a[1])")
}
