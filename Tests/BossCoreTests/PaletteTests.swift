import Foundation
import Testing
@testable import BossCore

private let white = RGB(0xFFFFFF)
private let black = RGB(0x000000)

@Test func hexParsesValidForms() {
    #expect(RGB(hex: "#F1EAD8") == RGB(r: 0xF1, g: 0xEA, b: 0xD8))
    #expect(RGB(hex: "f1ead8") == RGB(0xF1EAD8))
    #expect(RGB(hex: "  #aBcDeF\n") == RGB(0xABCDEF))
    #expect(RGB(hex: "#000000") == black)
    #expect(RGB(hex: "FFFFFF") == white)
}

@Test func hexRejectsInvalidForms() {
    for bad in ["", "#", "#FFF", "FFF", "#FFFFFFFF", "FFFFFF00", "#GGGGGG", "##FFFFFF", "##FFFFF",
                "+FFFFF", "-FFFFF", "#12 456", "FF FF FF", "#ＡＢＣＤＥＦ", "0xFFFF"] {
        #expect(RGB(hex: bad) == nil, "accepted \(bad)")
    }
}

@Test func hexRoundTrips() {
    #expect(RGB(0x0B6676).hex == "#0B6676")
    #expect(RGB(hex: "#abcdef")?.hex == "#ABCDEF")
    for preset in PalettePreset.allCases {
        for color in preset.palette.ansi + [preset.palette.border, preset.palette.accent] {
            #expect(RGB(hex: color.hex) == color)
        }
    }
}

@Test func luminanceAndContrastMatchWCAG() {
    #expect(abs(white.luminance - 1) < 1e-9)
    #expect(black.luminance == 0)
    #expect(abs(RGB.contrast(black, white) - 21) < 0.01)
    #expect(abs(RGB.contrast(white, black) - 21) < 0.01)
    #expect(RGB.contrast(RGB(0x7A5600), RGB(0x7A5600)) == 1)
    let a = RGB(0xD7261E), b = RGB(0xF1EAD8)
    #expect(RGB.contrast(a, b) == RGB.contrast(b, a))
    #expect(RGB.contrast(a, b) > 1)
    #expect(RGB.contrast(a, b) < 21)
}

@Test func mixedBlendsLinearly() {
    let a = RGB(0x102030), b = RGB(0x305070)
    #expect(a.mixed(with: b, 0) == a)
    #expect(a.mixed(with: b, 1) == b)
    #expect(a.mixed(with: b, 0.5) == RGB(0x203850))
    #expect(black.mixed(with: white, 0.5) == RGB(0x808080), "127.5 rounds up")
    #expect(white.mixed(with: black, 0.2) == RGB(0xCCCCCC))
}

@Test func ansiPlacesEveryRole() {
    for preset in PalettePreset.allCases {
        let p = preset.palette
        let ansi = p.ansi
        #expect(ansi.count == 16)
        #expect(ansi[0] == p.ink)
        #expect(Array(ansi[1...6]) == Array(p.chromatic[0..<6]))
        #expect(ansi[7] == p.message)
        #expect(ansi[8] == p.mute)
        #expect(Array(ansi[9...14]) == Array(p.chromatic[6..<12]))
        #expect(ansi[15] == p.message.mixed(with: p.paper, 0.5))
        #expect(p.selection == p.paper.mixed(with: p.ink, 0.2))
    }
}

@Test func encodedPalettesDecodeBack() {
    for preset in PalettePreset.allCases {
        #expect(Palette.decode(preset.palette.encoded()) == preset.palette)
    }
}

