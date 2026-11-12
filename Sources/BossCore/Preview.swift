import Foundation
import Network

/// Live design preview (Q224): the review folder (`~/Downloads/claude-review`) served read-only at
/// a fixed URL, so Peter opens a design once in Chrome and that same tab reloads itself on every
/// save. `http://127.0.0.1:<previewPort>/<team>/<file>`. Teams never `open` it again.
/// A test instance gets its own port, so it never answers Peter's tab.
public func previewPort(isTest: Bool) -> UInt16 { isTest ? 47556 : 47555 }
public func previewURL(team: String, isTest: Bool) -> String { "http://127.0.0.1:\(previewPort(isTest: isTest))/\(team)/" }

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
}

/// The whole request handling, pure on purpose so it is testable without a socket.
/// `root` is the review folder. Only GET; only `Host: 127.0.0.1|localhost:<port>` (no DNS rebinding);
/// only files whose resolved path stays inside `root/<team>/` (no `..`, no symlink out).
public func previewRespond(root: String, method: String, target: String, host: String?, port: UInt16) -> PreviewResponse {
    func fail(_ s: Int, _ why: String) -> PreviewResponse { PreviewResponse(status: s, type: "text/plain", body: Data(why.utf8)) }
    guard ["127.0.0.1:\(port)", "localhost:\(port)"].contains(host ?? "") else { return fail(403, "bad host") }
    guard method == "GET" else { return fail(400, "GET only") }
    let raw = String(target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)[0])
    guard let path = raw.removingPercentEncoding else { return fail(400, "bad path") }
    var parts = path.split(separator: "/").map(String.init)
    let version = parts.first == "__version"
    if version { parts.removeFirst() }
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
    private let root: String, port: UInt16

    public init(root: String, port: UInt16) { self.root = root; self.port = port }

    public func start() { queue.async { self.listen() } }

    private func listen() {
        let root = root, port = port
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
            Self.receive(conn, Data(), root: root, port: port)
        }
        listener.start(queue: queue)
    }

    private static func receive(_ conn: NWConnection, _ buffer: Data, root: String, port: UInt16) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, done, error in
            guard error == nil else { conn.cancel(); return }
            let all = buffer + (data ?? Data())
            switch parseHTTP(all) {
            case .incomplete: if done { conn.cancel() } else { receive(conn, all, root: root, port: port) }
            case .invalid: conn.cancel()
            case .complete(let req):
                let r = previewRespond(root: root, method: req.method, target: req.path, host: req.headers["host"], port: port)
                var head = "HTTP/1.1 \(r.status) \(r.status == 200 ? "OK" : "Status")\r\nContent-Type: \(r.type)\r\n"
                head += "Content-Length: \(r.body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n"
                if let l = r.location { head += "Location: \(l)\r\n" }
                conn.send(content: Data((head + "\r\n").utf8) + r.body, completion: .contentProcessed { _ in conn.cancel() })
            }
        }
    }
}
