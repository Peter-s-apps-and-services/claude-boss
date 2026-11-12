import Foundation

/// A typed JSON tree. Hook payloads carry free-form objects (tool_input,
/// permission_suggestions) that we display or pass back verbatim, so we keep
/// them typed instead of dropping to [String: Any].
public enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let b = try? c.decode(Bool.self) { self = .bool(b); return }
        if let n = try? c.decode(Double.self) { self = .number(n); return }
        if let s = try? c.decode(String.self) { self = .string(s); return }
        if let a = try? c.decode([JSONValue].self) { self = .array(a); return }
        if let o = try? c.decode([String: JSONValue].self) { self = .object(o); return }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "not JSON")
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let n): try c.encode(n)
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }

    public subscript(key: String) -> JSONValue? {
        guard case .object(let o) = self else { return nil }
        return o[key]
    }

    public var string: String? {
        guard case .string(let s) = self else { return nil }
        return s
    }

    public var number: Double? {
        guard case .number(let n) = self else { return nil }
        return n
    }

    /// One-line human summary of a tool input, for the red permission box.
    /// Prefers the field a human recognises (the command, the file) over raw JSON.
    public var summary: String {
        for key in ["command", "file_path", "url", "pattern", "prompt", "description"] {
            if let s = self[key]?.string { return s }
        }
        let data = (try? JSONEncoder().encode(self)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    /// The whole tool input, for the permission READ sheet: AskUserQuestion as numbered
    /// questions with lettered options; anything else as "key:" + raw value, the summary
    /// fields first, so multi-line commands and file edits read as written.
    public var readable: String {
        if case .array(let qs)? = self["questions"] {
            return qs.enumerated().map { i, q in
                var lines = ["\(i + 1). " + [q["header"]?.string, q["question"]?.string].compactMap { $0 }.joined(separator: " — ")]
                if q["multiSelect"] == .bool(true) { lines.append("   (pick any)") }
                if case .array(let opts)? = q["options"] {
                    for (j, o) in opts.enumerated() {
                        let letter = String(UnicodeScalar(UInt8(97 + j % 26)))
                        lines.append("   \(letter)) " + (o["label"]?.string ?? o.text))
                        if let d = o["description"]?.string { lines.append("      " + d) }
                    }
                }
                return lines.joined(separator: "\n")
            }.joined(separator: "\n\n")
        }
        guard case .object(let o) = self else { return text }
        let first = ["command", "file_path", "url", "pattern", "prompt", "description"]
        let keys = first.filter { o[$0] != nil } + o.keys.filter { !first.contains($0) }.sorted()
        return keys.map { "\($0):\n\(o[$0]!.text)" }.joined(separator: "\n\n")
    }

    /// A string as is; anything else as pretty JSON.
    private var text: String {
        if let s = string { return s }
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return String(decoding: (try? e.encode(self)) ?? Data(), as: UTF8.self)
    }
}
