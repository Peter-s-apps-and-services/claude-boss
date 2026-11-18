import Foundation
import Network

/// Live design preview (Q224): the review folder (`~/Downloads/claude-review`) served read-only at
/// a fixed URL, so Alex opens a design once in Chrome and that same tab reloads itself on every
/// save. `http://127.0.0.1:<previewPort>/<team>/<file>`. Teams never `open` it again.
/// A test instance gets its own port, so it never answers Alex's tab; Home gets its own pair, so
/// both apps can run at once (Home on 47555 left the work app's server failing to bind).
public func previewPort(isTest: Bool, isHome: Bool) -> UInt16 { (isHome ? 47557 : 47555) + (isTest ? 1 : 0) }
public func previewURL(team: String, port: UInt16) -> String { "http://127.0.0.1:\(port)/\(team)/" }

/// Polls the team folder's version once a second and reloads when it differs from `version`,
/// the one taken before the page was read (a save during the load still reloads).
/// The page keeps polling while the app is down, so a relaunch needs no reopen.
func reloadScript(_ team: String, _ version: String) -> String {
    "<script>(()=>{let v='\(version)';setInterval(async()=>{try{const t=await(await fetch('/__version/\(team)',{cache:'no-store'})).text();if(t!==v)location.reload()}catch(e){}},1000)})()</script>"
}

public struct PreviewResponse: Equatable, Sendable {
    public let status: Int
    public let type: String
    public let body: Data
    public var location: String? = nil
    /// The home page: no frames, and its own browsing context group, so a review page cannot read it.
    public var isolated = false
}

/// The whole request handling, pure on purpose so it is testable without a socket.
/// `root` is the review folder. Only GET; only `Host: 127.0.0.1|localhost:<port>` (no DNS rebinding);
/// only files whose resolved path stays inside `root/<team>/` (no `..`, no symlink out).
/// `tasks` is Tasks.md, read on each request to `/` (the home page) to show each folder's task.
/// `fetchDest` is the `Sec-Fetch-Dest` header: the home page answers only a top-level load, never a
/// page's `fetch` or frame, so a review page (or a script it loads) cannot read the task titles.
public func previewRespond(root: String, method: String, target: String, host: String?, port: UInt16,
                           tasks: String? = nil, fetchDest: String? = nil) -> PreviewResponse {
    func fail(_ s: Int, _ why: String) -> PreviewResponse { PreviewResponse(status: s, type: "text/plain", body: Data(why.utf8)) }
    guard ["127.0.0.1:\(port)", "localhost:\(port)"].contains(host ?? "") else { return fail(403, "bad host") }
    guard method == "GET" else { return fail(400, "GET only") }
    let raw = String(target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)[0])
    guard let path = raw.removingPercentEncoding else { return fail(400, "bad path") }
    var parts = path.split(separator: "/").map(String.init)
    let version = parts.first == "__version"
    if version { parts.removeFirst() }
    if parts.isEmpty, !version, path == "/" {
        guard fetchDest == nil || fetchDest == "document" else { return fail(403, "open it in a tab") }
        let text = tasks.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }
        return PreviewResponse(status: 200, type: "text/html; charset=utf-8", body: Data(previewHome(root: root, tasks: text).utf8), isolated: true)
    }
    guard let team = parts.first, !parts.contains(where: { $0 == ".." || $0 == "." || $0.hasPrefix(".") }) else {
        return fail(404, "open http://127.0.0.1:\(port)/<team>/")
    }
    let rootURL = URL(fileURLWithPath: root).resolvingSymlinksInPath()
    let teamDir = rootURL.appendingPathComponent(team).path + "/"
    let file = URL(fileURLWithPath: rootURL.path + "/" + parts.joined(separator: "/")).resolvingSymlinksInPath()
    guard (file.path + "/").hasPrefix(teamDir) else { return fail(403, "outside \(team)/") }
    if version { return PreviewResponse(status: 200, type: "text/plain", body: Data(folderVersion(teamDir).utf8)) }
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isDir) else { return fail(404, "not found") }
    if isDir.boolValue {
        // Relative links in the page need the trailing slash.
        guard path.hasSuffix("/") else { return PreviewResponse(status: 301, type: "text/plain", body: Data(), location: path + "/") }
        let index = file.appendingPathComponent("index.html")
        if FileManager.default.fileExists(atPath: index.path) { return page(index, team, teamDir) }
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: file.path)) ?? [])
            .filter { !$0.hasPrefix(".") }.sorted()
        let links = names.map { "<li><a href=\"\(htmlEscape($0))\">\(htmlEscape($0))</a></li>" }.joined()
        return PreviewResponse(status: 200, type: "text/html; charset=utf-8",
                               body: Data("<!doctype html><title>\(htmlEscape(team))</title><ul>\(links)</ul>\(reloadScript(team, folderVersion(teamDir)))".utf8))
    }
    return page(file, team, teamDir)
}

