import Foundation
import Testing
@testable import BossCore

// Golden files: what each shipped version actually wrote to state.json (see Golden/).
private let golden = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Golden")

private func scratch() throws -> URL {
    let d = FileManager.default.temporaryDirectory.appendingPathComponent("persist-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    return d
}

/// A state.json holding `name`'s bytes, in its own temp folder.
private func stateFile(_ data: Data) throws -> StateFile {
    let f = StateFile(url: try scratch().appendingPathComponent("state.json"))
    try data.write(to: f.url)
    return f
}

private func goldenData(_ v: String) throws -> Data { try Data(contentsOf: golden.appendingPathComponent("state-\(v).json")) }

private func baks(_ f: StateFile) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: f.url.deletingLastPathComponent().path)
        .filter { $0.hasSuffix(".bak") }.sorted()
}

@Test(arguments: ["v0.5", "v0.8", "v0.9"])
func shippedStateFilesLoadWhole(_ v: String) throws {
    let f = try stateFile(try goldenData(v))
    let (s, notice) = f.load()
    #expect(notice == nil)
    #expect(s.skipped == 0)
    #expect(s.manager?.role == .manager)
    #expect(s.teams.count == 2)
    #expect(s.approveAll.count == 1)
    #expect(!s.costs.isEmpty && !s.questions.isEmpty)
    #expect(s.hasSessionsToResume)
    if v != "v0.5" { #expect(s.asks.map(\.id) == ["1", "2"] && s.nextAsk == 3) }
    #expect(try baks(f).isEmpty)   // nothing to keep a copy of
}

@Test(arguments: ["v0.5", "v0.8", "v0.9"])
func shippedStateFilesSurviveARoundTrip(_ v: String) throws {
    let f = try stateFile(try goldenData(v))
    let first = f.load().state
    try f.save(first)
    let again = f.load()
    #expect(again.notice == nil)
    #expect(again.state.teams == first.teams && again.state.manager == first.manager)
    #expect(again.state.costs == first.costs && again.state.asks == first.asks)
    #expect(again.state.fileSchema == stateSchema)
}

@Test func futureFileKeepsWhatItCanAndBacksUp() throws {
    let f = try stateFile(try goldenData("future"))
    let (s, notice) = f.load(now: Date(timeIntervalSince1970: 0))
    // The unknown role drops that one team, never the file.
    #expect(s.teams.map(\.name) == ["billing-fix", "docs-refresh"])
    #expect(s.skipped == 1)
    #expect(s.fileSchema == 99)
    #expect(s.asks.count == 2 && s.afk)
    #expect(notice?.contains("newer Claude Boss") == true)
    #expect(notice?.contains("1 saved entry was unreadable") == true)
    #expect(try baks(f).count == 1 && baks(f)[0].hasPrefix("state.json.v99-"))
    // A copy is byte-identical: the unknown team is still in it.
    let bak = f.url.deletingLastPathComponent().appendingPathComponent(try baks(f)[0])
    #expect(try Data(contentsOf: bak) == goldenData("future"))
}

@Test func unknownKeysSurviveARoundTrip() throws {
    let f = try stateFile(try goldenData("future"))
    try f.save(f.load().state)
    let o = try JSONDecoder().decode([String: JSONValue].self, from: Data(contentsOf: f.url))
    #expect(o["futureFeature"] == .object(["enabled": .bool(true), "n": .number(3)]))
    #expect(o["schema"] == .number(Double(stateSchema)))
    let team = f.load().state.teams.first { $0.name == "docs-refresh" }
    #expect(team?.extra["worktree"] == .string("/tmp/wt"))
    let raw = try JSONEncoder().encode(team)
    #expect(String(decoding: raw, as: UTF8.self).contains("\"worktree\""))
}

@Test(arguments: ["{\"teams\": [", "not json", "", "[1, 2]"])
func corruptStateIsMovedAsideWithANotice(_ text: String) throws {
    let f = try stateFile(Data(text.utf8))
    let (s, notice) = f.load()
    #expect(s == SavedState())
    #expect(notice?.contains("unreadable") == true)
    #expect(notice?.contains(".bak") == true)
    #expect(!FileManager.default.fileExists(atPath: f.url.path))
    let b = try baks(f)
    #expect(b.count == 1 && b[0].hasPrefix("state.json.corrupt-"))
    #expect(try Data(contentsOf: f.url.deletingLastPathComponent().appendingPathComponent(b[0])) == Data(text.utf8))
}

@Test func truncatedGoldenFileIsKept() throws {
    let full = try goldenData("v0.9")
    let f = try stateFile(full.prefix(full.count / 2))
    #expect(f.load().notice != nil)
    #expect(try baks(f).count == 1)
}

@Test func stateWithoutReadPermissionIsMovedAside() throws {
    let f = try stateFile(try goldenData("v0.9"))
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: f.url.path)
    let (s, notice) = f.load()
    #expect(s == SavedState())
    #expect(!FileManager.default.fileExists(atPath: f.url.path))   // the next save cannot replace it
    let b = try baks(f)
    #expect(b.count == 1 && b[0].hasPrefix("state.json.unreadable-"))
    #expect(notice?.contains(b[0]) == true)
}

