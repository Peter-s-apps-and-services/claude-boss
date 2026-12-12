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
      boss ask --question "<self-contained question>" [--options "a|b|c"] [--task <id or n>] [--team <name>] [--note '<context>']
                           (pins it in the user's NEEDS YOU window; the reply comes as [BOSS] ANSWER Q<id>.
                            An option can carry a one or two sentence explanation shown under it:
                            --options "Ship now::tests pass, release today|Wait::hold until QA signs off";
                            --note shows markdown context above the question, under NOTE)
      boss ask --question "<q>" --followup <id> --note '<your answer to their question>' [other ask flags]
                           (the user answered Q<id> with a question: re-pin it; the sheet shows "You asked" + "Answer" above it)
      boss ask --done <id> (clears a question that no longer needs an answer)
      boss ask --list      (JSON: the open pinned questions: id, question, options, task, taskID, team; follow-ups also followup, asked, note)
      boss ask --from-queue <n>
                           (email watch: the app pins line n of queue.jsonl; never copy email text into a command)
      boss ask --later <n>  (email watch: pin line n again after a Later answer)
      boss answer --question "<what the user asked>" --text "<markdown answer>" [--task <id or n>]
                           (saves a factual answer in the user's SAVED tab until they dismiss it; the same question replaces it)
      boss answer --find <words> (JSON: up to 20 saved answers holding every word, newest first)
      boss answer --list   (JSON: every saved answer; can be long, prefer --find)
      boss answer --done <id> (retires a saved answer that is wrong or stale)
      boss starter         (starter kit: the starter tasks with their guide files, the bundled skills and their state)
      boss starter install <skill>
                           (copies a bundled skill into the skills folder; never overwrites one the user owns or edited)
      boss starter add-tasks [--all]
                           (appends the missing starter tasks to Tasks.md; --all adds the ones this edition skips)
      boss task <id> [--status todo|running|waiting|done|cancelled] [--title "<t>"] [--team <name>] [--dir <abs dir>]
                [--waiting "<who> - <what>"] [--note "<text>"] [--add-note "<text>"]
                           (edits that Tasks.md line; "" clears team, dir, waiting or note; leaving waiting clears --waiting;
                            a value with "|", a line break or a ^t.... token is refused. Prints the new line)
      boss task add --title "<t>" [same flags] [--top]
                           (adds a line after the last task, or first with --top; prints it with its new ^id)
      boss review list     (JSON: the items in the user's REVIEW (id, task, title, team, path, note) plus skipped ones)
      boss review skip <id|path>... / boss review unskip <id|path>...
                           (skip: the log line becomes "- [-]" and leaves REVIEW, not marked reviewed; unskip puts "- [ ]" back.
                            id = tk7q2.42.k3x9 from the list; a path must match one item. A ref that matches nothing:
                            nothing is written. A log that changed meanwhile: its ids are refused, other logs written)
      boss idle-watch      (runs until stopped: prints "IDLE>2m: <team>" once per idle stretch; use it as a Monitor)
      boss plan-check <team | log path>
                           (release gate: OK when the review items in the team's last ## Plan are all [x],
                            else REFUSE and the open ones; exit 0 / 1, 2 if unreadable. <team> = its tile name. Any session)
      boss log <team> "<line>"
                           (appends "- HH:MM <line>" to Logs/<team>.md under today's "## YYYY-MM-DD" heading,
                            adding the heading when the log's last ## heading is not today's. Any session)
      boss diag export [--out <dir>]
                           (writes one privacy-safe diagnostics zip, default ~/Downloads, prints its path; nothing is uploaded.
                            Any terminal: "/Applications/Claude Boss.app/Contents/MacOS/ClaudeBoss" cli diag export)
    """

    /// Reads a log file only, so teams run it too (no manager token). A name resolves in BOSS_LOGS.
    static func planCheckCommand(_ args: [String], env: [String: String]) -> Int32 {
        guard args.count == 1, let arg = args.first, !arg.isEmpty else { fputs(usage + "\n", stderr); return 2 }
        let path: String
        if arg.contains("/") { path = arg }
        // Logs carry the tile prefix (home-, test-): without BOSS_TEAM_PREFIX a name could read another team's log.
        else if let logs = env["BOSS_LOGS"], !logs.isEmpty, let prefix = env["BOSS_TEAM_PREFIX"], !arg.hasPrefix(".") {
            path = logs + "/" + prefixedTeamName(arg, prefix: prefix) + ".md"
        } else if env["BOSS_LOGS"] != nil && env["BOSS_TEAM_PREFIX"] == nil {
            fputs("boss: BOSS_TEAM_PREFIX is not set: this session started before the app set it; restart the tile or pass the log path\n", stderr); return 2
        } else { fputs("boss: plan-check needs the log path (BOSS_LOGS is not set or the name is invalid)\n", stderr); return 2 }
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
            print("REFUSE: cannot read \(path)"); return 2
        }
        let r = planCheck(text, path: path)
        print(r.message)
        return r.ok ? 0 : 1
    }

    /// `boss log <team> "<line>"`: appends a timestamped line to the team's log. No manager token, like plan-check.
    static func logCommand(_ args: [String], env: [String: String]) -> Int32 {
        guard args.count == 2, !args[0].isEmpty else { fputs("usage: boss log <team> \"<line>\"\n", stderr); return 2 }
        guard let logs = env["BOSS_LOGS"], !logs.isEmpty, let prefix = env["BOSS_TEAM_PREFIX"] else {
            fputs("boss: BOSS_LOGS or BOSS_TEAM_PREFIX is not set: run it in a Claude Boss session (restart a tile started before the app set them)\n", stderr); return 2
        }
        guard isSafeLogName(args[0]) else { fputs("boss: bad team name '\(args[0])' (letters, digits, - _ . only)\n", stderr); return 2 }
        if let err = appendTeamLog(logs: logs, file: prefixedTeamName(args[0], prefix: prefix), line: args[1]) {
            fputs("boss: \(err)\n", stderr); return 1
        }
        return 0
    }

    /// `boss diag export`: no manager token needed, so a tester runs it from any terminal.
    static func diagCommand(_ args: [String], env: [String: String]) -> Int32 {
        guard args.first == "export", args.count == 1 || (args.count == 3 && args[1] == "--out") else {
            fputs("usage: boss diag export [--out <dir>]\n", stderr); return 2
        }
        let fm = FileManager.default
        // The real home: under CFFIXED_USER_HOME paths still carry it.
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        let isTest = env["BOSS_VAULT"] != nil
        let info = Bundle.main.infoDictionary
        let edition = Edition(info: info, home: home, isTest: isTest)
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(edition.supportDirName(isTest: isTest), isDirectory: true)
        let out = args.count == 3 ? URL(fileURLWithPath: expandPath(args[2], home: home))
            : fm.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let version = "\(info?["CFBundleShortVersionString"] as? String ?? "dev") (\(info?["BossGitSha"] as? String ?? "?"))"
        do {
            try fm.createDirectory(at: out, withIntermediateDirectories: true)
            let zip = try Diagnostics.exportNow(support: support, home: home, edition: edition, isTest: isTest,
                                                bossVersion: version, outDir: out)
            print(zip.path)
            return 0
        } catch {
            fputs("boss: diagnostics not written: \(error.localizedDescription)\n", stderr)
            return 1
        }
    }

    /// `env` is the caller's environment (BOSS_PORT, BOSS_TOKEN, BOSS_SESSION); tests pass their own.
    /// The app also checks that this process runs under the manager session (Q16).
    public static func run(_ args: [String], env: [String: String] = ProcessInfo.processInfo.environment) -> Int32 {
        if args.first == "plan-check" { return planCheckCommand(Array(args.dropFirst()), env: env) }
        if args.first == "diag" { return diagCommand(Array(args.dropFirst()), env: env) }
        if args.first == "log" { return logCommand(Array(args.dropFirst()), env: env) }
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
            if args.dropFirst() == ["--list"] { return call("GET", "/api/asks", nil, port: port, token: token) }
            guard let body = askBody(Array(args.dropFirst())) else { fputs(usage + "\n", stderr); return 2 }
            return call("POST", "/api/ask", body, port: port, token: token)
        case "answer":
            if args.dropFirst() == ["--list"] { return call("GET", "/api/answers", nil, port: port, token: token) }
            if args.count > 1, args[1] == "--find" {
                guard let body = answerFindBody(Array(args.dropFirst(2))) else { fputs(usage + "\n", stderr); return 2 }
                return call("POST", "/api/answers/find", body, port: port, token: token)
            }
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
        case "task":
            guard let body = taskBody(Array(args.dropFirst())) else { fputs(usage + "\n", stderr); return 2 }
            return call("POST", "/api/task", body, port: port, token: token)
        case "review":
            if args.dropFirst() == ["list"] { return call("GET", "/api/review", nil, port: port, token: token) }
            guard let body = reviewBody(Array(args.dropFirst())) else { fputs(usage + "\n", stderr); return 2 }
            return call("POST", "/api/review/skip", body, port: port, token: token)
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

    /// `--question <q> [--options "a|b"] [--task <id or n>] [--team <name>] [--note <text>] [--followup <id>]`, or `--done <id>` / `--from-queue <n>` alone.
    static func askBody(_ args: [String]) -> Data? {
        var r = AskRequest()
        var i = 0
        while i < args.count, i + 1 < args.count {
            let v = args[i + 1]
            switch args[i] {
            case "--question": r.question = v
            case "--options": r.options = parseAskOptions(v)
            case "--task": if let n = Int(v) { r.task = n } else { r.taskID = v.hasPrefix("^") ? String(v.dropFirst()) : v }
            case "--team": r.team = v
            case "--followup": r.followup = v
            case "--note": r.note = v
            case "--done": r.done = v
            case "--from-queue": guard let n = Int(v) else { fputs("boss: --from-queue needs a line number\n", stderr); return nil }; r.fromQueue = n
            case "--later": guard let n = Int(v) else { fputs("boss: --later needs a line number\n", stderr); return nil }; r.fromQueue = n; r.again = true
            default: fputs("boss: bad argument '\(args[i])'\n", stderr); return nil
            }
            i += 2
        }
        guard i == args.count else { fputs("boss: '\(args[i])' needs a value\n", stderr); return nil }
        guard [r.done != nil, r.question != nil, r.fromQueue != nil].filter({ $0 }).count == 1 else { return nil }   // exactly one
        guard r.question != nil || (r.followup == nil && r.note == nil) else { fputs("boss: --followup and --note need --question\n", stderr); return nil }
        guard r.followup == nil || r.note != nil else { fputs("boss: --followup needs --note\n", stderr); return nil }
        guard r.question != nil || (r.options == nil && r.task == nil && r.taskID == nil && r.team == nil) else { fputs("boss: --done, --from-queue and --later take only a value\n", stderr); return nil }
        return try? JSONEncoder().encode(r)
    }

    /// `--find <words>`: the words joined as one query; nil when there are none.
    static func answerFindBody(_ words: [String]) -> Data? {
        let q = words.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? nil : try? JSONEncoder().encode(["query": q])
    }

    /// `--question <q> --text <markdown> [--task <id or n>]`, or `--done <id>` alone.
    static func answerBody(_ args: [String]) -> Data? {
        var r = AnswerRequest()
        var i = 0
        while i + 1 < args.count {
            let v = args[i + 1]
            switch args[i] {
            case "--question": r.question = v
            case "--text": r.text = v
            case "--task": if let n = Int(v) { r.task = n } else { r.taskID = v.hasPrefix("^") ? String(v.dropFirst()) : v }
            case "--done": r.done = v
            default: fputs("boss: bad argument '\(args[i])'\n", stderr); return nil
            }
            i += 2
        }
        guard i == args.count else { fputs("boss: '\(args[i])' needs a value\n", stderr); return nil }
        if r.done != nil {
            guard r.question == nil, r.text == nil, r.task == nil, r.taskID == nil else { fputs("boss: --done takes only an id\n", stderr); return nil }
        } else {
            guard r.question != nil, r.text != nil else { return nil }
        }
        return try? JSONEncoder().encode(r)
    }

    /// `<id> [--field value]...` or `add --title <t> [--field value]... [--top]`; the app checks the values.
    static func taskBody(_ args: [String]) -> Data? {
        guard let first = args.first, !first.hasPrefix("--") else { return nil }
        var e = TaskEdit()
        if first != "add" { e.ref = first }
        var i = 1
        while i < args.count {
            if args[i] == "--top", e.ref == nil { e.top = true; i += 1; continue }
            guard i + 1 < args.count else { fputs("boss: '\(args[i])' needs a value\n", stderr); return nil }
            let v = args[i + 1]
            switch args[i] {
            case "--status": e.status = v
            case "--title": e.title = v
            case "--team": e.team = v
            case "--dir": e.dir = v
            case "--waiting": e.waiting = v
            case "--note": e.note = v
            case "--add-note": e.addNote = v
            default: fputs("boss: bad argument '\(args[i])'\n", stderr); return nil
            }
            i += 2
        }
        return try? JSONEncoder().encode(e)
    }

    /// `skip|unskip <id|path>...`: at least one ref, none a flag.
    static func reviewBody(_ args: [String]) -> Data? {
        guard let verb = args.first, verb == "skip" || verb == "unskip", args.count > 1,
              !args.dropFirst().contains(where: { $0.hasPrefix("-") || $0.isEmpty }) else { return nil }
        struct Body: Encodable { let refs: [String]; let skip: Bool }
        return try? JSONEncoder().encode(Body(refs: Array(args.dropFirst()), skip: verb == "skip"))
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
