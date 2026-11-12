import Foundation
import Testing

/// Q37: every `String(localized: "…")` key in Sources has an entry in Resources/Localizable.xcstrings.
/// Interpolations and format specifiers both compare as one placeholder, so the check does not
/// guess types. SwiftUI literal keys (Text("…"), Button("…")) are not scanned.
struct LocalizationTests {
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// The keys of `String(localized: "…")` literals in `src`, interpolations as "\u{1}".
    static func localizedKeys(in src: String) -> [String] {
        let s = Array(src), marker = Array("String(localized: \"")
        var keys: [String] = [], i = 0
        while i + marker.count <= s.count {
            guard Array(s[i..<i + marker.count]) == marker else { i += 1; continue }
            i += marker.count
            var key = ""
            // Scan to the closing quote; skip over \( … ) with nested parens and quotes.
            while i < s.count, s[i] != "\"" {
                if s[i] == "\\", i + 1 < s.count {
                    let n = s[i + 1]
                    if n == "(" {
                        var depth = 1, inString = false
                        i += 2
                        while i < s.count, depth > 0 {
                            if s[i] == "\\" { i += 2; continue }
                            if s[i] == "\"" { inString.toggle() }
                            else if !inString, s[i] == "(" { depth += 1 }
                            else if !inString, s[i] == ")" { depth -= 1 }
                            i += 1
                        }
                        key.append("\u{1}")
                        continue
                    }
                    key.append(["n": "\n", "t": "\t", "\"": "\"", "\\": "\\"][n] ?? n)
                    i += 2
                    continue
                }
                key.append(s[i]); i += 1
            }
            keys.append(key)
        }
        return keys
    }

    /// A catalog key with its format specifiers as "\u{1}" and "%%" as "%".
    static func normalized(_ key: String) -> String {
        key.replacingOccurrences(of: #"%(lld|ld|d|@|lf|f)"#, with: "\u{1}", options: .regularExpression)
            .replacingOccurrences(of: "%%", with: "%")
    }

    @Test func scannerReadsInterpolationsAndNestedLiterals() {
        let src = #"x = String(localized: "\(a ?? String(localized: "b (c)")). d \"e\"") + String(localized: "f\(n)%")"#
        #expect(Self.localizedKeys(in: src) == ["\u{1}. d \"e\"", "f\u{1}%"])
        #expect(Self.normalized("f%lld%%") == "f\u{1}%")
    }

    @Test func everyLocalizedKeyIsInTheCatalog() throws {
        let data = try Data(contentsOf: repo.appendingPathComponent("Resources/Localizable.xcstrings"))
        let catalog = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(catalog["sourceLanguage"] as? String == "en")
        let strings = try #require(catalog["strings"] as? [String: Any])
        let known = Set(strings.keys.map(Self.normalized))
        var missing: [String] = []
        for dir in ["Sources/BossCore", "Sources/ClaudeBoss"] {
            let url = repo.appendingPathComponent(dir)
            for file in try FileManager.default.contentsOfDirectory(atPath: url.path) where file.hasSuffix(".swift") {
                let src = try String(contentsOf: url.appendingPathComponent(file), encoding: .utf8)
                missing += Self.localizedKeys(in: src).filter { !known.contains($0) }.map { "\(file): \($0)" }
            }
        }
        #expect(missing.isEmpty, "add these to Resources/Localizable.xcstrings: \(missing)")
        #expect(strings.count > 300)
    }
}