/// One review page for the home list.
struct HomePage {
    let team: String, file: String, title: String, modified: Date
}

/// Every .html under each team folder that `previewRespond` would serve (resolved path inside the folder).
func homePages(root: String) -> [HomePage] {
    let fm = FileManager.default
    let rootURL = URL(fileURLWithPath: root).resolvingSymlinksInPath()
    var out: [HomePage] = []
    // "__version" is the reload endpoint, never a folder previewRespond serves.
    let teams = ((try? fm.contentsOfDirectory(atPath: rootURL.path)) ?? []).filter { !$0.hasPrefix(".") && $0 != "__version" }
    for team in teams {
        let teamDir = rootURL.appendingPathComponent(team).path + "/"
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey]
        guard let walk = fm.enumerator(at: URL(fileURLWithPath: teamDir), includingPropertiesForKeys: nil,
                                       options: [.skipsHiddenFiles]) else { continue }
        for case let url as URL in walk where ["html", "htm"].contains(url.pathExtension.lowercased()) {
            let real = url.resolvingSymlinksInPath()
            guard real.path.hasPrefix(teamDir), let v = try? real.resourceValues(forKeys: keys), v.isRegularFile == true else { continue }
            let rel = String(url.standardizedFileURL.path.dropFirst(URL(fileURLWithPath: teamDir).standardizedFileURL.path.count + 1))
            let date = v.contentModificationDate ?? .distantPast
            out.append(HomePage(team: team, file: rel, title: htmlTitle(real), modified: date))
        }
    }
    return out.sorted { $0.modified != $1.modified ? $0.modified > $1.modified : ($0.team, $0.file) < ($1.team, $1.file) }
}

/// The page's `<title>`, from its first 64 KB; "" when it has none.
func htmlTitle(_ file: URL) -> String {
    guard let h = try? FileHandle(forReadingFrom: file) else { return "" }
    defer { try? h.close() }
    let head = String(decoding: (try? h.read(upToCount: 65_536)) ?? Data(), as: UTF8.self)
    guard let open = head.range(of: "<title", options: .caseInsensitive),
          let gt = head[open.upperBound...].firstIndex(of: ">"),
          let close = head[gt...].range(of: "</title>", options: .caseInsensitive) else { return "" }
    let raw = head[head.index(after: gt)..<close.lowerBound].split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return decodeEntities(raw)
}

/// Numeric entities and the named ones titles use; anything else stays as written.
func decodeEntities(_ s: String) -> String {
    let named = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "mdash": "—", "ndash": "–",
                 "middot": "·", "hellip": "…", "rsquo": "’", "lsquo": "‘", "ldquo": "“", "rdquo": "”", "rarr": "→", "times": "×"]
    return s.replacing(/&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[a-zA-Z]{2,8});/) { m in
        let e = String(m.1)
        if e.hasPrefix("#") {
            let n = e.dropFirst().lowercased()
            let code = n.hasPrefix("x") ? UInt32(n.dropFirst(), radix: 16) : UInt32(n)
            return code.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? String(m.0)
        }
        return named[e] ?? String(m.0)
    }
}

/// The task a review folder belongs to: its team's open task (first by priority), else its last closed one.
func homeTask(_ team: String, _ items: [TaskItem]) -> TaskItem? {
    let mine = items.filter { $0.team == team }
    return mine.first { [.todo, .running, .waiting].contains($0.status) } ?? mine.last
}

