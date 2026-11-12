import Foundation

/// A palette Claude proposed from a photo, already made readable.
public struct PhotoSuggestion: Equatable, Sendable {
    /// Uppercased, at most 16 ASCII letters, digits and spaces; "PHOTO" if nothing is left.
    public var name: String
    public var light: Palette
    public var dark: Palette
    /// One line per readability fix, prefixed "Light: " or "Dark: ".
    public var fixes: [String]

    public init(name: String, light: Palette, dark: Palette, fixes: [String]) {
        self.name = name
        self.light = light
        self.dark = dark
        self.fixes = fixes
    }
}

public enum PhotoPaletteError: Error, Equatable, CustomStringConvertible {
    case claudeError(String)
    case notJSON
    case missingStructuredOutput
    case badField(String)
    case badHex(field: String, value: String)
    case chromaticCount(field: String, count: Int)

    public var description: String {
        switch self {
        case .claudeError(let text):
            let short = text.count > 200 ? String(text.prefix(200)) + "…" : text
            return "Claude reported an error: \(short)"
        case .notJSON: return "Claude's output was not JSON."
        case .missingStructuredOutput: return "Claude's output had no structured palette."
        case .badField(let field): return "Palette field \"\(field)\" is missing or has the wrong type."
        case .badHex(let field, let value): return "Palette field \"\(field)\" is not a #RRGGBB color: \"\(value)\"."
        case .chromaticCount(let field, let count):
            return "Palette field \"\(field)\" needs \(Palette.chromaticCount) colors, got \(count)."
        }
    }
}

/// User-saved presets (stored in UserDefaults as JSON by the app).
public struct NamedPalette: Codable, Equatable, Sendable {
    public var name: String
    public var palette: Palette

    public init(name: String, palette: Palette) {
        self.name = name
        self.palette = palette
    }
}

extension NamedPalette {
    /// UserDefaults JSON is untrusted: any bad shape yields an empty list, never a crash.
    public static func decodeList(_ data: Data) -> [NamedPalette] {
        (try? JSONDecoder().decode([NamedPalette].self, from: data)) ?? []
    }

    public static func encodeList(_ list: [NamedPalette]) -> Data {
        // Plain structs of strings and integers cannot fail to encode; a throw is a bug.
        guard let data = try? JSONEncoder().encode(list) else { preconditionFailure("palette list encode failed") }
        return data
    }
}

/// Turns a photo into a palette by asking `claude -p` for structured output.
public enum PhotoPalette {
    /// JSON Schema passed to `claude -p --json-schema`.
    public static let schema: String = {
        let hex = #"{"type":"string","pattern":"^#[0-9A-Fa-f]{6}$","description":"%@"}"#
        func color(_ description: String) -> String { hex.replacingOccurrences(of: "%@", with: description) }
        let tokens = """
        {"type":"object","additionalProperties":false,\
        "required":["paper","ink","mute","border","accent","message","chromatic"],\
        "properties":{\
        "paper":\(color("Background of every window and terminal.")),\
        "ink":\(color("Main text color.")),\
        "mute":\(color("Secondary, quieter text.")),\
        "border":\(color("Thick outlines around panels and buttons.")),\
        "accent":\(color("The one loud 'needs you' color, used sparingly.")),\
        "message":\(color("Fill of the user-message box, slightly off paper.")),\
        "chromatic":{"type":"array","minItems":12,"maxItems":12,"items":\(color("ANSI hue.")),\
        "description":"ANSI red, green, yellow, blue, magenta, cyan, then bright versions of the same six, in that order. Index 0 red marks errors and failed state; index 1 green marks success and running state."}}}
        """
        return """
        {"type":"object","additionalProperties":false,"required":["name","light","dark"],\
        "properties":{\
        "name":{"type":"string","description":"Short preset name, at most 16 letters, digits or spaces."},\
        "light":\(tokens),"dark":\(tokens)}}
        """
    }()

    /// Prompt text; `file` is the image's file name in the cwd (e.g. "photo.png").
    public static func prompt(file: String) -> String {
        precondition(!file.isEmpty, "photo file name is empty")
        return """
        Read the image file \(file) in the current directory. Use the Read tool on that one file only; \
        do not use any other tool or read any other file.

        Pick a color palette for "Claude Boss", a neo-brutalist macOS app: warm paper, black thick \
        outlines, one loud accent. The palette should capture the image's mood and colors. Give a light \
        variant and a dark variant, plus a short name for the preset.

        Text must stay readable: aim for 7:1 contrast for ink and mute text against paper, and 4.5:1 for \
        every chromatic hue against paper. Keep red reading as red (errors) and green as green (success).

        Return only the structured output.
        """
    }