@Test func missingStateIsAQuietFreshDay() throws {
    let f = StateFile(url: try scratch().appendingPathComponent("state.json"))
    let (s, notice) = f.load()
    #expect(s == SavedState() && notice == nil)
}

@Test func relativeOrEmptySpecsAreDroppedNotCrashed() throws {
    let json = """
    {"manager": {"name": "mgr", "dir": "Local Dev", "sessionID": "m", "task": "", "role": "manager"},
     "teams": [{"name": "a", "dir": "rel/dir", "sessionID": "1", "task": "t", "role": "team"},
               {"name": "b", "dir": "/abs", "sessionID": "", "task": "t", "role": "team"},
               {"name": "c", "dir": "/abs", "sessionID": "3", "task": "t", "role": "team"},
               42],
     "costs": {"x": "not a number"}, "nextAsk": 7}
    """
    let (s, notice) = try stateFile(Data(json.utf8)).load()
    #expect(s.manager == nil)
    #expect(s.teams.map(\.name) == ["c"])
    #expect(s.costs.isEmpty && s.nextAsk == 7)
    #expect(s.skipped == 5)
    #expect(notice?.contains("5 saved entries were unreadable") == true)
    #expect(s.teams.allSatisfy { $0.isRestorable })
}

@Test func saveIntoReadOnlyFolderThrows() throws {
    let d = try scratch()
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: d.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: d.path) }
    #expect(throws: (any Error).self) { try StateFile(url: d.appendingPathComponent("state.json")).save(SavedState()) }
}

@Test func blockedDirsNeverCrash() {
    let c = UserConfig(name: "Ana", workspace: "/w", projectsDir: "/p", blockedDirs: ["", "  ", "Documents/Personal", "~/x"])
        .normalized(home: "/Users/ana")
    #expect(c.blockedDirs == ["/Users/ana/Documents/Personal", "/Users/ana/x"])
    #expect(isForbiddenDir("/Users/ana/Documents/Personal/p", blocked: c.blockedDirs))
    // An entry that slips past normalizing fails closed instead of trapping.
    #expect(isForbiddenDir("/anywhere", blocked: ["relative"]))
}

@Test func configKeepsUnknownKeys() throws {
    let raw = #"{"name":"Ana","workspace":"/w","projectsDir":"/p","blockedDirs":[],"theme":{"x":1}}"#
    var c = try #require(decodeConfig(Data(raw.utf8)))
    c.name = "Bo"   // what SETTINGS does: edit the loaded config, then save it
    let o = try JSONDecoder().decode([String: JSONValue].self, from: encodeConfig(c.normalized(home: "/h")))
    #expect(o["theme"] == .object(["x": .number(1)]))
    #expect(o["name"] == .string("Bo"))
}

@Test func launchMarkerDetectsAnUnfinishedLaunch() throws {
    let m = LaunchMarker(url: try scratch().appendingPathComponent("launching"))
    #expect(m.begin() == false)   // first launch
    #expect(m.begin() == true)    // the previous one never finished
    m.finish()
    #expect(m.begin() == false)
}

@Test func safeModeIsOfferedOnlyWhenThereIsSomethingToSkip() {
    #expect(safeModeChoice(forced: false, previousUnfinished: false, hasSessions: true) == .resume)
    #expect(safeModeChoice(forced: false, previousUnfinished: true, hasSessions: true) == .ask)
    #expect(safeModeChoice(forced: true, previousUnfinished: false, hasSessions: true) == .safe)
    #expect(safeModeChoice(forced: true, previousUnfinished: true, hasSessions: false) == .resume)
    var s = SavedState()
    #expect(!s.hasSessionsToResume)
    s.teams = [LaunchSpec(name: "a", dir: "/a", sessionID: "1", task: "t", model: nil, role: .team)]
    #expect(s.hasSessionsToResume)
    s.dayClosed = true
    #expect(!s.hasSessionsToResume)   // FINISH: a fresh day resumes nothing anyway
}

@Test func carriedAutoRecoverLinesSurviveAQuit() throws {
    let f = try stateFile(Data("{}".utf8))
    #expect(f.load().state.carried.isEmpty)   // files before 0.13.66 have no key
    var s = SavedState()
    s.carried = ["[BOSS] AUTO-RECOVER: team docs is still idle on an open task after a nudge."]
    try f.save(s)
    let back = f.load().state
    #expect(back.carried == s.carried)
    #expect(back.extra["carried"] == nil)   // a known key, not kept as unknown
}

@Test func teamCarriedLinesSurviveAQuit() throws {
    let f = try stateFile(Data("{}".utf8))
    #expect(f.load().state.teamCarried.isEmpty)   // older files have no key
    var s = SavedState()
    s.teamCarried = ["sid-1": ["[BOSS] REVIEW COMMENT from Sam on /x.md: redo"]]
    try f.save(s)
    let back = f.load().state
    #expect(back.teamCarried == s.teamCarried)
    #expect(back.extra["teamCarried"] == nil)
}
