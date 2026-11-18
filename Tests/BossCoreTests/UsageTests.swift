import Foundation
import Testing
@testable import BossCore

@Test func projectsAreLabelledByFolderName() {
    let labels = projectLabels(["/Users/sam/Local Dev", "/Users/sam/Local Dev/claude-boss"])
    #expect(labels == ["/Users/sam/Local Dev": "Local Dev", "/Users/sam/Local Dev/claude-boss": "claude-boss"])
}

@Test func sameFolderNameInTwoPathsGetsItsParent() {
    let labels = projectLabels(["/a/work/api", "/b/home/api", "/a/work/web"])
    #expect(labels["/a/work/api"] == "work/api")
    #expect(labels["/b/home/api"] == "home/api")
    #expect(labels["/a/work/web"] == "web")
}

@Test func sameParentAndFolderFallsBackToFullPath() {
    let labels = projectLabels(["/a/x/api", "/b/x/api"])
    #expect(labels["/a/x/api"] == "/a/x/api")
    #expect(labels["/b/x/api"] == "/b/x/api")
}

@Test func unknownDirIsLabelledUnknown() {
    #expect(projectLabels(["", "/"]) == ["": "unknown", "/": "unknown"])
    #expect(projectLabels(["/tmp", "/tmp"]) == ["/tmp": "tmp"])   // duplicates are one project
}

@Test func noDirsNoLabels() {
    #expect(projectLabels([String]()).isEmpty)
}

private func tokens(_ n: Int) -> TokenCount { var t = TokenCount(); t.output = n; return t }

@Test func projectRowsMergeUnknownDirsAndSortByTokens() {
    let rows = projectRows(byDir: ["": tokens(10), "/": tokens(5), "/x/app": tokens(30)], cost: ["/": 1.5])
    #expect(rows.map(\.label) == ["app", "unknown"])
    #expect(rows[1].tokens == 15)
    #expect(rows[1].cost == 1.5)
}

@Test func projectRowsWithoutCostHaveNilNotZero() {
    let rows = projectRows(byDir: ["/x/app": tokens(30)], cost: [:])
    #expect(rows.count == 1)
    #expect(rows[0].cost == nil)
    #expect(projectRows(byDir: [:], cost: [:]).isEmpty)
}

@Test func readLinesSpansChunksAndLeavesAPartialLastLine() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("lines-\(UUID().uuidString).jsonl")
    defer { try? FileManager.default.removeItem(at: url) }
    try Data("alpha\nbravo-long\n\ncharlie\ndelta".utf8).write(to: url)
    let h = try FileHandle(forReadingFrom: url)
    defer { try? h.close() }
    var got: [String] = []
    var offset: UInt64 = 0
    try readLines(h, offset: &offset, chunk: 4) { got.append(String(decoding: $0, as: UTF8.self)) }
    #expect(got == ["alpha", "bravo-long", "charlie"])   // "delta" has no newline yet
    #expect(offset == 26)
    got = []
    offset = 6
    try readLines(h, offset: &offset, chunk: 3) { got.append(String(decoding: $0, as: UTF8.self)) }
    #expect(got == ["bravo-long", "charlie"])
    #expect(offset == 26)
}