    /// Parses the stdout of `claude -p --output-format json --json-schema ...`.
    public static func parse(_ output: Data) throws -> PhotoSuggestion {
        guard let envelope = (try? JSONSerialization.jsonObject(with: output)) as? [String: Any] else {
            throw PhotoPaletteError.notJSON
        }
        let result = envelope["result"] as? String
        if envelope["is_error"] as? Bool == true { throw PhotoPaletteError.claudeError(result ?? "unknown error") }
        let structured: [String: Any]
        if let object = envelope["structured_output"] as? [String: Any] {
            structured = object
        } else if let text = result,
                  let object = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] {
            structured = object
        } else {
            throw PhotoPaletteError.missingStructuredOutput
        }
        guard let rawName = structured["name"] as? String else { throw PhotoPaletteError.badField("name") }
        let (light, lightFixes) = readable(try palette(structured, "light"), dark: false)
        let (dark, darkFixes) = readable(try palette(structured, "dark"), dark: true)
        let suggestion = PhotoSuggestion(name: cleanName(rawName), light: light, dark: dark,
                                         fixes: lightFixes.map { "Light: " + $0 } + darkFixes.map { "Dark: " + $0 })
        assert(!suggestion.name.isEmpty && suggestion.name.count <= 16)
        return suggestion
    }

    private static func palette(_ root: [String: Any], _ key: String) throws -> Palette {
        guard let tokens = root[key] as? [String: Any] else { throw PhotoPaletteError.badField(key) }
        func rgb(_ value: Any?, _ field: String) throws -> RGB {
            guard let text = value as? String else { throw PhotoPaletteError.badField(field) }
            // RGB(hex:) also accepts no "#" and surrounding spaces; the schema does not.
            guard text.hasPrefix("#"), text.count == 7, let color = RGB(hex: text) else {
                throw PhotoPaletteError.badHex(field: field, value: text)
            }
            return color
        }
        func color(_ name: String) throws -> RGB { try rgb(tokens[name], "\(key).\(name)") }
        guard let list = tokens["chromatic"] as? [Any] else { throw PhotoPaletteError.badField("\(key).chromatic") }
        guard list.count == Palette.chromaticCount else {
            throw PhotoPaletteError.chromaticCount(field: "\(key).chromatic", count: list.count)
        }
        let chromatic = try list.enumerated().map { try rgb($1, "\(key).chromatic[\($0)]") }
        return Palette(paper: try color("paper"), ink: try color("ink"), mute: try color("mute"),
                       border: try color("border"), accent: try color("accent"), message: try color("message"),
                       chromatic: chromatic)
    }

    private static func cleanName(_ raw: String) -> String {
        let kept = raw.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == " ") }
        let words = kept.split(separator: " ").joined(separator: " ")
        let name = String(words.prefix(16)).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "PHOTO" : name
    }

    private static let hueNames = ["Red", "Green", "Yellow", "Blue", "Magenta", "Cyan"]

    /// Makes a palette readable; returns the fixed palette plus one human line per fix
    /// (e.g. "Muted text darkened: 3.9:1 → 7.0:1").
    public static func readable(_ p: Palette, dark: Bool) -> (Palette, [String]) {
        var p = p
        var fixes: [String] = []
        let far = dark ? RGB(0xFFFFFF) : RGB(0x000000)   // where text goes to gain contrast
        let verb = dark ? "lightened" : "darkened"
        func ratio(_ x: Double) -> String { String(format: "%.1f:1", x) }

        // 1. Direction: light presets need paper brighter than ink, dark presets the reverse.
        if dark ? p.paper.luminance > p.ink.luminance : p.paper.luminance < p.ink.luminance {
            swap(&p.paper, &p.ink)
            fixes.append("Paper and text swapped (\(dark ? "dark" : "light") preset had them reversed)")
        }

        // Mixes `color` toward `target` in 5% steps until `ok`; t = 1 is target itself.
        func push(_ color: RGB, to target: RGB, until ok: (RGB) -> Bool) -> RGB {
            for step in 0...20 {
                let moved = color.mixed(with: target, Double(step) / 20)
                if ok(moved) { return moved }
            }
            return target
        }

        // 2. Ink: move toward black/white; if even that fails, move paper the other way.
        let inkBefore = RGB.contrast(p.ink, p.paper)
        if inkBefore < 7 {
            p.ink = push(p.ink, to: far) { RGB.contrast($0, p.paper) >= 7 }
            if RGB.contrast(p.ink, p.paper) < 7 {
                let paperFar = dark ? RGB(0x000000) : RGB(0xFFFFFF)
                let ink = p.ink
                p.paper = push(p.paper, to: paperFar) { RGB.contrast(ink, $0) >= 7 }
                fixes.append("Paper \(dark ? "darkened" : "lightened") to fit text")
            }
            fixes.append("Text \(verb): \(ratio(inkBefore)) → \(ratio(RGB.contrast(p.ink, p.paper)))")
        }
        assert(RGB.contrast(p.ink, p.paper) >= 7)

        // Steps 3-6 only move the one color; black/white always suffices once ink passes.
        let paper = p.paper
        func fix(_ label: String, _ color: RGB, _ minimum: Double) -> RGB {
            let before = RGB.contrast(color, paper)
            guard before < minimum else { return color }
            let moved = push(color, to: far) { RGB.contrast($0, paper) >= minimum }
            fixes.append("\(label) \(verb): \(ratio(before)) → \(ratio(RGB.contrast(moved, paper)))")
            return moved
        }
        p.mute = fix("Muted text", p.mute, 7)

        // 4. The message box may sit close to paper, but ink must read on it.
        let messageBefore = RGB.contrast(p.ink, p.message)
        if messageBefore < 7 {
            let ink = p.ink
            p.message = push(p.message, to: paper) { RGB.contrast(ink, $0) >= 7 }
            fixes.append("Message box moved toward paper: \(ratio(messageBefore)) → \(ratio(RGB.contrast(ink, p.message)))")
        }

        p.border = fix("Border", p.border, 3)
        p.accent = fix("Accent", p.accent, 3)
        for i in 0..<Palette.chromaticCount {
            p.chromatic[i] = fix((i < 6 ? "" : "Bright ") + hueNames[i % 6], p.chromatic[i], 4.5)
        }

        assert(dark ? p.paper.luminance <= p.ink.luminance : p.paper.luminance >= p.ink.luminance)
        assert(RGB.contrast(p.ink, p.paper) >= 7 && RGB.contrast(p.mute, p.paper) >= 7)
        assert(RGB.contrast(p.ink, p.message) >= 7)
        assert(RGB.contrast(p.border, p.paper) >= 3 && RGB.contrast(p.accent, p.paper) >= 3)
        assert(p.chromatic.allSatisfy { RGB.contrast($0, p.paper) >= 4.5 })
        return (p, fixes)
    }
}
