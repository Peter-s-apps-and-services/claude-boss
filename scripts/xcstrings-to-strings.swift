// Turns a String Catalog (.xcstrings) into a classic .strings file for one language.
// Xcode compiles catalogs with xcstringstool; Command Line Tools have neither, so bundle.sh runs this.
// Usage: swift scripts/xcstrings-to-strings.swift <in.xcstrings> <lang> <out.strings>
// Fails (exit 1) on unreadable or malformed JSON, so a broken catalog stops the build.
import Foundation

func fail(_ why: String) -> Never {
    FileHandle.standardError.write(Data("xcstrings-to-strings: \(why)\n".utf8))
    exit(1)
}

let args = CommandLine.arguments
guard args.count == 4 else { fail("usage: <in.xcstrings> <lang> <out.strings>") }
let (input, lang, output) = (args[1], args[2], args[3])
guard let data = FileManager.default.contents(atPath: input) else { fail("cannot read \(input)") }
guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { fail("\(input) is not valid JSON") }
guard let source = root["sourceLanguage"] as? String,
      let strings = root["strings"] as? [String: [String: Any]] else { fail("\(input): missing sourceLanguage or strings") }

/// The value for `lang`: its stringUnit, else the key itself when `lang` is the source language.
func value(_ key: String, _ entry: [String: Any]) -> String? {
    let loc = (entry["localizations"] as? [String: Any])?[lang] as? [String: Any]
    if let unit = loc?["stringUnit"] as? [String: Any] {
        guard let v = unit["value"] as? String else { fail("\"\(key)\": stringUnit has no value") }
        return v
    }
    if loc?["variations"] != nil { fail("\"\(key)\": variations (plurals) are not supported by this converter") }
    return lang == source ? key : nil
}

func quoted(_ s: String) -> String {
    var out = "\""
    for c in s.unicodeScalars {
        switch c {
        case "\\": out += "\\\\"
        case "\"": out += "\\\""
        case "\n": out += "\\n"
        case "\t": out += "\\t"
        default: out.unicodeScalars.append(c)
        }
    }
    return out + "\""
}

var lines = ["/* Generated from \((input as NSString).lastPathComponent) by scripts/xcstrings-to-strings.swift. Do not edit. */"]
for key in strings.keys.sorted() {
    if let v = value(key, strings[key]!) { lines.append("\(quoted(key)) = \(quoted(v));") }
}
do {
    try (lines.joined(separator: "\n") + "\n").write(toFile: output, atomically: true, encoding: .utf8)
} catch { fail("cannot write \(output): \(error.localizedDescription)") }
