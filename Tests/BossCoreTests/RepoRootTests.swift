import Foundation
import Testing
@testable import BossCore

/// A scratch folder with real `git worktree add` checkouts: `repo`, `repo-m3`, `other/repo-pr-1`.
private func scratch() throws -> String {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("reporoot-\(UUID().uuidString)")
    let path = URL(fileURLWithPath: realpath(base.deletingLastPathComponent().path, nil).map { p in
        defer { free(p) }; return String(cString: p) }!).appendingPathComponent(base.lastPathComponent).path
    try FileManager.default.createDirectory(atPath: path + "/repo/sub", withIntermediateDirectories: true)
    try FileManager.default.createDirectory(atPath: path + "/plain", withIntermediateDirectories: true)
    try FileManager.default.createDirectory(atPath: path + "/other", withIntermediateDirectories: true)
    func git(_ args: String...) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["-C", path + "/repo", "-c", "user.name=t", "-c", "user.email=t@t"] + args
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
        #expect(p.terminationStatus == 0, "git \(args)")
    }
    try git("init", "-q")
    try git("commit", "-q", "--allow-empty", "-m", "x")
    try git("worktree", "add", "-q", "-b", "m3", path + "/repo-m3")
    try git("worktree", "add", "-q", "-b", "gone", path + "/repo-gone")
    try git("worktree", "add", "-q", "-b", "pr", path + "/other/repo-pr-1")
    return path
}

@Test func worktreesResolveToTheirMainCheckout() throws {
    let s = try scratch()
    defer { try? FileManager.default.removeItem(atPath: s) }
    #expect(repoRoot(s + "/repo") == s + "/repo")
    #expect(repoRoot(s + "/repo/sub") == s + "/repo/sub")              // an enclosing checkout does not claim it
    try FileManager.default.createDirectory(atPath: s + "/repo-m3/sub", withIntermediateDirectories: true)
    #expect(repoRoot(s + "/repo-m3/sub") == s + "/repo")               // a linked worktree does
    #expect(repoRoot(s + "/repo-m3") == s + "/repo")
    #expect(repoRoot(s + "/other/repo-pr-1") == s + "/repo")   // any folder, like v3/cockpit-pr-1
}

@Test func nonGitAndRelativeDirsKeepThemselves() throws {
    let s = try scratch()
    defer { try? FileManager.default.removeItem(atPath: s) }
    #expect(repoRoot(s + "/plain") == s + "/plain")
    #expect(repoRoot("") == "")
    #expect(repoRoot("relative/x") == "relative/x")
}

@Test func deletedWorktreeFoldsOnlyWhileGitStillListsIt() throws {
    let s = try scratch()
    defer { try? FileManager.default.removeItem(atPath: s) }
    try FileManager.default.removeItem(atPath: s + "/repo-gone")       // rm -rf, metadata stays
    #expect(repoRoot(s + "/repo-gone") == s + "/repo")
    #expect(repoRoot(s + "/repo-never") == s + "/repo-never")          // pattern alone is not enough
    #expect(repoRoot(s + "/missing/x") == s + "/missing/x")
}

@Test func savedRootsOutliveWorktreeRemoval() throws {
    let s = try scratch()
    defer { try? FileManager.default.removeItem(atPath: s) }
    let cache = RepoRoots()
    #expect(cache.root(s + "/repo-m3") == s + "/repo")
    #expect(cache.root(s + "/plain") == s + "/plain")
    #expect(cache.known == [s + "/repo-m3": s + "/repo"])               // only folded dirs are saved
    try FileManager.default.removeItem(atPath: s + "/repo-m3")
    try FileManager.default.removeItem(atPath: s + "/repo/.git/worktrees/repo-m3")   // like `git worktree prune`
    #expect(repoRoot(s + "/repo-m3") == s + "/repo-m3")
    #expect(RepoRoots(cache.known).root(s + "/repo-m3") == s + "/repo")
}

@Test func repoRootsRoundTripThroughState() throws {
    var st = SavedState()
    st.repoRoots = ["/a/repo-m3": "/a/repo"]
    let back = try JSONDecoder().decode(SavedState.self, from: JSONEncoder().encode(st))
    #expect(back.repoRoots == st.repoRoots)
    #expect(back.extra.isEmpty)
}

private func tokens(_ n: Int) -> TokenCount { var t = TokenCount(); t.output = n; return t }

@Test func projectRowsFoldWorktreesIntoTheirRepo() {
    let roots = ["/d/boss-m3": "/d/boss", "/d/boss-qa": "/d/boss", "/v3/cockpit-pr-1": "/v3/cockpit"]
    let rows = projectRows(byDir: ["/d/boss": tokens(1), "/d/boss-m3": tokens(2), "/d/boss-qa": tokens(3),
                                   "/v3/cockpit-pr-1": tokens(4)],
                           cost: ["/d/boss-m3": 1, "/d/boss-qa": 2], root: { roots[$0] ?? $0 })
    #expect(rows.map(\.label) == ["boss", "cockpit"])
    #expect(rows[0].tokens == 6)
    #expect(rows[0].cost == 3)
    #expect(rows[0].folded == ["/d/boss-m3", "/d/boss-qa"])
    #expect(rows[1].folded == ["/v3/cockpit-pr-1"])                    // repo itself had no session
}
