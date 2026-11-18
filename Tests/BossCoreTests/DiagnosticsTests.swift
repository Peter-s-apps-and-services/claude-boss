import Testing
import Foundation
@testable import BossCore

@Suite struct DiagnosticsTests {
    func tempDir() -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("diag-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @Test func logRotatesAtCap() throws {
        let dir = tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("boss.log")
        let log = LogFile()
        log.append("dropped before configure\n")
        #expect(!FileManager.default.fileExists(atPath: file.path))
        log.configure(file, maxBytes: 20)
        log.append("first line here 1234\n")   // 21 bytes: over the cap
        log.append("second\n")
        #expect(try String(contentsOf: file, encoding: .utf8) == "second\n")
        #expect(try String(contentsOf: Log.older(file), encoding: .utf8) == "first line here 1234\n")
        #expect(Log.older(file).lastPathComponent == "boss.1.log")
    }

    @Test func redaction() {
        let tok = String(repeating: "ab12", count: 16)
        let s = Diagnostics.redact("token=\(tok) key=sekrit at /Users/jo/x mail jo.doe@example.com",
                                   home: "/Users/jo", secrets: ["sekrit", "jo"])
        #expect(s == "token=<token> key=<secret> at ~/<path>")   // a home path runs to the end of the line
        // A redaction inside a home path must not let the folder names after it through.
        #expect(Diagnostics.redact("at /Users/jo/Drive-jo@corp.com/My Drive/Clients/Orchid/x\n", home: "/Users/jo", secrets: [])
                == "at ~/<path>\n")
    }

    func unzip(_ zip: URL, in dir: URL) throws -> [String: String] {
        let out = dir.appendingPathComponent("unzipped-\(UUID().uuidString)")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", zip.path, out.path]
        try p.run(); p.waitUntilExit()
        #expect(p.terminationStatus == 0)
        let root = out.appendingPathComponent(zip.deletingPathExtension().lastPathComponent)
        var files: [String: String] = [:]
        for n in try FileManager.default.contentsOfDirectory(atPath: root.path) {
            files[n] = try String(contentsOf: root.appendingPathComponent(n), encoding: .utf8)
        }
        return files
    }

    // Made-up names only: the community copy ships these tests.
    let sampleLog = """
        2026-11-17T10:00:00Z INFO launch: Claude Boss 0.14.13 (abc1234), macOS Version 26.1 (Build 25B1)
        2026-11-17T10:00:01Z INFO preflight: Claude Code=ok Login=ok Auto mode=ok Hooks=ok Remote Control=ok
        2026-11-17T10:00:02Z INFO osc7501 orchid-report state=working kind=- msg=reading the Q3 numbers for Orchid
        2026-11-17T10:00:03Z INFO osc7501 mgr state=idle kind=- msg=
        2026-11-17T10:00:04Z INFO auto-trusting /Users/jo/Projects/orchid
        2026-11-17T10:00:05Z ERROR preview server failed: POSIXErrorCode(rawValue: 48): Address already in use
        2026-11-17T10:00:15Z ERROR preview server failed: POSIXErrorCode(rawValue: 48): Address already in use
        2026-11-17T10:00:25Z ERROR preview server failed: POSIXErrorCode(rawValue: 48): Address already in use
        2026-11-17T10:00:30Z ERROR orchid-report exited: claude was killed by a signal
        2026-11-17T10:00:31Z INFO ev spawn team=orchid-report type=new secret=hunter22 ms=12
        2026-11-17T10:00:32Z INFO re-sending brief to orchid-report after trust prompt
        2026-11-17T10:00:33Z ERROR could not save state: The file “state.json” couldn’t be saved in the folder “/Users/jo/x”.
        2026-11-17T10:00:34Z INFO something new the sanitizer has never seen, task Plan the Orchid launch
        not a log line at all /Users/jo/secret.txt

        """

    @Test func sanitizeLogKeepsOnlyTemplates() {
        let out = Diagnostics.sanitizeLog(sampleLog, alias: Diagnostics.Aliases())
        #expect(out == """
            2026-11-17T10:00:00Z INFO launch: Claude Boss 0.14.13 (abc1234), macOS Version 26.1 (Build 25B1)
            2026-11-17T10:00:01Z INFO preflight: Claude Code=ok Login=ok Auto mode=ok Hooks=ok Remote Control=ok
            2026-11-17T10:00:02Z INFO osc7501 team-1 state=working kind=-
            2026-11-17T10:00:03Z INFO osc7501 mgr state=idle kind=-
            2026-11-17T10:00:04Z INFO auto-trusting <path>
            2026-11-17T10:00:05Z ERROR preview server failed: POSIXErrorCode(rawValue: 48): Address already in use
              (same line 2 more times, last at 2026-11-17T10:00:25Z)
            2026-11-17T10:00:30Z ERROR team-1 exited: claude was killed by a signal
            2026-11-17T10:00:31Z INFO ev spawn team=team-1 type=new ms=12
            2026-11-17T10:00:32Z INFO re-sending brief to team-1 after trust prompt
            2026-11-17T10:00:33Z ERROR could not save state: The file <q> couldnt be saved in the folder <q>.
            2026-11-17T10:00:34Z INFO <unrecognized>
            <unrecognized>

            """)
    }

    @Test func sanitizeLogEdges() {
        #expect(Diagnostics.sanitizeLog("", alias: Diagnostics.Aliases()) == "")
        #expect(Diagnostics.sanitizeLog("2026-01-01T00:00:00Z INFO launch: Claude Boss Home 1.2.3 (abc12-dirty), macOS Version 26 (Build 1)\n", alias: Diagnostics.Aliases())
                == "2026-01-01T00:00:00Z INFO launch: Claude Boss Home 1.2.3 (abc12-dirty), macOS Version 26 (Build 1)\n")
        // A team named like a log keyword still gets an alias, and the same name keeps it.
        let a = Diagnostics.Aliases()
        _ = Diagnostics.sanitizeLog("2026-01-01T00:00:00Z INFO osc7501 alpha state=idle kind=- msg=\n", alias: a)
        #expect(Diagnostics.sanitizeLog("2026-01-01T00:00:01Z INFO osc7501 beta cleared\n2026-01-01T00:00:02Z INFO osc7501 alpha cleared\n", alias: a)
                == "2026-01-01T00:00:01Z INFO osc7501 team-2 cleared\n2026-01-01T00:00:02Z INFO osc7501 team-1 cleared\n")
        // Every fixed-prefix template keeps its prefix and loses paths and quoted text.
        for p in Diagnostics.detailPrefixes {
            let out = Diagnostics.sanitizeLog("2026-01-01T00:00:00Z ERROR \(p)/Users/jo/a b: “quoted jo”\n", alias: Diagnostics.Aliases())
            #expect(out.contains(p) && !out.contains("/Users") && !out.contains("jo"), "\(p) -> \(out)")
        }
    }

    @Test func reviewFindingsStayFixed() {
        let a = Diagnostics.Aliases()
        // Terminal text after "Last line:" and single-quoted text never survive.
        let exit = Diagnostics.sanitizeLog("2026-01-01T00:00:00Z ERROR alpha exited: claude exited with code 1. Last line: 'Drafting reply to Orchid re invoice 4471'\n", alias: a)
        #expect(exit == "2026-01-01T00:00:00Z ERROR team-1 exited: claude exited with code 1. last line: <removed>\n")
        #expect(Diagnostics.detail("it's 'Orchid Ltd' here") == "its <q> here")
        // A path with spaces goes whole.
        #expect(Diagnostics.detail("claude could not start in /Users/jo/Clients/Big Orchid Ltd/repo") == "claude could not start in <path>")
        #expect(Diagnostics.detail("cannot list /Users/jo/a b: No such file") == "cannot list <path>: No such file")
        #expect(Diagnostics.homePaths(#"at ~/Local Dev/orchid app/Sources/Launch.swift:12""#) == #"at ~/<path>/Launch.swift:12""#)
    }

    @Test func teamsNamedLikeExportWordsDoNotBreakIt() throws {
        let dir = tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let log = dir.appendingPathComponent("boss.log")
        try "2026-01-01T00:00:00Z INFO osc7501 state state=working kind=- msg=\n2026-01-01T00:00:01Z INFO osc7501 team cleared\n"
            .write(to: log, atomically: true, encoding: .utf8)
        let zip = dir.appendingPathComponent("D.zip")
        try Diagnostics.export(.init(logs: [log], flagFiles: [], crashReports: [], info: Diagnostics.info(
            boss: "1", edition: "work", claude: nil, macOS: "26", model: "Mac1,1", teams: 3, testInstance: false),
            home: "/Users/jo", secrets: ["Claude Jo"], teamNames: ["state", "team", "work", "mgr-test-x"]), to: zip)
        let files = try unzip(zip, in: dir)
        #expect(files["boss.log"] == "2026-01-01T00:00:00Z INFO osc7501 team-1 state=working kind=-\n2026-01-01T00:00:01Z INFO osc7501 team-2 cleared\n")
    }

    @Test func eventLineRefusesFreeText() {
        #expect(Diagnostics.event("spawn", ["team": "alpha", "result": "two words"]) == "ev spawn team=alpha result=_")
        #expect(Diagnostics.event("clean-quit") == "ev clean-quit")
        let a = Diagnostics.Aliases()
        #expect([a("mgr-test-x1"), a("homemgr"), a("alpha"), a("alpha"), a("mgr-tools")] == ["mgr", "mgr", "team-1", "team-1", "team-2"])
        #expect(Diagnostics.redact("Error at mac", home: "/Users/jo", secrets: ["err", "MAC"]) == "Error at <secret>")
    }

    @Test func flagsOnly() {
        let json = #"{"autoTrust":true,"approveAllMinutes":30,"name":"Jo Doe","notesRoot":"","blockedDirs":["/a","/b"],"x":{"y":1}}"#
        #expect(Diagnostics.flags(Data(json.utf8)) == "approveAllMinutes=30\nautoTrust=true\nblockedDirs=2 items\nname=set\nnotesRoot=empty\nx=object\n")
        #expect(Diagnostics.flags(Data("nope".utf8)) == "unreadable\n")
    }

    @Test func scanCatchesSecretsAndForbidden() {
        #expect(Diagnostics.scan("all fine here, team-1 idle", forbidden: ["/Users/jo", "orchid-report"]).isEmpty)
        #expect(!Diagnostics.scan("key sk-ant-api03-abcdefghijklmnop", forbidden: []).isEmpty)
        #expect(!Diagnostics.scan("ghp_" + String(repeating: "a", count: 36), forbidden: []).isEmpty)
        #expect(!Diagnostics.scan("in ORCHID-REPORT now", forbidden: ["orchid-report"]).isEmpty)
        #expect(Diagnostics.scan("orchid-reports", forbidden: ["orchid-report"]).isEmpty)   // whole word only
    }

    @Test func exportLeaksNothing() throws {
        let dir = tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let tok = String(repeating: "f0", count: 32)
        let log = dir.appendingPathComponent("boss.log")
        try (sampleLog + "2026-11-17T10:00:40Z ERROR orchid-report: token \(tok) by jo@corp.io in /Users/jo/vault\n")
            .write(to: log, atomically: true, encoding: .utf8)
        let config = dir.appendingPathComponent("config.json")
        try #"{"autoTrust":true,"notesRoot":"/Users/jo/Notes"}"#.write(to: config, atomically: true, encoding: .utf8)
        let crash = dir.appendingPathComponent("ClaudeBoss-2026.ips")
        try #"{"crashReporterKey" : "fake-device-key","procPath":"\/Users\/jo\/Apps\/ClaudeBoss","msg":"Fatal error at /Users/jo/src/Sources/Launch.swift:12","user":"jo"}"#
            .write(to: crash, atomically: true, encoding: .utf8)
        let zip = dir.appendingPathComponent("out/Diag.zip")
        try FileManager.default.createDirectory(at: zip.deletingLastPathComponent(), withIntermediateDirectories: true)
        let input = Diagnostics.Input(logs: [dir.appendingPathComponent("missing.log"), log],
                                      flagFiles: [("config.txt", config), ("gone.txt", dir.appendingPathComponent("nope"))],
                                      crashReports: [crash], info: "boss: 1.0\n", home: "/Users/jo",
                                      secrets: [tok, "Plan the Orchid launch"], teamNames: ["orchid-report", "mgr"])
        try Diagnostics.export(input, to: zip)
        let files = try unzip(zip, in: dir)
        #expect(files.keys.sorted() == ["boss.log", "config.txt", "crash-1.ips.txt", "info.txt"])
        let all = files.values.joined()
        for bad in [tok, "/Users/jo", "jo@corp.io", "orchid", "Orchid", "hunter22", "Q3 numbers", "Notes"] {
            #expect(!all.contains(bad), "leaked \(bad)")
        }
        #expect(files["boss.log"]!.contains("2026-11-17T10:00:40Z ERROR <unrecognized>"))
        #expect(files["crash-1.ips.txt"]!.contains("~/<path>/Launch.swift:12"))
        #expect(files["crash-1.ips.txt"]!.contains(#""crashReporterKey" : "<id>""#))
        #expect(files["info.txt"]!.contains("secret scan: built-in patterns"))
    }

    @Test func exportRefusesOnHitAndWritesNothing() throws {
        let dir = tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let crash = dir.appendingPathComponent("ClaudeBoss-x.ips")
        try "key sk-ant-api03-abcdefghijklmnopqrstuv".write(to: crash, atomically: true, encoding: .utf8)
        let zip = dir.appendingPathComponent("Diag.zip")
        let input = Diagnostics.Input(logs: [], flagFiles: [], crashReports: [crash], info: "", home: "/Users/jo",
                                      secrets: [], teamNames: [])
        #expect(throws: Diagnostics.ExportError.self) { try Diagnostics.export(input, to: zip) }
        #expect(!FileManager.default.fileExists(atPath: zip.path))
    }

    @Test func stateNamesAndVersion() {
        let json = #"{"teams":[{"name":"orchid-report","task":"Plan the Orchid launch","dir":"/Users/jo/o"}],"manager":{"name":"mgr","task":"","dir":"/Users/jo"}}"#
        let n = Diagnostics.stateNames(Data(json.utf8))
        #expect(n.teams == ["orchid-report", "mgr"])
        let closed = Diagnostics.stateNames(Data(#"{"teams":[],"today":[{"name":"orchid-old","task":"x","dir":"/d"}],"manager":{"name":"mgr"}}"#.utf8))
        #expect(closed.teams == ["orchid-old", "mgr"] && closed.open == 0 && n.open == 1)
        #expect(n.other == ["Plan the Orchid launch", "/Users/jo/o", "/Users/jo"])
        #expect(Diagnostics.stateNames(nil).teams.isEmpty)
        #expect(Diagnostics.claudeVersion(fromOutput: "2.1.326 (Claude Code)\n") == "2.1.326")
        #expect(Diagnostics.claudeVersion(fromOutput: nil) == nil)
        #expect(Diagnostics.info(boss: "1.0", edition: "work", claude: nil, macOS: "26", model: "Mac1,1 arm64",
                                 teams: 2, testInstance: true).contains("claude code: not found"))
    }

    @Test func crashReportsNewestFirst() throws {
        let dir = tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let fm = FileManager.default
        for (i, n) in ["ClaudeBoss-a.ips", "ClaudeBoss-b.ips", "Other.ips", "ClaudeBoss-c.txt"].enumerated() {
            let u = dir.appendingPathComponent(n)
            fm.createFile(atPath: u.path, contents: Data())
            try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(i) * 100)], ofItemAtPath: u.path)
        }
        #expect(Diagnostics.crashReports(in: dir, name: "ClaudeBoss").map(\.lastPathComponent)
                == ["ClaudeBoss-b.ips", "ClaudeBoss-a.ips"])
    }
}
