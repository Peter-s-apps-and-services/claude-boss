import Foundation

/// Claude Code theme given to every session via --settings. "light-ansi" draws every color
/// from the 16 ANSI slots, so the terminal palette alone decides how a session looks.
public let claudeCodeTheme = "light-ansi"

/// One 24-bit sRGB color. Stored as bytes so presets, UserDefaults JSON and the terminal
/// all agree exactly; no floating point drift between a saved palette and a reloaded one.
public struct RGB: Equatable, Hashable, Codable, Sendable {
    public var r: UInt8, g: UInt8, b: UInt8

    public init(r: UInt8, g: UInt8, b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }

    /// 0xRRGGBB literal. Presets are written this way, so a bad literal is a programmer error.
    public init(_ hex: UInt32) {
        precondition(hex <= 0xFFFFFF, "RGB literal wider than 24 bits")
        self.init(r: UInt8((hex >> 16) & 0xFF), g: UInt8((hex >> 8) & 0xFF), b: UInt8(hex & 0xFF))
        assert(UInt32(r) << 16 | UInt32(g) << 8 | UInt32(b) == hex)
    }

    /// User-typed hex. Only the full six-digit form is accepted: 3- and 8-digit forms are
    /// ambiguous about alpha and expansion, so they are rejected rather than guessed at.
    public init?(hex: String) {
        var text = Substring(hex.trimmingCharacters(in: .whitespacesAndNewlines))
        if text.hasPrefix("#") { text = text.dropFirst() }
        guard text.count == 6 else { return nil }
        // UInt32(_:radix:) accepts a leading "+" or "-", so check the digits ourselves.
        guard text.allSatisfy({ $0.isHexDigit && $0.isASCII }) else { return nil }
        guard let value = UInt32(text, radix: 16) else { return nil }
        assert(value <= 0xFFFFFF)
        self.init(value)
    }

    public var hex: String {
        let text = String(format: "#%02X%02X%02X", r, g, b)
        assert(text.count == 7)
        return text
    }

    /// WCAG 2 relative luminance: the input to every contrast check below.
    public var luminance: Double {
        func linear(_ channel: UInt8) -> Double {
            let c = Double(channel) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let value = 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        assert(value >= 0)
        assert(value <= 1.0000001)
        return value
    }

    /// WCAG contrast ratio, 1 (identical) to 21 (black on white). Order does not matter.
    public static func contrast(_ a: RGB, _ b: RGB) -> Double {
        let hi = max(a.luminance, b.luminance)
        let lo = min(a.luminance, b.luminance)
        let ratio = (hi + 0.05) / (lo + 0.05)
        assert(ratio >= 1)
        assert(ratio <= 21.0001)
        return ratio
    }

    /// A fill that carries white text at `min` contrast or better: self, darkened toward
    /// black in 5% steps until it does. For "active" buttons (RELAUNCH green, AWAKE red) in
    /// any palette, the user's own colors included.
    public func fillForWhiteText(min: Double = 4.5) -> RGB {
        precondition(min >= 1 && min <= 21)
        var t = 0.0, c = self
        while RGB.contrast(c, RGB(0xFFFFFF)) < min, t < 1 { t = Swift.min(1, t + 0.05); c = mixed(with: RGB(0x000000), t) }
        assert(RGB.contrast(c, RGB(0xFFFFFF)) >= min)
        return c
    }

    /// Straight per-channel blend in sRGB: t = 0 is self, t = 1 is other. Not perceptual,
    /// but derived colors (selection, bash box) only need to land between two known ones.
    public func mixed(with other: RGB, _ t: Double) -> RGB {
        precondition(t >= 0 && t <= 1, "mix fraction outside 0...1")
        func blend(_ a: UInt8, _ b: UInt8) -> UInt8 {
            let value = (Double(a) + (Double(b) - Double(a)) * t).rounded()
            assert(value >= 0 && value <= 255)
            return UInt8(value)
        }
        let result = RGB(r: blend(r, other.r), g: blend(g, other.g), b: blend(b, other.b))
        assert(t != 0 || result == self)
        assert(t != 1 || result == other)
        return result
    }
}

/// Every color the app and its terminals use. Claude Code's light-ansi theme picks ANSI
/// slots by role, not by hue, so the palette is described by role too: in a dark preset
/// `ink` (slot 0) is the light color, and the session still reads correctly.
public struct Palette: Equatable, Codable, Sendable {
    /// ANSI 1-6 plus 9-14: red, green, yellow, blue, magenta, cyan, normal then bright.
    public static let chromaticCount = 12