/// The home page at `/`: every review page, newest first, built on each request so it is never stale.
/// It only links; each page is still served by the per-folder rules above.
func previewHome(root: String, tasks: String?) -> String {
    let items = tasks.map { parseTasks($0).items } ?? []
    let pages = homePages(root: root)
    let fmt = DateFormatter()
    fmt.locale = Locale(identifier: "en_US_POSIX")   // Gregorian year whatever the Mac's calendar
    fmt.dateFormat = "yyyy-MM-dd HH:mm"
    func enc(_ s: String) -> String {
        s.split(separator: "/", omittingEmptySubsequences: false)
            .map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/?#;"))) ?? "" }
            .joined(separator: "/")
    }
    let rows = pages.map { p -> String in
        let task = homeTask(p.team, items)
        let status = task.map { String(describing: $0.status) } ?? "none"
        let closed = task.map { $0.status == .done || $0.status == .cancelled } ?? false
        let href = "/" + enc(p.team) + "/" + (p.file == "index.html" ? "" : enc(p.file))
        let taskCell = task.map { "<span class=\"st \(status)\">\(status)</span> \(htmlEscape($0.title))" }
            ?? "<span class=\"st none\">no task</span>"
        return "<tr\(closed ? " data-closed" : "")><td><a href=\"\(htmlEscape(href))\">\(htmlEscape(p.title.isEmpty ? p.file : p.title))</a>"
            + "<div class=\"sub\">\(htmlEscape(p.team))/\(htmlEscape(p.file))</div></td>"
            + "<td class=\"when\">\(fmt.string(from: p.modified))</td><td class=\"task\">\(taskCell)</td></tr>"
    }.joined(separator: "\n")
    let folders = Set(pages.map(\.team)).count
    return """
    <!doctype html><html lang="en" data-theme="light"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
    <title>Review pages</title>
    <style>
    /* palette and clamp copied from the readable-text starter skill: keep the two in step */
    :root{--bg:#f3ebd8;--fg:#2a2118;--muted:#554534;--rule:#d3c3a2;--link:#7a2d10;--field:#fbf6ea;color-scheme:light;font-size:clamp(1rem,.6875rem + .390625vw,1.15625rem)}
    @media (max-resolution:1.5dppx),(-webkit-max-device-pixel-ratio:1.5){:root{font-size:clamp(1.0625rem,.75rem + .390625vw,1.21875rem)}body{-webkit-text-stroke:.3px currentColor}:is(h1,th,a,label,button,.st){-webkit-text-stroke:0}}
    body{background:var(--bg);color:var(--fg);font:400 1.125rem/1.55 -apple-system,BlinkMacSystemFont,"Helvetica Neue",sans-serif;
      max-width:1100px;margin:0 auto;text-rendering:optimizeLegibility;padding:2rem 16px 4rem}
    h1{font-size:2rem;line-height:1.2;margin:0 0 .4rem}
    .lede{color:var(--muted);margin:0 0 1.2rem}
    .bar{display:flex;flex-wrap:wrap;gap:.6rem 1.2rem;align-items:center;margin:0 0 1rem}
    input[type=search]{font:inherit;padding:.45em .7em;border:1px solid var(--rule);border-radius:6px;background:var(--field);color:var(--fg);flex:1 1 18rem;max-width:28rem}
    label{color:var(--fg);cursor:pointer;display:inline-flex;align-items:center;gap:.45em}
    input[type=checkbox]{width:1.1em;height:1.1em;accent-color:var(--link);margin:0}
    table{width:100%;border-collapse:collapse;font-variant-numeric:tabular-nums}
    th,td{padding:.75em .75em;text-align:left;border-bottom:1px solid var(--rule);vertical-align:top}
    th{font-size:1rem;color:var(--fg);font-weight:600}
    a{color:var(--link);text-underline-offset:.15em;font-weight:600}
    .sub{color:var(--muted);font-size:1rem;overflow-wrap:anywhere}
    .when{white-space:nowrap;color:var(--muted)}
    .task{max-width:34rem}
    .st{display:inline-block;font-size:.85rem;font-weight:600;padding:.05em .5em;border-radius:4px;margin-right:.3em;border:1px solid}
    .st.running{color:#1d5f2f;background:#e3f2e6;border-color:#a9d3b3}.st.waiting{color:#7a4b00;background:#fdf0d8;border-color:#ebc988}
    .st.todo{color:#28466e;background:#e6eef8;border-color:#b3c7e2}.st.done,.st.cancelled{color:var(--muted);background:#e8ddc4;border-color:var(--rule)}
    .st.none{color:var(--muted);background:transparent;border:1px dashed var(--rule)}
    #empty{color:var(--muted);display:none}
    @media (max-width:640px){thead{display:none}body{line-height:1.7}tr{display:block;padding:.6em 0;border-bottom:1px solid var(--rule)}td{display:block;border:0;padding:.15em 0}}
    </style>
    <h1>Review pages</h1>
    <p class="lede"><span id="n">\(pages.count)</span> of \(pages.count) pages in \(folders) folders, newest first. Reload for the latest.</p>
    <div class="bar"><input type="search" id="q" placeholder="Filter by title, folder, file or task" aria-label="Filter">
    <label><input type="checkbox" id="hide"> Hide pages of done or cancelled tasks</label></div>
    <table><thead><tr><th>Page</th><th>Last changed</th><th>Task</th></tr></thead><tbody>
    \(rows)
    </tbody></table><p id="empty">No page matches.</p>
    <script>(()=>{const q=document.getElementById('q'),h=document.getElementById('hide'),rows=[...document.querySelectorAll('tbody tr')],e=document.getElementById('empty'),c=document.getElementById('n');
    try{h.checked=localStorage.getItem('hideClosed')==='1'}catch(x){}
    const run=()=>{const t=q.value.trim().toLowerCase();let n=0;for(const r of rows){const show=(!h.checked||!r.hasAttribute('data-closed'))&&(!t||r.textContent.toLowerCase().includes(t));r.hidden=!show;if(show)n++}e.style.display=n?'none':'block';c.textContent=n};
    q.addEventListener('input',run);h.addEventListener('change',()=>{try{localStorage.setItem('hideClosed',h.checked?'1':'0')}catch(x){}run()});run()})()</script>
    """
}

