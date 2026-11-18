import Foundation

/// Send Diagnostics: one zip the user sends by hand. Privacy by allowlist: log lines are
/// rebuilt from known templates (team names become team-1, team-2...; paths, quoted text and
/// messages go), settings keep only flags, and a secret scan refuses the zip on any hit.
/// Never shipped: task titles, log or terminal text, state.json, notice texts, env values.
public enum Diagnostics {
    /// Removes the exact `secrets`, any 32+ hex run (tokens end up in log lines), emails,
    /// and the home folder (paths carry the user name).
    public static func redact(_ text: String, home: String, secrets: [String]) -> String {
        // JSON (crash reports) escapes slashes: "\/Users\/jo" must match the home too.
        var out = text.replacingOccurrences(of: "\\/", with: "/")
        // Home first: the user name is usually in `secrets` and inside the home path.
        if home.count > 1 { out = homePaths(out.replacingOccurrences(of: home, with: "~")) }
        for s in secrets where s.count >= 3 {   // whole words, any case: "err" must not eat "error"
            out = out.replacingOccurrences(of: #"(?<![A-Za-z0-9])"# + NSRegularExpression.escapedPattern(for: s) + #"(?![A-Za-z0-9])"#,
                                           with: "<secret>", options: [.regularExpression, .caseInsensitive])
        }
        out = out.replacingOccurrences(of: #"\b[0-9a-fA-F]{32,}\b"#, with: "<token>", options: .regularExpression)
        out = out.replacingOccurrences(of: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#,
                                       with: "<email>", options: .regularExpression)
        return out
    }

    /// Paths under the home folder (already `~/...`) lose their folder names: `~/<path>`, plus
    /// the file name when it is a Swift source (a crash location), which names no user folder.
    static func homePaths(_ text: String) -> String {
        guard let re = try? NSRegularExpression(pattern: #"~/[^"\n<>]*"#) else { return text }
        var out = text
        for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            let r = Range(m.range, in: text)!
            let last = (String(text[r]) as NSString).lastPathComponent.trimmingCharacters(in: CharacterSet(charactersIn: ") "))
            let keep = last.range(of: #"^[A-Za-z0-9_+-]+\.swift(:[0-9]+)?$"#, options: .regularExpression) != nil
            out.replaceSubrange(Range(m.range, in: out)!, with: keep ? "~/<path>/\(last)" : "~/<path>")
        }
        return out
    }

    // MARK: Structured events

    /// Keys an `ev` line may carry; every other key is dropped on export. `team` is aliased.
    public static let eventKeys: Set<String> = ["team", "result", "type", "action", "state", "ms", "n", "code", "uptime"]

    /// One structured event line for boss.log: `ev <kind> key=value ...`. Values are single
    /// words (anything else becomes `_`), so the exporter can keep them as they are.
    public static func event(_ kind: String, _ fields: KeyValuePairs<String, String> = [:]) -> String {
        precondition(isWord(kind), "event kind must be one word")
        var parts = ["ev", kind]
        for (k, v) in fields {
            precondition(eventKeys.contains(k), "unknown event key \(k)")
            parts.append("\(k)=\(isWord(v) ? v : "_")")
        }
        return parts.joined(separator: " ")
    }

    static func isWord(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 48 && s.range(of: #"^[A-Za-z0-9_.+-]+$"#, options: .regularExpression) != nil
    }

    // MARK: Log sanitizing

    /// Gives each team name a stable alias (team-1, team-2...) within one export; the manager is mgr.
    public final class Aliases {
        public private(set) var map: [String: String] = [:]
        public init() {}
        public func callAsFunction(_ name: String) -> String {
            if name == "?" { return name }
            // Every edition's and test instance's manager (mgr, homemgr, mgr-test-<id>) reads as mgr.
            if ["mgr", "homemgr", "mgr-test", "homemgr-test"].contains(name) || name.hasPrefix("mgr-test-") || name.hasPrefix("homemgr-test-") { return "mgr" }
            if let a = map[name] { return a }
            let a = "team-\(map.count + 1)"
            map[name] = a
            return a
        }
    }

    static let fixedLines: Set<String> = [
        "clean quit", "previous run did not quit cleanly", "update: relaunch helper started, terminating",
        "update: terminate did not quit, forcing exit",
    ]

    /// `<prefix><detail>`: the prefix is kept, the detail goes through `detail(_:)`.
    static let detailPrefixes = [
        "preview server failed: ", "boss server failed: ", "boss server receive error: ",
        "local server failed after boot: ", "cannot save usage history: ", "could not save state: ",
        "drop: cannot save image: ", "encode failed: ", "font not registered: ", "export diagnostics failed: ",
        "history read failed for ", "usage read failed for ", "cannot open ", "cannot read ", "cannot list ",
        "cannot move aside ", "cannot watch ", "usage history unreadable, moved to ",
        "config.json unreadable, kept as ", "email queue line ",
    ]

    /// Free text from an error: paths, quoted parts, emails and ids out, odd characters
    /// dropped, capped. What stays is the code's own wording ("Address already in use").
    static func detail(_ s: String) -> String {
        var out = s
        // ExitCause adds the terminal's last line: screen text, never shipped.
        out = out.replacingOccurrences(of: #"(?i)last line:.*$"#, with: "last line: <removed>", options: .regularExpression)
        out = out.replacingOccurrences(of: #"[“"‘][^”"’]*[”"’]"#, with: "<q>", options: .regularExpression)
        out = out.replacingOccurrences(of: #"(?<=^|[\s:(])'[^']*'"#, with: "<q>", options: .regularExpression)
        // A path runs to the next ": ", ", ", ";", ")" or the end: folder names can hold spaces.
        out = out.replacingOccurrences(of: #"~?/.*?(?=: |, |;|\)|$)"#, with: "<path>", options: .regularExpression)
        out = out.replacingOccurrences(of: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, with: "<email>", options: .regularExpression)
        out = out.replacingOccurrences(of: #"[0-9a-fA-F-]{24,}"#, with: "<id>", options: .regularExpression)
        out = out.replacingOccurrences(of: #"[^A-Za-z0-9 ,.:;()=_<>+-]"#, with: "", options: .regularExpression)
        return String(out.prefix(200))
    }

    nonisolated(unsafe) private static var regexCache: [String: NSRegularExpression] = [:]
    private static let regexLock = NSLock()
    static func regex(_ pattern: String) -> NSRegularExpression? {
        regexLock.lock(); defer { regexLock.unlock() }
        if let re = regexCache[pattern] { return re }
        let re = try? NSRegularExpression(pattern: pattern)
        regexCache[pattern] = re
        return re
    }

    static func match(_ s: String, _ pattern: String) -> [String]? {
        guard let re = regex(pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (1..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : String(s[Range(m.range(at: $0), in: s)!]) }
    }

    /// One log message (the part after the level) rebuilt from a known template, or nil.
    static func message(_ m: String, alias: Aliases) -> String? {
        if fixedLines.contains(m) { return m }
        if let g = match(m, #"^ev ([A-Za-z0-9_.+-]+)((?: [a-z]+=\S+)*)$"#) {
            let kept = g[1].split(separator: " ").compactMap { kv -> String? in
                let p = kv.split(separator: "=", maxSplits: 1).map(String.init)
                guard p.count == 2, eventKeys.contains(p[0]), isWord(p[1]) else { return nil }
                return "\(p[0])=\(p[0] == "team" ? alias(p[1]) : p[1])"
            }
            return (["ev", g[0]] + kept).joined(separator: " ")
        }
        if let g = match(m, #"^launch: (Claude Boss(?: Home)? [0-9A-Za-z.+-]+ \([0-9a-f?]+(?:-dirty)?\)), macOS ([A-Za-z0-9 .()]+)$"#) {
            return "launch: \(g[0]), macOS \(g[1])"
        }
        if m.hasPrefix("preflight: "), match(m, #"^preflight:( [A-Za-z ]+=[a-z]+)*$"#) != nil { return m }
        if let g = match(m, #"^osc7501 (\S+) cleared$"#) { return "osc7501 \(alias(g[0])) cleared" }
        if let g = match(m, #"^osc7501 (\S+) state=(\S*) kind=(\S*)(?: msg=.*)?$"#) {
            return "osc7501 \(alias(g[0])) state=\(isWord(g[1]) ? g[1] : "_") kind=\(isWord(g[2]) ? g[2] : "_")"
        }
        if let g = match(m, #"^(\S+) courier: (deliver now|hold|release)\b"#) { return "\(alias(g[0])) courier: \(g[1])" }
        if let g = match(m, #"^(\S+) exited: (.*)$"#) { return "\(alias(g[0])) exited: \(detail(g[1]))" }
        if let g = match(m, #"^re-sending brief to (\S+) after trust prompt$"#) { return "re-sending brief to \(alias(g[0])) after trust prompt" }
        if let g = match(m, #"^no transcript yet for (\S+) \("#) { return "no transcript yet for \(alias(g[0]))" }
        if m.hasPrefix("auto-trusting ") { return "auto-trusting <path>" }
        if m.hasPrefix("trust prompt in "), m.hasSuffix(": waiting for the user") { return "trust prompt in <path>: waiting for the user" }
        if m.hasPrefix("trust prompt answered in ") { return "trust prompt answered in <path>" }
        if let g = match(m, #"^reaped orphan session process ([0-9]+)$"#) { return "reaped orphan session process \(g[0])" }
        if let g = match(m, #"^signal ([0-9]+): quitting$"#) { return "signal \(g[0]): quitting" }
        if m.hasPrefix("usage history: scanning ") { return "usage history: scanning" }
        if let g = match(m, #"^usage history: done in ([0-9]+)s, ([0-9]+) rows"#) { return "usage history: done in \(g[0])s, \(g[1]) rows" }
        if m.hasPrefix("exported diagnostics to ") { return "exported diagnostics" }
        for p in detailPrefixes where m.hasPrefix(p) { return p + detail(String(m.dropFirst(p.count))) }
        return nil
    }

    /// boss.log rebuilt line by line: `<stamp> <LEVEL> <message>`. Unknown lines become
    /// `<unrecognized>`; runs of the same line collapse to one plus a repeat count.
    public static func sanitizeLog(_ text: String, alias: Aliases) -> String {
        var out: [String] = []
        var last: String?
        var repeats = 0
        var lastStamp = ""
        func flush() {
            if repeats > 0 { out.append("  (same line \(repeats) more times, last at \(lastStamp))") }
            repeats = 0
        }
        for raw in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = String(raw)
            let body: String
            let stamp: String
            if let g = match(line, #"^([0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z) (INFO|ERROR) (.*)$"#) {
                stamp = g[0]
                body = "\(g[1]) \(message(g[2], alias: alias) ?? "<unrecognized>")"
            } else {
                stamp = ""
                body = "<unrecognized>"
            }
            if body == last { repeats += 1; lastStamp = stamp; continue }
            flush()
            out.append(stamp.isEmpty ? body : "\(stamp) \(body)")
            last = body
        }
        flush()
        return out.isEmpty ? "" : out.joined(separator: "\n") + "\n"
    }

    /// A JSON settings file reduced to flags: booleans and numbers as they are, strings as
    /// set/empty, lists as their length, objects as `object`. Keys are the app's own schema.
    public static func flags(_ data: Data) -> String {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "unreadable\n" }
        return obj.keys.sorted().map { k -> String in
            let v = obj[k]!
            let shown: String
            if let n = v as? NSNumber {
                shown = CFGetTypeID(n) == CFBooleanGetTypeID() ? (n.boolValue ? "true" : "false") : n.stringValue
            } else if let s = v as? String { shown = s.isEmpty ? "empty" : "set" }
            else if let a = v as? [Any] { shown = "\(a.count) items" }
            else { shown = "object" }
            return "\(isWord(k) ? k : "_")=\(shown)"
        }.joined(separator: "\n") + "\n"
    }

    /// Words the export itself writes (templates, event keys, aliases, info.txt labels). A team
    /// named like one is not replaced or refused as a word: it is aliased where its name sits.
    static let vocabulary: Set<String> = {
        var words = Set<String>()
        let texts = Array(fixedLines) + detailPrefixes + Array(eventKeys) + [
            "ev spawn ready start-failed state prompt recover exit manager-start-failed exception trust unknown",
            "launch Claude Boss Home macOS Version Build preflight Code Login Auto mode Hooks Remote Control ok warn fail",
            "osc7501 cleared kind courier deliver now hold release exited re-sending brief to after prompt",
            "no transcript yet for auto-trusting in waiting the user answered reaped orphan session process signal quitting",
            "usage history scanning done rows exported diagnostics INFO ERROR unrecognized same line more times last at",
            "team mgr path q id email token secret removed created boss edition test instance claude code mac teams work home",
            "scan built-in patterns gitleaks not installed clean set empty items object unreadable true false",
        ]
        for t in texts { for w in t.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "-" }) { words.insert(String(w)) } }
        return words
    }()

    // MARK: Secret scan

    /// Built-in secret patterns: the gate on a Mac without gitleaks, and a second check with it.
    public static let secretPatterns: [(name: String, regex: String)] = [
        ("anthropic key", #"sk-ant-[A-Za-z0-9_-]{10,}"#),
        ("openai-style key", #"\bsk-[A-Za-z0-9]{20,}"#),
        ("github token", #"\b(ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}"#),
        ("slack token", #"\bxox[abprs]-[A-Za-z0-9-]{10,}"#),
        ("aws key id", #"\b(AKIA|ASIA)[0-9A-Z]{16}\b"#),
        ("google api key", #"\bAIza[0-9A-Za-z_-]{35}\b"#),
        ("private key", #"-----BEGIN [A-Z ]*PRIVATE KEY-----"#),
        ("bearer token", #"(?i)bearer [A-Za-z0-9._~+/-]{20,}"#),
        ("jwt", #"\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\."#),
        ("password assignment", #"(?i)(password|passwd|secret|api[_-]?key|token)\s*[=:]\s*["']?[^\s"'<]{8,}"#),
        ("long hex", #"\b[0-9a-fA-F]{32,}\b"#),
        ("email", #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#),
    ]

    /// Names of the patterns that hit `text`, plus every `forbidden` string found in it as a
    /// whole word, ignoring case (the home path, user names, team names). Empty = clean.
    public static func scan(_ text: String, forbidden: [String]) -> [String] {
        var hits = secretPatterns.filter { text.range(of: $0.regex, options: .regularExpression) != nil }.map(\.name)
        for f in forbidden where f.count >= 3 {
            let re = #"(?<![A-Za-z0-9])"# + NSRegularExpression.escapedPattern(for: f) + #"(?![A-Za-z0-9])"#
            if text.range(of: re, options: [.regularExpression, .caseInsensitive]) != nil { hits.append("forbidden text") }
        }
        return hits
    }

    enum Gitleaks { case missing, failed, clean, leaks }

    /// gitleaks over `folder`, if installed, killed after 60 s (then `.failed`).
    static func gitleaks(_ folder: URL) -> Gitleaks {
        guard let exe = ["/opt/homebrew/bin/gitleaks", "/usr/local/bin/gitleaks"].first(where: FileManager.default.isExecutableFile) else { return .missing }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = ["dir", folder.path, "--no-banner", "--redact", "--exit-code", "3", "--log-level", "error"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in done.signal() }
        guard (try? p.run()) != nil else { return .failed }
        if done.wait(timeout: .now() + 60) == .timedOut { p.terminate(); return .failed }
        switch p.terminationStatus { case 0: return .clean; case 3: return .leaks; default: return .failed }
    }

    // MARK: Export

    public struct Input {
        /// boss.1.log then boss.log (oldest first); missing files are skipped.
        public var logs: [URL]
        /// Settings files reduced to flags (name in the zip → source), e.g. config.json.
        public var flagFiles: [(name: String, url: URL)]
        /// macOS crash reports, redacted as text.
        public var crashReports: [URL]
        /// info.txt: versions and counts from fixed fields only (see `info(...)`).
        public var info: String
        /// The real home folder.
        public var home: String
        /// Exact strings to remove (session tokens, user names) and refuse if they survive.
        public var secrets: [String]
        /// Team names known to the app: aliased wherever they show up, refused if one survives.
        public var teamNames: [String]

        public init(logs: [URL], flagFiles: [(name: String, url: URL)], crashReports: [URL], info: String,
                    home: String, secrets: [String], teamNames: [String]) {
            self.logs = logs; self.flagFiles = flagFiles; self.crashReports = crashReports; self.info = info
            self.home = home; self.secrets = secrets; self.teamNames = teamNames
        }
    }

    public enum ExportError: Error, LocalizedError {
        case refused([String])
        case zipFailed(Int32)
        public var errorDescription: String? {
            switch self {
            case .refused(let hits): "the secret scan found something, so no zip was written (\(Set(hits).sorted().joined(separator: ", ")))"
            case .zipFailed(let s): "ditto failed with status \(s)"
            }
        }
    }

    /// Builds the bundle in a private staging folder, scans it (built-in patterns plus gitleaks
    /// when installed) and only then zips it to `zip`. Throws `.refused` and writes nothing on a hit.
    public static func export(_ input: Input, to zip: URL) throws {
        precondition(zip.pathExtension == "zip")
        let fm = FileManager.default
        let stage = fm.temporaryDirectory.appendingPathComponent("boss-diag-\(UUID().uuidString)", isDirectory: true)
        let folder = stage.appendingPathComponent(zip.deletingPathExtension().lastPathComponent, isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }

        let alias = Aliases()
        // Longest first, so a name that contains another is replaced whole.
        let names = input.teamNames.filter { $0.count >= 3 && !vocabulary.contains($0.lowercased()) && alias($0) != "mgr" }
            .sorted { $0.count > $1.count }
        // Vocabulary-named teams (state, work...) only where no template text is: crash reports.
        let allNames = input.teamNames.filter { $0.count >= 3 && alias($0) != "mgr" }.sorted { $0.count > $1.count }
        func clean(_ text: String, names: [String]) -> String {
            var out = redact(text, home: input.home, secrets: input.secrets)
            for n in names {
                out = out.replacingOccurrences(of: #"(?<![A-Za-z0-9])"# + NSRegularExpression.escapedPattern(for: n) + #"(?![A-Za-z0-9])"#,
                                               with: alias(n), options: [.regularExpression, .caseInsensitive])
            }
            return out
        }
        var files: [(String, String)] = []
        let logText = input.logs.compactMap { fm.contents(atPath: $0.path) }.map { String(decoding: $0, as: UTF8.self) }.joined()
        files.append(("boss.log", clean(sanitizeLog(logText, alias: alias), names: names)))
        for f in input.flagFiles {
            guard let data = fm.contents(atPath: f.url.path) else { continue }
            files.append((f.name, flags(data)))
        }
        for (i, c) in input.crashReports.enumerated() {
            guard let data = fm.contents(atPath: c.path) else { continue }
            // Device and incident ids identify the Mac, and gitleaks reads them as keys.
            let text = String(decoding: data, as: UTF8.self).replacingOccurrences(
                of: #""(crashReporterKey|sleepWakeUUID|deviceIdentifierForVendor|bootSessionUUID|incident|incident_id|beta_identifier)"(\s*):(\s*)"[^"]*""#,
                with: "\"$1\"$2:$3\"<id>\"", options: .regularExpression)
                .replacingOccurrences(of: #"(Anonymous UUID|Sleep/Wake UUID|CrashReporter Key|Incident Identifier):\s*\S+"#,
                                      with: "$1: <id>", options: .regularExpression)
            files.append(("crash-\(i + 1).\(c.pathExtension == "ips" ? "ips" : "crash").txt", clean(text, names: allNames)))
        }

        let forbidden = [input.home] + input.secrets + names
        var hits: [String] = []
        for (name, text) in files { hits += scan(text, forbidden: name.hasPrefix("crash-") ? forbidden + allNames : forbidden) }
        hits += scan(input.info, forbidden: [input.home])   // fixed fields only: no names to look for
        for (name, text) in files { try Data(text.utf8).write(to: folder.appendingPathComponent(name)) }
        let leaks = gitleaks(folder)
        if leaks == .leaks { hits.append("gitleaks") }
        guard hits.isEmpty else { throw ExportError.refused(hits) }
        let scanner = switch leaks {
        case .missing: "built-in patterns (gitleaks not installed)"
        case .failed: "built-in patterns (gitleaks failed to run)"
        default: "built-in patterns + gitleaks"
        }
        try Data((input.info + "secret scan: \(scanner), clean\n").utf8).write(to: folder.appendingPathComponent("info.txt"))

        try? fm.removeItem(at: zip)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-c", "-k", "--keepParent", folder.path, zip.path]
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw ExportError.zipFailed(p.terminationStatus) }
    }

    /// The newest crash reports macOS wrote for this app (`name` is the executable, e.g. ClaudeBoss).
    public static func crashReports(in dir: URL, name: String, limit: Int = 3) -> [URL] {
        let fm = FileManager.default
        let all = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        func date(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        return all.filter { $0.lastPathComponent.hasPrefix(name) && ["ips", "crash"].contains($0.pathExtension) }
            .sorted { date($0) > date($1) }.prefix(limit).map { $0 }
    }

    // MARK: Versions

    /// The Mac model (e.g. Mac15,6) and CPU architecture.
    public static func macModel() -> String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var buf = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &buf, &size, nil, 0)
        var u = utsname()
        uname(&u)
        let arch = withUnsafeBytes(of: &u.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return "\(String(cString: buf)) \(arch)"
    }

    /// The version in `claude --version` output ("2.1.326 (Claude Code)" -> "2.1.326"), or nil.
    public static func claudeVersion(fromOutput out: String?) -> String? {
        guard let out, let g = match(out, #"([0-9]+\.[0-9]+\.[0-9]+)"#) else { return nil }
        return g[0]
    }

    /// Team names, task titles and folders from state.json (read only, never shipped): what
    /// the export must alias or remove.
    public static func stateNames(_ data: Data?) -> (teams: [String], other: [String], open: Int) {
        guard let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return ([], [], 0) }
        // `today` holds teams closed earlier today: their names can still be in crash or error text.
        let specs = ((obj["teams"] as? [[String: Any]]) ?? []) + ((obj["today"] as? [[String: Any]]) ?? [])
            + [(obj["manager"] as? [String: Any]) ?? [:]]
        var seen = Set<String>()
        let teams = specs.compactMap { $0["name"] as? String }.filter { !$0.isEmpty && seen.insert($0).inserted }
        let other = specs.flatMap { [$0["task"] as? String, $0["dir"] as? String].compactMap { $0 } }.filter { $0.count >= 3 }
        return (teams, other, (obj["teams"] as? [Any])?.count ?? 0)
    }

    /// Everything Send Diagnostics and `boss diag export` do: collect from `support`, run
    /// `claude --version` (blocking, up to 20 s: call off the main thread), write the zip into
    /// `outDir` and return its URL. `extraSecrets`: the app's live session tokens.
    public static func exportNow(support: URL, home: String, edition: Edition, isTest: Bool, bossVersion: String,
                                 extraSecrets: [String] = [], outDir: URL, date: Date = Date()) throws -> URL {
        let log = support.appendingPathComponent("logs/boss.log")
        let state = stateNames(FileManager.default.contents(atPath: support.appendingPathComponent("state.json").path))
        let env = ProcessInfo.processInfo.environment.filter { k, _ in
            k != "CLAUDECODE" && k != "CLAUDE_CONFIG_DIR" && !k.hasPrefix("CLAUDE_CODE_") && !k.hasPrefix("BOSS_")
        }
        let claude = claudeVersion(fromOutput: runPreflight(exe: "/bin/zsh", args: ["-lic", preflightScript(edition: edition)], env: env).version)
        let reports = URL(fileURLWithPath: home).appendingPathComponent("Library/Logs/DiagnosticReports")
        let user = NSUserName(), full = NSFullUserName()
        let input = Input(
            logs: [Log.older(log), log],
            flagFiles: [("config.txt", support.appendingPathComponent("config.json"))],
            crashReports: crashReports(in: reports, name: "ClaudeBoss"),
            info: info(boss: bossVersion, edition: edition.isHome ? "home" : "work", claude: claude,
                       macOS: ProcessInfo.processInfo.operatingSystemVersionString, model: macModel(),
                       teams: state.open, testInstance: isTest, date: date),
            home: home,
            secrets: extraSecrets + state.other + [full, user],
            teamNames: state.teams)
        let stamp = ISO8601DateFormatter().string(from: date).prefix(19).replacingOccurrences(of: ":", with: "")
        let zip = outDir.appendingPathComponent("\(edition.appName) diagnostics \(stamp).zip")
        try export(input, to: zip)
        return zip
    }

    /// The fixed-field info.txt: no names, paths or env values.
    public static func info(boss: String, edition: String, claude: String?, macOS: String, model: String,
                            teams: Int?, testInstance: Bool, date: Date = Date()) -> String {
        """
        Claude Boss diagnostics
        created: \(ISO8601DateFormatter().string(from: date))
        boss: \(boss)
        edition: \(edition)\(testInstance ? " (test instance)" : "")
        claude code: \(claude ?? "not found")
        macOS: \(macOS)
        mac: \(model)
        teams: \(teams.map(String.init) ?? "unknown")

        """
    }
}
