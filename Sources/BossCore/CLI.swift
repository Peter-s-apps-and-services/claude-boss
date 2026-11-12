import Foundation

/// `boss` — the command the manager session runs to drive the app.
/// It is this same binary invoked as `ClaudeBoss cli ...`, so it shares types with the app.
public enum BossCLI {
    static let usage = """
    usage:
      boss list
      boss state           (JSON: afk, remote, dayClosed and when each changed; check before asking the user)
      boss spawn --name <team> --dir <abs dir> --task "<title>" [--brief "<text>"] [--model <m>]
      boss import <sessionID> --name <team> [--task "<title>"] [--force]
                           (resume a past Claude Code session in a tile; --force if it may be open elsewhere)
      boss stop <team>
      boss peek <team>     (print what the team's terminal shows right now)
      boss ask-run --cmd "<command>" --why "<one line>" [--interactive]
                           (popup asks the user to run it; the result is typed back to you as [BOSS] RUN RESULT)
      boss ask --question "<self-contained question>" [--options "a|b|c"] [--task <n>] [--team <name>]
                           (pins it in the user's Q&A tab; the reply comes as [BOSS] ANSWER Q<id>.
                            An option can carry a one or two sentence explanation shown under it:
                            --options "Ship now::tests pass, release today|Wait::hold until QA signs off")
      boss ask --done <id> (clears a question that no longer needs an answer)
      boss ask --from-queue <n>
                           (email watch: the app pins line n of queue.jsonl; never copy email text into a command)
      boss answer --question "<what the user asked>" --text "<markdown answer>" [--task <n>]
                           (saves a factual answer in the user's Q&A tab until they dismiss it; the same question replaces it)
      boss answer --list   (JSON: the saved answers)
      boss answer --done <id> (retires a saved answer that is wrong or stale)
      boss starter         (starter kit: the starter tasks with their guide files, the bundled skills and their state)
      boss starter install <skill>
                           (copies a bundled skill into the skills folder; never overwrites one the user owns or edited)
      boss starter add-tasks [--all]
                           (appends the missing starter tasks to Tasks.md; --all adds the ones this edition skips)
      boss idle-watch      (runs until stopped: prints "IDLE>2m: <team>" once per idle stretch; use it as a Monitor)
    """