private func page(_ file: URL, _ team: String, _ teamDir: String) -> PreviewResponse {
    let version = folderVersion(teamDir)   // before the read, so a save in between still reloads
    guard var data = try? Data(contentsOf: file) else { return PreviewResponse(status: 404, type: "text/plain", body: Data("unreadable".utf8)) }
    let type = mimeType(file.pathExtension)
    if type.hasPrefix("text/html") { data += Data(reloadScript(team, version).utf8) }   // browsers run a trailing script fine
    return PreviewResponse(status: 200, type: type, body: data)
}

/// Changes whenever any file in the folder is added, removed or saved.
func folderVersion(_ dir: String) -> String {
    var latest = 0.0, count = 0
    let keys: [URLResourceKey] = [.contentModificationDateKey]
    // ponytail: walks the folder each poll; fine for a handful of review files, cache if folders get big.
    for case let url as URL in FileManager.default.enumerator(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: keys) ?? .init() {
        count += 1
        let t = (try? url.resourceValues(forKeys: Set(keys)).contentModificationDate?.timeIntervalSince1970) ?? 0
        latest = max(latest, t)
    }
    return "\(count)-\(latest)"
}

func mimeType(_ ext: String) -> String {
    switch ext.lowercased() {
    case "html", "htm": "text/html; charset=utf-8"
    case "css": "text/css; charset=utf-8"
    case "js", "mjs": "text/javascript; charset=utf-8"
    case "json": "application/json"
    case "svg": "image/svg+xml"
    case "png": "image/png"
    case "jpg", "jpeg": "image/jpeg"
    case "gif": "image/gif"
    case "webp": "image/webp"
    case "pdf": "application/pdf"
    case "woff2": "font/woff2"
    case "md", "txt": "text/plain; charset=utf-8"
    default: "application/octet-stream"
    }
}

private func htmlEscape(_ s: String) -> String {
    s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: "\"", with: "&quot;")
}

/// Loopback-only listener. On failure (port busy, sleep/wake) it retries every 10 s: previews are optional.
public final class PreviewServer: @unchecked Sendable {
    private var listener: NWListener?   // touched only on `queue`
    private let queue = DispatchQueue(label: "boss.preview")
    private let root: String, port: UInt16, tasks: String?

    public init(root: String, port: UInt16, tasks: String? = nil) { self.root = root; self.port = port; self.tasks = tasks }

    public func start() { queue.async { self.listen() } }

    private func listen() {
        let root = root, port = port, tasks = tasks
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port)!)
        params.acceptLocalOnly = true
        params.allowLocalEndpointReuse = true
        guard let listener = try? NWListener(using: params) else { return }
        self.listener = listener
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard case .failed(let e) = state, let self else { return }
            Log.error("preview server failed: \(e)")
            listener?.cancel()
            self.queue.asyncAfter(deadline: .now() + 10) { self.listen() }
        }
        listener.newConnectionHandler = { [queue] conn in
            conn.start(queue: queue)
            queue.asyncAfter(deadline: .now() + BossServer.readTimeout) { conn.cancel() }
            Self.receive(conn, Data(), root: root, port: port, tasks: tasks)
        }
        listener.start(queue: queue)
    }

    private static func receive(_ conn: NWConnection, _ buffer: Data, root: String, port: UInt16, tasks: String?) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, done, error in
            guard error == nil else { conn.cancel(); return }
            let all = buffer + (data ?? Data())
            switch parseHTTP(all) {
            case .incomplete: if done { conn.cancel() } else { receive(conn, all, root: root, port: port, tasks: tasks) }
            case .invalid: conn.cancel()
            case .complete(let req):
                let r = previewRespond(root: root, method: req.method, target: req.path, host: req.headers["host"], port: port,
                                       tasks: tasks, fetchDest: req.headers["sec-fetch-dest"])
                var head = "HTTP/1.1 \(r.status) \(r.status == 200 ? "OK" : "Status")\r\nContent-Type: \(r.type)\r\n"
                head += "Content-Length: \(r.body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n"
                if let l = r.location { head += "Location: \(l)\r\n" }
                if r.isolated { head += "Cross-Origin-Opener-Policy: same-origin\r\nX-Frame-Options: DENY\r\n" }
                conn.send(content: Data((head + "\r\n").utf8) + r.body, completion: .contentProcessed { _ in conn.cancel() })
            }
        }
    }
}