@Test func decodeRejectsGarbage() throws {
    #expect(Palette.decode(Data()) == nil)
    #expect(Palette.decode(Data("not json".utf8)) == nil)
    #expect(Palette.decode(Data("{}".utf8)) == nil)
    #expect(Palette.decode(Data("[1,2,3]".utf8)) == nil)
    // A well-formed palette with one chromatic missing (or one extra) is still rejected.
    var object = try #require(JSONSerialization.jsonObject(with: Palette.standard.encoded()) as? [String: Any])
    var chromatic = try #require(object["chromatic"] as? [Any])
    let full = chromatic
    chromatic.removeLast()
    object["chromatic"] = chromatic
    #expect(Palette.decode(try JSONSerialization.data(withJSONObject: object)) == nil)
    object["chromatic"] = full + [full[0]]
    #expect(Palette.decode(try JSONSerialization.data(withJSONObject: object)) == nil)
    object["chromatic"] = full
    #expect(Palette.decode(try JSONSerialization.data(withJSONObject: object)) == Palette.standard)
    // A channel outside 0...255 cannot be a UInt8.
    object["paper"] = ["r": 256, "g": 0, "b": 0]
    #expect(Palette.decode(try JSONSerialization.data(withJSONObject: object)) == nil)
}

@Test func standardIsIvoryAndIvoryIsTheOriginalLook() {
    let p = Palette.standard
    #expect(p == PalettePreset.ivory.palette)
    #expect(p.paper.hex == "#F1EAD8")
    #expect(p.ink.hex == "#141413")
    #expect(p.mute.hex == "#4A4740")
    #expect(p.border.hex == "#141413")
    #expect(p.accent.hex == "#D7261E")
    #expect(p.chromatic.map(\.hex) == ["#B3261E", "#2E6B30", "#7A5600", "#1F55A0", "#853795", "#0B6676",
                                       "#C4302A", "#3A7D3C", "#8C6400", "#2F63B8", "#9A45AA", "#127A8C"])
    #expect(PalettePreset.allCases.map(\.title) == ["IVORY", "PAPER", "SEPIA", "DARK", "SOOT", "NIGHT", "NOIR"])
    #expect(claudeCodeTheme == "light-ansi")
}

/// Ivory's chromatics are frozen to the original look; three of its bright slots
/// (green, yellow, cyan) measure 4.18-4.44 on its paper, so ivory gets a lower floor.
private func chromaticFloor(_ preset: PalettePreset) -> Double { preset == .ivory ? 4.1 : 4.5 }

@Test(arguments: PalettePreset.allCases)
func presetIsReadable(_ preset: PalettePreset) {
    let p = preset.palette
    #expect(RGB.contrast(p.ink, p.paper) >= 12)
    #expect(RGB.contrast(p.mute, p.paper) >= 7)
    #expect(RGB.contrast(p.ink, p.message) >= 7)
    #expect(RGB.contrast(p.accent, p.paper) >= 3)
    #expect(p.message != p.paper)
    #expect(RGB.contrast(p.message, p.paper) < 1.6)
    #expect(p.chromatic.count == 12)
    for (i, color) in p.chromatic.enumerated() {
        #expect(RGB.contrast(color, p.paper) >= chromaticFloor(preset), "chromatic \(i) \(color.hex)")
    }
    // The normal (non-bright) slots carry most diff text and meet 4.5 everywhere, ivory included.
    for color in p.chromatic[0..<6] {
        #expect(RGB.contrast(color, p.paper) >= 4.5, "\(color.hex)")
    }
    #expect(p.isDark == preset.isDark)
    // Dark presets: every hue also reads on the user-message box, and the frame stays heavy.
    if preset.isDark && preset != .dark {
        for color in p.chromatic { #expect(RGB.contrast(color, p.message) >= 4.5, "\(preset) \(color.hex) on message") }
        #expect(RGB.contrast(p.border, p.paper) >= 7)
        #expect(RGB.contrast(p.accent, p.paper) >= 4.5)
    }
}

@Test func activeFillsCarryWhiteTextInEveryPreset() {
    for preset in PalettePreset.allCases {
        let p = preset.palette
        for base in [p.chromatic[1], p.accent] {
            let fill = base.fillForWhiteText()
            #expect(RGB.contrast(fill, white) >= 4.5, "\(preset) \(base.hex)")
        }
    }
    #expect(black.fillForWhiteText() == black)   // already dark enough: unchanged
}
