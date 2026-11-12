import Foundation
import os

/// App log: unified logging (Console.app, `log show --predicate 'subsystem == "ClaudeBoss"'`)
/// plus a size-capped file in the support dir, so Export Diagnostics has something to ship.
/// No file until `Log.start(file:)`: tests and the `boss` CLI only reach os_log.
public enum Log {
    private static let logger = Logger(subsystem: "ClaudeBoss", category: "app")
    private static let sink = LogFile()

    /// Called once by the app at launch. `maxBytes` caps boss.log; one older file (boss.1.log) is kept.
    public static func start(file: URL, maxBytes: Int = 1_000_000) {
        precondition(maxBytes > 0)
        sink.configure(file, maxBytes: maxBytes)
    }

    public static func info(_ text: String) { write("INFO", text); logger.info("\(text, privacy: .public)") }
    public static func error(_ text: String) { write("ERROR", text); logger.error("\(text, privacy: .public)") }

    /// The rotated-out file next to `file` (boss.log → boss.1.log).
    public static func older(_ file: URL) -> URL {
        file.deletingPathExtension().appendingPathExtension("1").appendingPathExtension(file.pathExtension)
    }

    private static func write(_ level: String, _ text: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        sink.append("\(stamp) \(level) \(text)\n")
    }
}

/// The size-capped file behind `Log`; its own type so tests can use one without the global.
public final class LogFile: @unchecked Sendable {
    private let lock = NSLock()
    private var file: URL?
    private var maxBytes = 0

    public init() {}

    public func configure(_ url: URL, maxBytes: Int) {
        lock.lock(); defer { lock.unlock() }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        file = url
        self.maxBytes = maxBytes
    }

    public func append(_ line: String) {
        lock.lock(); defer { lock.unlock() }
        guard let file else { return }
        let fm = FileManager.default
        // ponytail: rotate on write by size, one old file; enough for "what happened today".
        let size = (try? fm.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
        if size >= maxBytes {
            let old = Log.older(file)
            try? fm.removeItem(at: old)
            try? fm.moveItem(at: file, to: old)
        }
        try? appendToFile(file.path, line)
    }
}