    /// `env` is the caller's environment (BOSS_PORT, BOSS_TOKEN, BOSS_SESSION); tests pass their own.
    /// The app also checks that this process runs under the manager session (Q16).
    public static func run(_ args: [String], env: [String: String] = ProcessInfo.processInfo.environment) -> Int32 {
        guard let port = env["BOSS_PORT"], let secret = env["BOSS_TOKEN"], let session = env["BOSS_SESSION"] else {
            fputs("boss: only the Claude Boss manager session can run this (BOSS_TOKEN/BOSS_SESSION missing)\n", stderr)
            return 2
        }
        let token = (secret, session)
        guard let cmd = args.first else { fputs(usage + "\n", stderr); return 2 }
        switch cmd {
        case "list":
            return call("GET", "/api/list", nil, port: port, token: token)
        case "state":
            return call("GET", "/api/state", nil, port: port, token: token)
        case "spawn":
            guard let body = spawnBody(Array(args.dropFirst())) else { fputs(usage + "\n", stderr); return 2 }
            return call("POST", "/api/spawn", body, port: port, token: token)
        case "import":
            guard let body = importBody(Array(args.dropFirst())) else { fputs(usage + "\n", stderr); return 2 }
            return call("POST", "/api/import", body, port: port, token: token)
        case "ask-run":
            guard let body = askRunBody(Array(args.dropFirst())) else { fputs(usage + "\n", stderr); return 2 }
            return call("POST", "/api/ask-run", body, port: port, token: token)
        case "ask":
            guard let body = askBody(Array(args.dropFirst())) else { fputs(usage + "\n", stderr); return 2 }
            return call("POST", "/api/ask", body, port: port, token: token)
        case "answer":
            if args.dropFirst() == ["--list"] { return call("GET", "/api/answers", nil, port: port, token: token) }
            guard let body = answerBody(Array(args.dropFirst())) else { fputs(usage + "\n", stderr); return 2 }
            return call("POST", "/api/answer", body, port: port, token: token)
        case "peek":
            guard args.count == 2 else { fputs(usage + "\n", stderr); return 2 }
            let body = try! JSONEncoder().encode(["name": args[1]])
            return call("POST", "/api/peek", body, port: port, token: token)
        case "starter":
            switch Array(args.dropFirst()) {
            case []: return call("GET", "/api/starter", nil, port: port, token: token)
            case let a where a.count == 2 && a[0] == "install":
                return call("POST", "/api/starter/install", try! JSONEncoder().encode(["name": a[1]]), port: port, token: token)
            case ["add-tasks"], ["add-tasks", "--all"]:
                let all = args.last == "--all"
                return call("POST", "/api/starter/tasks", try! JSONEncoder().encode(["all": all]), port: port, token: token)
            default: fputs(usage + "\n", stderr); return 2
            }
        case "idle-watch":
            guard args.count == 1 else { fputs(usage + "\n", stderr); return 2 }
            var w = IdleWatch()
            while true {
                // ponytail: polls every 15s like the old script; fine for maxTeams tiles.
                if case (200, let data) = fetch("GET", "/api/list", nil, port: port, token: token),
                   let tiles = try? JSONDecoder().decode([IdleTile].self, from: data) {
                    for name in w.update(tiles.map { ($0.name, $0.state) }, now: Date()) { print("IDLE>2m: \(name)"); fflush(stdout) }
                }
                Thread.sleep(forTimeInterval: 15)
            }
        case "stop":
            // `stop <team>`, or `stop --name <team>` like spawn and import (a script used that and silently failed).
            let name = args.count == 3 && args[1] == "--name" ? args[2] : args.count == 2 ? args[1] : nil
            guard let name else { fputs(usage + "\n", stderr); return 2 }
            let body = try! JSONEncoder().encode(["name": name])
            return call("POST", "/api/stop", body, port: port, token: token)
        default:
            fputs("boss: unknown command '\(cmd)'\n" + usage + "\n", stderr)
            return 2
        }
    }

    /// Parses `--key value` pairs; rejects unknown flags and missing required ones.
    static func spawnBody(_ args: [String]) -> Data? {
        let allowed: Set<String> = ["name", "dir", "task", "brief", "model"]
        var fields: [String: String] = [:]
        var i = 0
        while i < args.count {
            let flag = args[i]
            guard flag.hasPrefix("--"), allowed.contains(String(flag.dropFirst(2))), i + 1 < args.count else {
                fputs("boss: bad argument '\(flag)'\n", stderr)
                return nil
            }
            fields[String(flag.dropFirst(2))] = args[i + 1]
            i += 2
        }
        guard fields["name"] != nil, fields["dir"] != nil, fields["task"] != nil else { return nil }
        return try? JSONEncoder().encode(fields)
    }

    /// `--cmd <c> --why <w> [--interactive]`; both cmd and why are required.
    static func askRunBody(_ args: [String]) -> Data? {
        var cmd: String?, why: String?, interactive = false
        var i = 0
        while i < args.count {
            switch args[i] {
            case "--interactive": interactive = true; i += 1
            case "--cmd" where i + 1 < args.count: cmd = args[i + 1]; i += 2
            case "--why" where i + 1 < args.count: why = args[i + 1]; i += 2
            default: fputs("boss: bad argument '\(args[i])'\n", stderr); return nil
            }
        }
        guard let cmd, !cmd.isEmpty, let why else { return nil }
        return try? JSONEncoder().encode(AskRunRequest(cmd: cmd, why: why, interactive: interactive))
    }

