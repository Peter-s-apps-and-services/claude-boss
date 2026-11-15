import Foundation
import Network
import os

/// Who is calling. Every session gets its own hook token (`sessionToken(for:key:)`), so a
/// request speaks for exactly one session (Q34). The `boss` API also needs the caller's
/// process to sit under the manager session's process tree (Q16): a team, or anything that
/// copied a token, can report hook events for itself but cannot spawn, stop or press buttons.
public struct Caller: Sendable, Equatable {
    public let sessionID: String
    public let manager: Bool
    public init(sessionID: String, manager: Bool) { self.sessionID = sessionID; self.manager = manager }
}

/// The only paths any session may call; everything else needs the manager's process tree.
public let sessionPaths: Set<String> = ["/hook", "/status"]

/// Sent to a process outside the manager's tree that calls the API (the CLI prints it).
public let notManagerError = "only the Claude Boss manager session can run boss commands (this process is not part of it)"

/// One pending HTTP response. Answered at most once; `onGone` fires if the client
/// disconnects first (the user answered in the terminal, Claude Code cancelled the hook).
public final class Reply: @unchecked Sendable {
    private let conn: NWConnection
    private let queue: DispatchQueue
    private var sent = false            // touched only on `queue`
    public var onGone: (@MainActor () -> Void)?

    init(conn: NWConnection, queue: DispatchQueue) {
        self.conn = conn
        self.queue = queue
    }

    public func send(_ status: Int, _ body: Data = Data()) {
        queue.async { [self] in
            guard !sent else { return }      // second answer is a no-op by design
            sent = true
            conn.send(content: httpResponse(status: status, body: body),
                      completion: .contentProcessed { _ in self.conn.cancel() })
        }
    }

    /// Reads past the request: the only thing that can arrive is EOF or an error,
    /// which means the client gave up waiting.
    fileprivate func watchForHangup() {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1) { [self] _, _, done, error in
            guard done || error != nil else { return }
            guard !sent else { return }
            sent = true
            conn.cancel()
            DispatchQueue.main.async { MainActor.assumeIsolated { self.onGone?() } }
        }
    }
}

/// Loopback-only HTTP server for Claude Code hooks, the status line and the `boss` CLI.
public final class BossServer: @unchecked Sendable {
    public typealias Handler = @Sendable (HTTPRequest, Caller, Reply) -> Void
    /// A connection that has not sent a whole request by then is closed (slow or stuck clients).
    public static let readTimeout: TimeInterval = 10

    private let listener: NWListener
    private let key: String
    private let managerRoot = OSAllocatedUnfairLock<ProcessTree.Proc?>(initialState: nil)
    private let queue = DispatchQueue(label: "boss.server")
    private let handler: Handler
    private let readTimeout: TimeInterval

    /// `port` 0 binds any free port. `readTimeout` is shortened only by tests.
    /// `key` derives each session's token (`sessionToken(for:key:)`).
    public init(key: String, port: UInt16 = 0,
                readTimeout: TimeInterval = BossServer.readTimeout, handler: @escaping Handler) throws {
        precondition(key.count >= 32, "key too short")
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port == 0 ? .any : NWEndpoint.Port(rawValue: port)!)
        params.acceptLocalOnly = true
        params.allowLocalEndpointReuse = true   // a restart rebinds the port running sessions have baked in
        listener = try NWListener(using: params)
        self.key = key
        self.handler = handler
        self.readTimeout = readTimeout
    }

    /// Starts listening and reports the bound port once ready, or why it could not.
    public func start(onReady: @escaping @Sendable (Result<UInt16, Error>) -> Void) {
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                if let port = self?.listener.port?.rawValue { onReady(.success(port)) } else {
                    onReady(.failure(NSError(domain: "BossServer", code: 1,
                                             userInfo: [NSLocalizedDescriptionKey: "listener ready without a port"])))
                }
            case .failed(let error): Log.error("boss server failed: \(error)"); onReady(.failure(error))
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] conn in
            guard let self else { conn.cancel(); return }
            conn.start(queue: self.queue)
            let reading = Reading()
            self.queue.asyncAfter(deadline: .now() + self.readTimeout) { if !reading.done { conn.cancel() } }
            self.receive(conn, buffer: Data(), reading)
        }
        listener.start(queue: queue)
    }

    /// The manager session's root process (its PTY shell, which execs claude); nil when none
    /// runs. Its start time is kept, so a pid reused after the manager died never matches.
    public func setManagerRoot(_ pid: pid_t?) {
        let proc = pid.flatMap { ProcessTree.proc($0) }
        managerRoot.withLock { $0 = proc }
    }

    /// Stops listening (Q11: before rebinding the same port). Reports nothing to `onReady`.
    public func cancel() { listener.cancel() }

    /// Touched only on `queue`: true once a whole request (or a parse error) has arrived.
    private final class Reading: @unchecked Sendable { var done = false }

    private func receive(_ conn: NWConnection, buffer: Data, _ reading: Reading) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, done, error in
            guard let self else { conn.cancel(); return }
            if let error { Log.error("boss server receive error: \(error)"); conn.cancel(); return }
            let all = buffer + (data ?? Data())
            switch parseHTTP(all) {
            case .incomplete where requestHeaders(all).map(self.authenticate) == .some(nil):
                // Q35: a bad token is refused once the headers are in, before a large body is buffered.
                reading.done = true
                Reply(conn: conn, queue: self.queue).send(401, Data("{\"error\":\"bad token\"}".utf8))
            case .incomplete:
                if done { conn.cancel() } else { self.receive(conn, buffer: all, reading) }
            case .invalid(let why):
                reading.done = true
                Reply(conn: conn, queue: self.queue).send(400, Data("{\"error\":\"\(why)\"}".utf8))
            case .complete(let req):
                reading.done = true
                self.route(req, conn)
            }
        }
    }

    /// The session a request speaks for, or nil when its token is not that session's.
    private func authenticate(_ headers: [String: String]) -> String? {
        guard let id = headers["x-boss-session"], !id.isEmpty,
              tokensMatch(headers["x-boss-token"] ?? "", sessionToken(for: id, key: key)) else { return nil }
        return id
    }

    /// Whether the client end of `conn` is held by the manager's process tree.
    private func fromManager(_ conn: NWConnection) -> Bool {
        guard let root = managerRoot.withLock({ $0 }), let server = listener.port?.rawValue,
              case .hostPort(_, let client) = conn.endpoint else { return false }
        return ProcessTree.ownsConnection(root: root, clientPort: client.rawValue, serverPort: server)
    }

    private func route(_ req: HTTPRequest, _ conn: NWConnection) {
        let reply = Reply(conn: conn, queue: queue)
        guard let id = authenticate(req.headers) else {
            reply.send(401, Data("{\"error\":\"bad token\"}".utf8))
            return
        }
        let manager = !sessionPaths.contains(req.path)
        // A team (or anything outside the manager's tree) must never spawn, stop or press buttons.
        guard !manager || fromManager(conn) else {
            reply.send(403, Data("{\"error\":\"\(notManagerError)\"}".utf8))
            return
        }
        reply.watchForHangup()
        let caller = Caller(sessionID: id, manager: manager)
        DispatchQueue.main.async { self.handler(req, caller, reply) }
    }
}
