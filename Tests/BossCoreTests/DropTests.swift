import Testing
import Foundation
@testable import BossCore

@Suite struct DropTests {
    @Test func quoting() {
        #expect(dropQuote("/a/b c.png") == "/a/b\\ c.png")
        #expect(dropQuote("/a/it's \"x\" $(rm).png") == "/a/it\\'s\\ \\\"x\\\"\\ \\$\\(rm\\).png")
        #expect(dropQuote("/a/é.png") == "/a/é.png")
        #expect(dropQuote("/a/\u{1b}[201~x") == "/a/\\[201~x")
    }
    @Test func paste() {
        #expect(dropPaste(["/a b.png", "/c.txt"]) == "\u{1b}[200~/a\\ b.png /c.txt \u{1b}[201~")
        #expect(dropPaste([]) == nil)
    }
    @Test func expiry() {
        let now = Date()
        let r = expiredDrops([("old", now - 90_000), ("new", now - 100)], now: now)
        #expect(r == ["old"])
    }
}
