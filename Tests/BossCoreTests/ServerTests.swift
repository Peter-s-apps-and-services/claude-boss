import Foundation
import Network
import Testing
@testable import BossCore

/// §4.3 integration: a real BossServer on a loopback socket, driven by raw HTTP.
struct ServerTests {
    static let key = String(repeating: "k", count: 32)
    /// Session "a"'s hook token.
    let session = sessionToken(for: "a", key: ServerTests.key)

    /// Each request the server hands to the app arrives here (on the main queue).
    final class Calls: @unchecked Sendable {
        let stream: AsyncStream<(HTTPRequest, Caller, Reply)>
        let push: AsyncStream<(HTTPRequest, Caller, Reply)>.Continuation
        init() { (stream, push) = AsyncStream.makeStream() }
    }

    func serve(readTimeout: TimeInterval = BossServer.readTimeout, answer: Bool = true) async throws -> (BossServer, UInt16, Calls) {
        let calls = Calls()
        let server = try BossServer(key: ServerTests.key, readTimeout: readTimeout) { req, caller, reply in
            calls.push.yield((req, caller, reply))
            if answer { reply.send(200, Data("ok \(req.path)".utf8)) }
        }
        let port: UInt16? = await withCheckedContinuation { c in server.start { c.resume(returning: try? $0.get()) } }
        return (server, try #require(port), calls)
    }

    /// Sends `bytes`, returns everything until the server closes (or `timeout`), and the client connection.
    func raw(_ port: UInt16, _ bytes: String, timeout: TimeInterval = 5, keep: ((NWConnection) -> Void)? = nil) async -> String {
        let conn = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
        let q = DispatchQueue(label: "test.client")
        conn.start(queue: q)
        conn.send(content: Data(bytes.utf8), completion: .idempotent)
        keep?(conn)
        return await withCheckedContinuation { c in
            final class Acc: @unchecked Sendable { var data = Data(); var over = false }
            let acc = Acc()
            @Sendable func finish() { guard !acc.over else { return }; acc.over = true; conn.cancel(); c.resume(returning: String(decoding: acc.data, as: UTF8.self)) }
            @Sendable func read() {
                conn.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { d, _, done, err in
                    if let d { acc.data += d }
                    if done || err != nil { finish() } else { read() }
                }
            }
            read()
            q.asyncAfter(deadline: .now() + timeout) { finish() }
        }
    }

    func get(_ path: String, token: String, as id: String = "a") -> String {
        "GET \(path) HTTP/1.1\r\nX-Boss-Token: \(token)\r\nX-Boss-Session: \(id)\r\nContent-Length: 0\r\n\r\n"
    }

    @Test func tokensGateTheAPI() async throws {
        let (server, port, calls) = try await serve()
        var it = calls.stream.makeAsyncIterator()
        #expect(await raw(port, get("/hook", token: "nope")).hasPrefix("HTTP/1.1 401"))
        // Q34: a token speaks only for its own session.
        #expect(await raw(port, get("/hook", token: session, as: "b")).hasPrefix("HTTP/1.1 401"))
        #expect(await raw(port, get("/hook", token: session)).hasSuffix("ok /hook"))
        #expect(try #require(await it.next()).1 == Caller(sessionID: "a", manager: false))
        #expect(await raw(port, get("/status", token: session)).hasSuffix("ok /status"))
        _ = await it.next()
        // Q16: a valid token is not enough for the API without the manager's process tree.
        let refused = await raw(port, get("/api/list", token: session))
        #expect(refused.hasPrefix("HTTP/1.1 403") && refused.contains(notManagerError))
        server.setManagerRoot(getpid())
        #expect(await raw(port, get("/api/list", token: session)).hasSuffix("ok /api/list"))
        #expect(try #require(await it.next()).1 == Caller(sessionID: "a", manager: true))
        server.setManagerRoot(nil)
        #expect(await raw(port, get("/api/list", token: session)).hasPrefix("HTTP/1.1 403"))
    }

    /// Q35: a bad token is refused from the headers alone, without waiting for the 4 MB body.
    @Test func badTokenRefusedBeforeTheBody() async throws {
        let (server, port, _) = try await serve(readTimeout: 30)
        _ = server
        let start = Date()
        let r = await raw(port, "POST /hook HTTP/1.1\r\nX-Boss-Token: nope\r\nX-Boss-Session: a\r\nContent-Length: \(maxBodyBytes)\r\n\r\n", timeout: 10)
        #expect(r.hasPrefix("HTTP/1.1 401"))
        #expect(Date().timeIntervalSince(start) < 3)
    }

    @Test func oversizedBodyIs400() async throws {
        let (server, port, _) = try await serve()
        _ = server
        let r = await raw(port, "POST /hook HTTP/1.1\r\nX-Boss-Token: \(session)\r\nX-Boss-Session: a\r\nContent-Length: \(maxBodyBytes + 1)\r\n\r\n")
        #expect(r.hasPrefix("HTTP/1.1 400") && r.contains("body too large"))
    }

    @Test func slowConnectionIsClosed() async throws {
        let (server, port, calls) = try await serve(readTimeout: 0.3)
        _ = server
        let start = Date()
        let r = await raw(port, "POST /hook HTTP/1.1\r\nX-Boss-Tok", timeout: 5)
        #expect(r.isEmpty)
        #expect(Date().timeIntervalSince(start) < 3)
        calls.push.finish()
        var n = 0
        for await _ in calls.stream { n += 1 }
        #expect(n == 0)
    }

    /// A held PermissionRequest: the app answers later (allow or deny) and the client gets that answer.
    @Test func heldReplyIsDeliveredLater() async throws {
        let (server, port, calls) = try await serve(answer: false)
        _ = server
        for decision in ["allow", "deny"] {
            async let response = raw(port, get("/hook", token: session))
            var it = calls.stream.makeAsyncIterator()
            let (_, caller, reply) = try #require(await it.next())
            #expect(caller == Caller(sessionID: "a", manager: false))
            try await Task.sleep(nanoseconds: 200_000_000)
            reply.send(200, permissionResponse(decision == "allow" ? .allow : .deny, suggestions: nil))
            reply.send(500)   // a second answer is a no-op
            let r = await response
            #expect(r.hasPrefix("HTTP/1.1 200") && r.contains("\"\(decision)\""))
        }
    }

    /// Hook round-trip over the socket: submit, working, Stop with NEEDS-HUMAN (red, and tool use
    /// does not clear it), the answer starts a turn, then idle; SessionEnd exits.
    @Test func hookRoundTrip() async throws {
        let (server, port, calls) = try await serve()
        _ = server
        var it = calls.stream.makeAsyncIterator()
        var state = TileState.starting
        func post(_ json: String) async throws -> TileState {
            let r = await raw(port, "POST /hook HTTP/1.1\r\nX-Boss-Token: \(session)\r\nX-Boss-Session: a\r\nContent-Length: \(json.utf8.count)\r\n\r\n\(json)")
            #expect(r.hasPrefix("HTTP/1.1 200"))
            let (req, _, _) = try #require(await it.next())
            state = nextState(state, event: try JSONDecoder().decode(HookPayload.self, from: req.body))
            return state
        }
        #expect(try await post(#"{"session_id":"a","hook_event_name":"UserPromptSubmit","prompt":"go"}"#) == .working)
        #expect(try await post(#"{"session_id":"a","hook_event_name":"PreToolUse","tool_name":"Bash"}"#) == .working)
        let red = try await post(#"{"session_id":"a","hook_event_name":"Stop","last_assistant_message":"done. NEEDS-HUMAN: pick A or B?"}"#)
        #expect(red == .asking("pick A or B?") && red.isNeedsYou)
        #expect(try await post(#"{"session_id":"a","hook_event_name":"PostToolUse","tool_name":"Bash"}"#).isNeedsYou)
        #expect(try await post(#"{"session_id":"a","hook_event_name":"UserPromptSubmit","prompt":"A"}"#) == .working)
        #expect(try await post(#"{"session_id":"a","hook_event_name":"Stop","last_assistant_message":"shipped A"}"#) == .idle)
        #expect(try await post(#"{"session_id":"a","hook_event_name":"SessionEnd"}"#) == .exited)
    }

    /// The client hangs up while the app holds the reply (Alex answered in the terminal): onGone fires.
    @Test func clientHangupFiresOnGone() async throws {
        let (server, port, calls) = try await serve(answer: false)
        _ = server
        final class Client: @unchecked Sendable { var conn: NWConnection? }
        let client = Client()
        Task { _ = await raw(port, get("/hook", token: session), timeout: 10) { client.conn = $0 } }
        var it = calls.stream.makeAsyncIterator()
        let (_, _, reply) = try #require(await it.next())
        let gone: Void? = await withCheckedContinuation { c in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { reply.onGone = { c.resume(returning: ()) } }
                client.conn?.cancel()
            }
        }
        #expect(gone != nil)
        reply.send(200)   // after hangup: ignored, no crash
    }
}

/// §4.3: every `boss` subcommand against a live server: the route, the body, and the exit code.
struct CLIServerTests {
    let session = sessionToken(for: "m", key: ServerTests.key)

