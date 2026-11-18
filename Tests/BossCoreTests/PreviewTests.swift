import Foundation
import Testing
@testable import BossCore

struct PreviewTests {
    let root: String
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("preview-\(UUID())").path
        let fm = FileManager.default
        try fm.createDirectory(atPath: root + "/team/sub", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: root + "/other", withIntermediateDirectories: true)
        try "<h1>hi</h1>".write(toFile: root + "/team/index.html", atomically: true, encoding: .utf8)
        try "body{}".write(toFile: root + "/team/a.css", atomically: true, encoding: .utf8)
        try "secret".write(toFile: root + "/other/s.txt", atomically: true, encoding: .utf8)
        try fm.createSymbolicLink(atPath: root + "/team/link", withDestinationPath: root + "/other")
    }
    func get(_ t: String, host: String = "127.0.0.1:47555") -> PreviewResponse {
        previewRespond(root: root, method: "GET", target: t, host: host, port: 47555)
    }

    @Test func servesPagesWithReloadScript() {
        let r = get("/team/")
        #expect(r.status == 200 && r.type.hasPrefix("text/html"))
        let html = String(decoding: r.body, as: UTF8.self)
        #expect(html.hasPrefix("<h1>hi</h1>") && html.contains("/__version/team"))
        #expect(String(decoding: get("/team/a.css").body, as: UTF8.self) == "body{}")   // no script in CSS
        #expect(get("/team").location == "/team/")
    }

    @Test func refusesEverythingOutsideTheTeamFolder() {
        for t in ["/team/../other/s.txt", "/team/%2e%2e/other/s.txt", "/team/link/s.txt", "/.hidden/x", "/__version/"] {
            #expect(get(t).status != 200, "\(t)")
        }
        #expect(get("/team/", host: "evil.com").status == 403)   // DNS rebinding
        #expect(previewRespond(root: root, method: "POST", target: "/team/", host: "localhost:47555", port: 47555).status == 400)
    }

    @Test func versionChangesOnSave() throws {
        let v1 = get("/__version/team").body
        #expect(get("/__version/team").body == v1)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(5)], ofItemAtPath: root + "/team/a.css")
        #expect(get("/__version/team").body != v1)
    }

    @Test func homeListsEveryServablePageWithItsTask() throws {
        try "<title>Sub &amp; <b>page</title>x".write(toFile: root + "/team/sub/b.html", atomically: true, encoding: .utf8)
        try "<title>Old</title>".write(toFile: root + "/other/o.html", atomically: true, encoding: .utf8)
        try "<title>Evil<script>".write(toFile: root + "/<img src=x>.html", atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-99)], ofItemAtPath: root + "/other/o.html")
        let tasksPath = root + "/Tasks.md"   // a file at the root is not a team folder
        try "- [/] Build it | team | ~/x ^t0001\n- [x] Old one | other | ~/y\n- [ ] <i>Later</i> | other | ~/y".write(toFile: tasksPath, atomically: true, encoding: .utf8)
        let r = previewRespond(root: root, method: "GET", target: "/", host: "127.0.0.1:47555", port: 47555, tasks: tasksPath)
        #expect(r.status == 200 && r.type.hasPrefix("text/html"))
        let html = String(decoding: r.body, as: UTF8.self)
        #expect(html.contains("href=\"/team/\"") && html.contains("href=\"/team/sub/b.html\""))
        #expect(html.contains("Sub &amp; &lt;b>page"))                 // title decoded then escaped
        #expect(html.contains("running</span> Build it"))
        #expect(html.contains("todo</span> &lt;i>Later"))              // open task wins over the done one
        #expect(!html.contains("link/"))                                // symlink out of the folder: not listed
        #expect(!html.contains("<img"))                                // stray file at the root is not a page
        let b = html.range(of: "sub/b.html")!.lowerBound, o = html.range(of: "other/o.html")!.lowerBound
        #expect(b < o)                                                  // newest first
        #expect(previewRespond(root: root, method: "GET", target: "/", host: "evil.com", port: 47555, tasks: tasksPath).status == 403)
        #expect(r.isolated)
        for dest in ["empty", "iframe", "script"] {   // a review page's fetch or frame cannot read the task titles
            #expect(previewRespond(root: root, method: "GET", target: "/", host: "127.0.0.1:47555", port: 47555,
                                   tasks: tasksPath, fetchDest: dest).status == 403)
        }
        #expect(previewRespond(root: root, method: "GET", target: "/", host: "127.0.0.1:47555", port: 47555,
                               tasks: tasksPath, fetchDest: "document").status == 200)
    }

    @Test func homeMarksClosedTasksAndFoldersWithoutOne() throws {
        try "<title>N</title>".write(toFile: root + "/other/n.html", atomically: true, encoding: .utf8)
        #expect(previewHome(root: root, tasks: "- [x] Done | other | ~/y").contains("<tr data-closed>"))
        try FileManager.default.createDirectory(atPath: root + "/__version", withIntermediateDirectories: true)
        try "<title>V</title>".write(toFile: root + "/__version/v.html", atomically: true, encoding: .utf8)
        let none = previewHome(root: root, tasks: nil)
        #expect(!none.contains("__version/v.html"))                    // that path is the reload endpoint
        #expect(none.contains("no task") && !none.contains("<tr data-closed>"))
    }

    @Test func titleEntitiesAreDecoded() {
        #expect(decodeEntities("Plan &mdash; v2 &#8212; &#x2014; &middot; &amp;lt; &bogus; &#xZZ;") == "Plan — v2 — — · &lt; &bogus; &#xZZ;")
    }
}
