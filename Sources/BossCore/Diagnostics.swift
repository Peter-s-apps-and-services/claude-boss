import Foundation

/// Export Diagnostics: logs, settings and crash reports in one zip the user can send,
/// with secrets, the home path and email addresses taken out.
public enum Diagnostics {
    /// Removes the exact `secrets`, any 32+ hex run (tokens end up in log lines), emails,
    /// and the home folder (paths carry the user name).
    public static func redact(_ text: String, home: String, secrets: [String]) -> String {
        var out = text
        for s in secrets where !s.isEmpty { out = out.replacingOccurrences(of: s, with: "<secret>") }
        out = out.replacingOccurrences(of: #"\b[0-9a-fA-F]{32,}\b"#, with: "<token>", options: .regularExpression)
        out = out.replacingOccurrences(of: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#,
                                       with: "<email>", options: .regularExpression)
        if home.count > 1 { out = out.replacingOccurrences(of: home, with: "~") }
        return out
    }

    /// Writes `files` (name in the zip → source; missing sources are skipped) plus `info.txt`,
    /// each redacted, into a zip at `zip`. Never include files that are secrets themselves.
    public static func export(files: [(name: String, url: URL)], info: String, home: String,
                              secrets: [String], to zip: URL) throws {
        precondition(zip.pathExtension == "zip")
        let fm = FileManager.default
        let stage = fm.temporaryDirectory.appendingPathComponent("boss-diag-\(UUID().uuidString)", isDirectory: true)
        let folder = stage.appendingPathComponent(zip.deletingPathExtension().lastPathComponent, isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }
        func put(_ name: String, _ text: String) throws {
            try Data(redact(text, home: home, secrets: secrets).utf8).write(to: folder.appendingPathComponent(name))
        }
        try put("info.txt", info)
        for f in files {
            guard let data = fm.contents(atPath: f.url.path) else { continue }
            try put(f.name, String(decoding: data, as: UTF8.self))
        }
        try? fm.removeItem(at: zip)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-c", "-k", "--keepParent", folder.path, zip.path]
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            throw NSError(domain: "Diagnostics", code: Int(p.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: "ditto failed with status \(p.terminationStatus)"])
        }
    }

    /// The newest crash reports macOS wrote for this app (`name` is the executable, e.g. ClaudeBoss).
    public static func crashReports(in dir: URL, name: String, limit: Int = 3) -> [URL] {
        let fm = FileManager.default
        let all = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        func date(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        return all.filter { $0.lastPathComponent.hasPrefix(name) && ["ips", "crash"].contains($0.pathExtension) }
            .sorted { date($0) > date($1) }.prefix(limit).map { $0 }
    }
}