    @Test func everySubcommandHitsItsRoute() async throws {
        let calls = ServerTests.Calls()
        let server = try BossServer(key: ServerTests.key) { req, caller, reply in
            calls.push.yield((req, caller, reply))
            reply.send(req.path == "/api/stop" ? 404 : 200, Data("{}".utf8))
        }
        let port: UInt16? = await withCheckedContinuation { c in server.start { c.resume(returning: try? $0.get()) } }
        server.setManagerRoot(getpid())   // the CLI runs in this process here; the child test covers the tree
        let env = ["BOSS_PORT": String(try #require(port)), "BOSS_TOKEN": session, "BOSS_SESSION": "m"]
        func run(_ args: [String], env: [String: String]? = nil) async -> Int32 {
            let e = env ?? ["BOSS_PORT": String(port!), "BOSS_TOKEN": session, "BOSS_SESSION": "m"]
            return await Task.detached { BossCLI.run(args, env: e) }.value
        }
        var it = calls.stream.makeAsyncIterator()
        func body(_ r: HTTPRequest) -> [String: AnyHashable] {
            ((try? JSONSerialization.jsonObject(with: r.body)) as? [String: AnyHashable]) ?? [:]
        }
        let cases: [([String], String, String, [String: AnyHashable], Int32)] = [
            (["list"], "GET", "/api/list", [:], 0),
            (["state"], "GET", "/api/state", [:], 0),
            (["spawn", "--name", "t", "--dir", "/d", "--task", "x"], "POST", "/api/spawn", ["name": "t", "dir": "/d", "task": "x"], 0),
            (["import", "abc", "--name", "t", "--force"], "POST", "/api/import", ["id": "abc", "name": "t", "force": true], 0),
            (["stop", "t"], "POST", "/api/stop", ["name": "t"], 1),
            (["peek", "t"], "POST", "/api/peek", ["name": "t"], 0),
            (["ask-run", "--cmd", "ls", "--why", "w"], "POST", "/api/ask-run", ["cmd": "ls", "why": "w", "interactive": false], 0),
            (["ask", "--question", "q?", "--options", "a|b"], "POST", "/api/ask", ["question": "q?", "options": ["a", "b"]], 0),
            (["ask", "--done", "3"], "POST", "/api/ask", ["done": "3"], 0),
            (["ask", "--from-queue", "2"], "POST", "/api/ask", ["fromQueue": 2], 0),
            (["ask", "--later", "2"], "POST", "/api/ask", ["fromQueue": 2, "again": true], 0),
            (["ask", "--list"], "GET", "/api/asks", [:], 0),
        ]
        for (args, method, path, want, exit) in cases {
            #expect(await run(args) == exit, "\(args)")
            let (req, caller, _) = try #require(await it.next())
            #expect(req.method == method && req.path == path, "\(args)")
            #expect(caller == Caller(sessionID: "m", manager: true))
            #expect(body(req) == want, "\(args)")
        }
        // Refused before any request: no token, bad flags, two ask modes at once.
        #expect(await run(["list"], env: ["BOSS_PORT": env["BOSS_PORT"]!]) == 2)
        #expect(await run(["spawn", "--name", "t"]) == 2)
        #expect(await run(["ask", "--question", "q", "--from-queue", "1"]) == 2)
        #expect(await run(["ask", "--from-queue", "x"]) == 2)
        #expect(await run(["nope"]) == 2)
        // Another session's token is refused by the server: exit 1.
        #expect(await run(["list"], env: env.merging(["BOSS_SESSION": "x"]) { _, b in b }) == 1)
        calls.push.finish()
        var extra = 0
        for await _ in calls.stream { extra += 1 }
        #expect(extra == 0)
    }
}

/// Q16 exit criterion, over a real socket with real processes: an API call is accepted only
/// from the manager's process tree, whatever token the caller holds. The caller runs as a
/// child of a "manager-like" shell; a process outside it (a team) gets a clear 403 at once.
struct ManagerTreeTests {
    static let key = String(repeating: "k", count: 32)
    let token = sessionToken(for: "m", key: ManagerTreeTests.key)
    /// The real `boss` CLI (this repo's app binary) when `swift build` has built it.
    static let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent(".build/debug/ClaudeBoss").path

    func serve() async throws -> (BossServer, UInt16) {
        let server = try BossServer(key: Self.key) { req, _, reply in reply.send(200, Data("ok \(req.path)".utf8)) }
        let port: UInt16? = await withCheckedContinuation { c in server.start { c.resume(returning: try? $0.get()) } }
        return (server, try #require(port))
    }

    /// Runs `script` under /bin/sh (its own root). `root` picks the manager root: the shell
    /// itself (the caller is inside the tree) or an unrelated `sleep` (the caller is a team).
    func run(_ script: String, port: UInt16, server: BossServer, inside: Bool) throws -> (Int32, String, TimeInterval) {
        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep"); sleeper.arguments = ["30"]
        try sleeper.run()
        defer { sleeper.terminate() }
        let sh = Process()
        sh.executableURL = URL(fileURLWithPath: "/bin/sh")
        // The root is registered before the call; `exit $?` stops sh from exec'ing the caller in
        // place, so the caller is a real descendant (as `boss` under claude's Bash tool is).
        sh.arguments = ["-c", "sleep 0.3; " + script + "; exit $?"]
        sh.environment = ["BOSS_PORT": String(port), "BOSS_TOKEN": token, "BOSS_SESSION": "m", "PATH": "/usr/bin:/bin"]
        let out = Pipe(); sh.standardOutput = out; sh.standardError = out
        try sh.run()
        server.setManagerRoot(inside ? sh.processIdentifier : sleeper.processIdentifier)
        let start = Date()
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        sh.waitUntilExit()
        return (sh.terminationStatus, text, Date().timeIntervalSince(start))
    }

    @Test func curlChildOfTheManagerIsAcceptedAndATeamIsRefused() async throws {
        let (server, port) = try await serve()
        let curl = "curl -s -H \"X-Boss-Token: $BOSS_TOKEN\" -H \"X-Boss-Session: $BOSS_SESSION\" http://127.0.0.1:$BOSS_PORT/api/list"
        let ok = try run(curl, port: port, server: server, inside: true)
        #expect(ok.1 == "ok /api/list")
        let team = try run(curl, port: port, server: server, inside: false)
        #expect(team.1.contains(notManagerError))
        // Hooks still work from anywhere with the session's own token.
        let hook = try run(curl.replacingOccurrences(of: "/api/list", with: "/hook"), port: port, server: server, inside: false)
        #expect(hook.1 == "ok /hook")
    }

    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: ManagerTreeTests.app), "run `swift build` first"))
    func realBossCLIWorksOnlyFromTheManagerTree() async throws {
        let (server, port) = try await serve()
        let cli = "'\(Self.app)' cli"
        for cmd in ["list", "state", "peek t", "stop t"] {
            let ok = try run("\(cli) \(cmd)", port: port, server: server, inside: true)
            #expect(ok.0 == 0 && ok.1.hasPrefix("ok /api/"), "\(cmd): \(ok.1)")
            let team = try run("\(cli) \(cmd)", port: port, server: server, inside: false)
            #expect(team.0 == 1 && team.1.contains(notManagerError), "\(cmd): \(team.1)")
            #expect(team.2 < 5)   // a clear refusal, never a hang
        }
    }
}