    /// `--question <q> [--options "a|b"] [--task <n>] [--team <name>]`, or `--done <id>` / `--from-queue <n>` alone.
    static func askBody(_ args: [String]) -> Data? {
        var r = AskRequest()
        var i = 0
        while i < args.count, i + 1 < args.count {
            let v = args[i + 1]
            switch args[i] {
            case "--question": r.question = v
            case "--options": r.options = parseAskOptions(v)
            case "--task": guard let n = Int(v) else { fputs("boss: --task needs a number\n", stderr); return nil }; r.task = n
            case "--team": r.team = v
            case "--done": r.done = v
            case "--from-queue": guard let n = Int(v) else { fputs("boss: --from-queue needs a line number\n", stderr); return nil }; r.fromQueue = n
            default: fputs("boss: bad argument '\(args[i])'\n", stderr); return nil
            }
            i += 2
        }
        guard i == args.count else { fputs("boss: '\(args[i])' needs a value\n", stderr); return nil }
        guard [r.done != nil, r.question != nil, r.fromQueue != nil].filter({ $0 }).count == 1 else { return nil }   // exactly one
        guard r.question != nil || (r.options == nil && r.task == nil && r.team == nil) else { fputs("boss: --done and --from-queue take only a value\n", stderr); return nil }
        return try? JSONEncoder().encode(r)
    }

    /// `--question <q> --text <markdown> [--task <n>]`, or `--done <id>` alone.
    static func answerBody(_ args: [String]) -> Data? {
        var r = AnswerRequest()
        var i = 0
        while i + 1 < args.count {
            let v = args[i + 1]
            switch args[i] {
            case "--question": r.question = v
            case "--text": r.text = v
            case "--task": guard let n = Int(v) else { fputs("boss: --task needs a number\n", stderr); return nil }; r.task = n
            case "--done": r.done = v
            default: fputs("boss: bad argument '\(args[i])'\n", stderr); return nil
            }
            i += 2
        }
        guard i == args.count else { fputs("boss: '\(args[i])' needs a value\n", stderr); return nil }
        if r.done != nil {
            guard r.question == nil, r.text == nil, r.task == nil else { fputs("boss: --done takes only an id\n", stderr); return nil }
        } else {
            guard r.question != nil, r.text != nil else { return nil }
        }
        return try? JSONEncoder().encode(r)
    }

    /// `<id> --name <team> [--task <t>] [--force]`; the app validates the values.
    static func importBody(_ args: [String]) -> Data? {
        guard let id = args.first, !id.hasPrefix("--") else { return nil }
        var name: String?, task: String?, force = false
        var i = 1
        while i < args.count {
            switch args[i] {
            case "--force": force = true; i += 1
            case "--name" where i + 1 < args.count: name = args[i + 1]; i += 2
            case "--task" where i + 1 < args.count: task = args[i + 1]; i += 2
            default: fputs("boss: bad argument '\(args[i])'\n", stderr); return nil
            }
        }
        guard let name, !name.isEmpty else { return nil }
        assert(!id.isEmpty)
        return try? JSONEncoder().encode(ImportRequest(id: id, name: name, task: task, force: force))
    }

    private struct IdleTile: Decodable { let name: String; let state: String }

    private static func call(_ method: String, _ path: String, _ body: Data?, port: String, token: (String, String)) -> Int32 {
        let (status, data) = fetch(method, path, body, port: port, token: token)
        guard status != 0 else { return 1 }
        let text = String(decoding: data, as: UTF8.self)
        if status == 200 { print(text) } else { fputs("boss: HTTP \(status) \(text)\n", stderr) }
        return status == 200 ? 0 : 1
    }

    /// Status 0 means no answer (the error is printed).
    private static func fetch(_ method: String, _ path: String, _ body: Data?, port: String, token: (String, String)) -> (Int, Data) {
        guard let url = URL(string: "http://127.0.0.1:\(port)\(path)") else { return (0, Data()) }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.httpMethod = method
        req.httpBody = body
        req.setValue(token.0, forHTTPHeaderField: "X-Boss-Token")
        req.setValue(token.1, forHTTPHeaderField: "X-Boss-Session")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var out: (Int, Data) = (0, Data())
        URLSession.shared.dataTask(with: req) { data, resp, error in
            defer { done.signal() }
            if let error { fputs("boss: \(error.localizedDescription)\n", stderr); return }
            out = ((resp as? HTTPURLResponse)?.statusCode ?? 0, data ?? Data())
        }.resume()
        done.wait()
        return out
    }
}