    public var paper: RGB
    public var ink: RGB
    public var mute: RGB
    public var border: RGB
    public var accent: RGB
    public var message: RGB
    public var chromatic: [RGB]

    public init(paper: RGB, ink: RGB, mute: RGB, border: RGB, accent: RGB, message: RGB, chromatic: [RGB]) {
        precondition(chromatic.count == Palette.chromaticCount, "palette needs 12 chromatic colors")
        self.paper = paper
        self.ink = ink
        self.mute = mute
        self.border = border
        self.accent = accent
        self.message = message
        self.chromatic = chromatic
    }

    /// The 16 terminal slots, by the roles light-ansi reads them in.
    public var ansi: [RGB] {
        assert(chromatic.count == Palette.chromaticCount)
        // Slot 15 is the bash-message box: half way to paper so it is quieter than the
        // user-message box (slot 7) and the two kinds of message stay distinguishable.
        let slots = [ink] + chromatic[0..<6] + [message, mute] + chromatic[6..<12] + [message.mixed(with: paper, 0.5)]
        assert(slots.count == 16)
        return slots
    }

    /// Text selection: a light wash of ink over paper, so selected text keeps its own color.
    public var selection: RGB { paper.mixed(with: ink, 0.2) }

    /// A dark preset is one whose text is brighter than its background.
    public var isDark: Bool { paper.luminance < ink.luminance }

    public static let standard: Palette = PalettePreset.ivory.palette

    /// UserDefaults JSON is untrusted: garbage, an older shape, or a hand-edited array of the
    /// wrong length all yield nil, so the caller falls back to a preset instead of crashing.
    public static func decode(_ data: Data) -> Palette? {
        // init(from:) rejects a wrong chromatic count, so try? covers every bad shape.
        guard let palette = try? JSONDecoder().decode(Palette.self, from: data) else { return nil }
        assert(palette.chromatic.count == chromaticCount)
        return palette
    }

    public func encoded() -> Data {
        assert(chromatic.count == Palette.chromaticCount)
        // Encoding plain structs of integers and arrays cannot fail; a throw here is a bug.
        guard let data = try? JSONEncoder().encode(self) else { preconditionFailure("palette encode failed") }
        assert(!data.isEmpty)
        return data
    }

    /// Decoding goes through a plain mirror so a wrong chromatic count becomes a decoding
    /// error instead of tripping the memberwise initializer's precondition.
    private struct Stored: Codable {
        var paper: RGB, ink: RGB, mute: RGB, border: RGB, accent: RGB, message: RGB
        var chromatic: [RGB]
    }

    public init(from decoder: Decoder) throws {
        let stored = try Stored(from: decoder)
        guard stored.chromatic.count == Palette.chromaticCount else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                    debugDescription: "chromatic must have 12 colors"))
        }
        self.init(paper: stored.paper, ink: stored.ink, mute: stored.mute, border: stored.border,
                  accent: stored.accent, message: stored.message, chromatic: stored.chromatic)
    }

    public func encode(to encoder: Encoder) throws {
        try Stored(paper: paper, ink: ink, mute: mute, border: border,
                   accent: accent, message: message, chromatic: chromatic).encode(to: encoder)
    }
}

public enum PalettePreset: String, CaseIterable, Sendable {
    case ivory, paper, sepia, dark, soot, night, noir

    public var title: String { rawValue.uppercased() }

    /// The dark presets; the COLORS sheet lists them on their own row.
    public var isDark: Bool { [.dark, .soot, .night, .noir].contains(self) }

    public var palette: Palette {
        let palette: Palette
        switch self {
        case .ivory: palette = PalettePreset.ivoryPalette
        case .paper: palette = PalettePreset.paperPalette
        case .sepia: palette = PalettePreset.sepiaPalette
        case .dark: palette = PalettePreset.darkPalette
        case .soot: palette = PalettePreset.sootPalette
        case .night: palette = PalettePreset.nightPalette
        case .noir: palette = PalettePreset.noirPalette
        }
        assert(palette.chromatic.count == Palette.chromaticCount)
        assert(palette.isDark == isDark)
        return palette
    }

