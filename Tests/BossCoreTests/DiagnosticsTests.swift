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
                                   home: "/Users/jo", secrets: ["sekrit"])
        #expect(s == "token=<token> key=<secret> at ~/x mail <email>")
    }

    @Test func exportLeaksNothing() throws {
        let dir = tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let tok = String(repeating: "f0", count: 32)
        let log = dir.appendingPathComponent("boss.log")
        try "manager token \(tok) in /Users/jo/vault by jo@corp.io\n".write(to: log, atomically: true, encoding: .utf8)
        let zip = dir.appendingPathComponent("out/Diag.zip")
        try FileManager.default.createDirectory(at: zip.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Diagnostics.export(files: [("boss.log", log), ("missing.json", dir.appendingPathComponent("nope"))],
                               info: "home /Users/jo", home: "/Users/jo", secrets: [tok], to: zip)
        let out = dir.appendingPathComponent("unzipped")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", zip.path, out.path]
        try p.run(); p.waitUntilExit()
        #expect(p.terminationStatus == 0)
        let root = out.appendingPathComponent("Diag")
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()
        #expect(names == ["boss.log", "info.txt"])
        let all = try names.map { try String(contentsOf: root.appendingPathComponent($0), encoding: .utf8) }.joined()
        #expect(!all.contains(tok) && !all.contains("/Users/jo") && !all.contains("jo@corp.io"))
        #expect(all.contains("manager token <secret> in ~/vault by <email>"))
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
