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
        for t in ["/team/../other/s.txt", "/team/%2e%2e/other/s.txt", "/team/link/s.txt", "/", "/.hidden/x"] {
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
}
