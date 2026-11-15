import Foundation

/// Backslash-escapes a path the way Terminal does on a file drop; Claude Code unescapes it
/// and recognises image paths, so they attach as [Image #n]. Nothing is ever run: the text
/// only lands in the prompt.
public func dropQuote(_ path: String) -> String {
    var out = ""
    for ch in path.unicodeScalars {
        if ch.value < 0x20 || ch.value == 0x7f { continue }   // control chars (incl. ESC) would break the paste
        if !(ch.properties.isAlphabetic || ch.properties.numericType != nil || "/._-+@,:=~%".unicodeScalars.contains(ch)) {
            out.append("\\")
        }
        out.unicodeScalars.append(ch)
    }
    return out
}

/// All dropped paths as one bracketed paste, space-separated, no Enter: the user adds text first.
public func dropPaste(_ paths: [String]) -> String? {
    let body = paths.map(dropQuote).filter { !$0.isEmpty }.joined(separator: " ")
    return body.isEmpty ? nil : "\u{1b}[200~" + body + " \u{1b}[201~"
}

/// Temp files (raw dropped image data) older than a day are deleted at launch.
public func expiredDrops(_ files: [(path: String, modified: Date)], now: Date, maxAge: TimeInterval = 86_400) -> [String] {
    files.filter { now.timeIntervalSince($0.modified) > maxAge }.map(\.path)
}