    private static func make(_ paper: UInt32, _ ink: UInt32, _ mute: UInt32, _ border: UInt32,
                             _ accent: UInt32, _ message: UInt32, _ chromatic: [UInt32]) -> Palette {
        Palette(paper: RGB(paper), ink: RGB(ink), mute: RGB(mute), border: RGB(border),
                accent: RGB(accent), message: RGB(message), chromatic: chromatic.map { RGB($0) })
    }

    /// The original look, byte for byte. Its bright green, yellow and cyan sit just under
    /// 4.5:1 on paper; they are kept anyway because changing them would change the look.
    private static let ivoryPalette = make(
        0xF1EAD8, 0x141413, 0x4A4740, 0x141413, 0xD7261E, 0xE3D9C1,
        [0xB3261E, 0x2E6B30, 0x7A5600, 0x1F55A0, 0x853795, 0x0B6676,
         0xC4302A, 0x3A7D3C, 0x8C6400, 0x2F63B8, 0x9A45AA, 0x127A8C])

    /// Cool near-white: office paper under daylight.
    private static let paperPalette = make(
        0xF8F8F6, 0x16181C, 0x50545C, 0x16181C, 0xD7261E, 0xE8E9EC,
        [0xB42318, 0x26702F, 0x7A5900, 0x1D56A8, 0x8A3399, 0x0A6878,
         0xC22F25, 0x2F7D38, 0x876300, 0x2A63BC, 0x9A40AA, 0x0F7686])

    /// Warm tan with brown ink; chromatics pulled toward earth tones so nothing glows.
    private static let sepiaPalette = make(
        0xE9DBBF, 0x23170B, 0x4F3D2A, 0x23170B, 0xB8261A, 0xDBC9A6,
        [0x9E2A1A, 0x3C5F22, 0x6B4A00, 0x2D4E86, 0x7A3268, 0x1E5C5C,
         0xA8321F, 0x456A28, 0x6E5000, 0x34588F, 0x823A70, 0x226464])

    /// Warm dark. Chromatics are lightened pastels because the light-theme hues vanish on
    /// a near-black background; the accent is a brighter red for the same reason.
    private static let darkPalette = make(
        0x1B1B1A, 0xECE6D6, 0xB5B0A6, 0xECE6D6, 0xF2554A, 0x2F2E2B,
        [0xF07A6E, 0x86C77F, 0xE0B74E, 0x7FA8EA, 0xC992D8, 0x5FC2CC,
         0xFF968B, 0x9FDB97, 0xF0CC6A, 0x9CBEF5, 0xDBA9E8, 0x7FD6DE])

    /// Ivory turned over: warm charcoal, soft ivory text, a warm stone frame that stays heavy
    /// without glaring. Off-white rather than max white (no halation), Gruvbox-style earthy hues.
    private static let sootPalette = make(
        0x1D1B17, 0xEBE3CF, 0xB5AB96, 0xC8BEA6, 0xFF5A45, 0x322E27,
        [0xF27B66, 0x9DC46A, 0xEBB743, 0x86A8D8, 0xD892B0, 0x74BFA2,
         0xFF9783, 0xB5D88A, 0xF4CC6A, 0xA3BEE6, 0xE6ADC6, 0x92D3B9])

    /// Blue night print: indigo-navy paper, cream text and frames, a hot red second colour.
    /// Chromatics from Tokyo Night, the muted tier from Nord.
    private static let nightPalette = make(
        0x161B2E, 0xEFE6D0, 0xA3ABC2, 0xDCD2BA, 0xFF5E57, 0x252D47,
        [0xF7768E, 0x9ECE6A, 0xE0AF68, 0x7AA2F7, 0xBB9AF7, 0x7DCFFF,
         0xFF95A8, 0xB6DD8C, 0xECC68E, 0x9BB9FA, 0xCFB6FA, 0xA2DCFF])

    /// Maximum contrast: near-black paper, full ivory frames, one loud signal red.
    private static let noirPalette = make(
        0x0F0F0F, 0xECE6D5, 0xB9B4A7, 0xF1EAD8, 0xFF4136, 0x222221,
        [0xFF6A5C, 0x5FD068, 0xFFD23F, 0x5C9DFF, 0xE57BE0, 0x3FD0D8,
         0xFF8F84, 0x86E08C, 0xFFE173, 0x8AB8FF, 0xF09FEC, 0x74E0E6])
}
