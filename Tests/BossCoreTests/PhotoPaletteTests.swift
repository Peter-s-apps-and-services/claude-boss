import Foundation
import Testing
@testable import BossCore

private func tokens(_ p: Palette) -> [String: Any] {
    ["paper": p.paper.hex, "ink": p.ink.hex, "mute": p.mute.hex, "border": p.border.hex,
     "accent": p.accent.hex, "message": p.message.hex, "chromatic": p.chromatic.map(\.hex)]
}

private func structured(name: String = "Harbour dusk!", light: [String: Any]? = nil,
                        dark: [String: Any]? = nil) -> [String: Any] {
    ["name": name, "light": light ?? tokens(PalettePreset.paper.palette),
     "dark": dark ?? tokens(PalettePreset.dark.palette)]
}

private func envelope(_ fields: [String: Any]) -> Data {
    var all: [String: Any] = ["type": "result", "subtype": "success", "is_error": false, "duration_ms": 9120,
                              "num_turns": 2, "result": "", "session_id": "abc", "total_cost_usd": 0.03]
    all.merge(fields) { $1 }
    return try! JSONSerialization.data(withJSONObject: all)
}

private func parseError(_ data: Data) -> PhotoPaletteError? {
    do { _ = try PhotoPalette.parse(data); return nil } catch { return error as? PhotoPaletteError }
}

private func passes(_ p: Palette, dark: Bool) -> Bool {
    (dark ? p.paper.luminance <= p.ink.luminance : p.paper.luminance >= p.ink.luminance)
        && RGB.contrast(p.ink, p.paper) >= 7 && RGB.contrast(p.mute, p.paper) >= 7
        && RGB.contrast(p.ink, p.message) >= 7
        && RGB.contrast(p.border, p.paper) >= 3 && RGB.contrast(p.accent, p.paper) >= 3
        && p.chromatic.allSatisfy { RGB.contrast($0, p.paper) >= 4.5 }
}

@Test func schemaIsValidJSON() throws {
    let object = try JSONSerialization.jsonObject(with: Data(PhotoPalette.schema.utf8)) as? [String: Any]
    #expect(object?["required"] as? [String] == ["name", "light", "dark"])
    let light = (object?["properties"] as? [String: Any])?["light"] as? [String: Any]
    let chromatic = (light?["properties"] as? [String: Any])?["chromatic"] as? [String: Any]
    #expect(chromatic?["minItems"] as? Int == 12)
    #expect(chromatic?["maxItems"] as? Int == 12)
    #expect(PhotoPalette.prompt(file: "photo.png").contains("photo.png"))
}

@Test func parseHappyPath() throws {
    let s = try PhotoPalette.parse(envelope(["structured_output": structured()]))
    #expect(s.name == "HARBOUR DUSK")
    #expect(s.light == PalettePreset.paper.palette)
    #expect(s.dark == PalettePreset.dark.palette)
    #expect(s.fixes.isEmpty)
}

@Test func parseNameIsCleaned() throws {
    let long = try PhotoPalette.parse(envelope(["structured_output": structured(name: "a very  long name indeed")]))
    #expect(long.name == "A VERY LONG NAME")
    let empty = try PhotoPalette.parse(envelope(["structured_output": structured(name: "!!")]))
    #expect(empty.name == "PHOTO")
}

@Test func parseReportsClaudeError() {
    let error = parseError(envelope(["is_error": true, "result": "Credit balance is too low"]))
    #expect(error == .claudeError("Credit balance is too low"))
    #expect(error?.description.contains("Credit balance") == true)
    let long = PhotoPaletteError.claudeError(String(repeating: "x", count: 500)).description
    #expect(long.count < 260)
}

@Test func parseRejectsBadShapes() {
    #expect(parseError(Data("not json".utf8)) == .notJSON)
    #expect(parseError(envelope(["result": "Sorry, I can't."])) == .missingStructuredOutput)
    var noDark = structured()
    noDark["dark"] = nil
    #expect(parseError(envelope(["structured_output": noDark])) == .badField("dark"))
    var light = tokens(PalettePreset.paper.palette)
    light["mute"] = nil
    #expect(parseError(envelope(["structured_output": structured(light: light)])) == .badField("light.mute"))
}

@Test func parseRejectsBadHex() {
    var light = tokens(PalettePreset.paper.palette)
    light["accent"] = "#12345"
    #expect(parseError(envelope(["structured_output": structured(light: light)]))
            == .badHex(field: "light.accent", value: "#12345"))
    var dark = tokens(PalettePreset.dark.palette)
    dark["chromatic"] = Array(repeating: "#FF0000", count: 11) + ["red"]
    #expect(parseError(envelope(["structured_output": structured(dark: dark)]))
            == .badHex(field: "dark.chromatic[11]", value: "red"))
}

@Test func parseRejectsElevenChromatics() {
    var dark = tokens(PalettePreset.dark.palette)
    dark["chromatic"] = Array(PalettePreset.dark.palette.chromatic.map(\.hex).prefix(11))
    let error = parseError(envelope(["structured_output": structured(dark: dark)]))
    #expect(error == .chromaticCount(field: "dark.chromatic", count: 11))
}

@Test func parseFallsBackToResultString() throws {
    let text = String(decoding: try JSONSerialization.data(withJSONObject: structured()), as: UTF8.self)
    let s = try PhotoPalette.parse(envelope(["result": text]))
    #expect(s.light == PalettePreset.paper.palette)
}

@Test func readableLeavesGoodPalettesAlone() {
    for (preset, dark) in [(PalettePreset.paper, false), (.sepia, false), (.dark, true)] {
        let (fixed, fixes) = PhotoPalette.readable(preset.palette, dark: dark)
        #expect(fixed == preset.palette, "\(preset)")
        #expect(fixes.isEmpty, "\(preset): \(fixes)")
    }
}

@Test func readableFixesIvoryLowHues() {
    let ivory = PalettePreset.ivory.palette
    let (fixed, fixes) = PhotoPalette.readable(ivory, dark: false)
    #expect(passes(fixed, dark: false))
    #expect(fixed.paper == ivory.paper && fixed.ink == ivory.ink)
    #expect(fixes.contains { $0.hasPrefix("Bright Green darkened: 4.") })
    #expect(fixes.allSatisfy { $0.contains("→") })
}

@Test func readableRaisesGreyInk() {
    var p = PalettePreset.paper.palette
    p.paper = RGB(0xB0B0B0)
    p.ink = RGB(0x707070)
    let (fixed, fixes) = PhotoPalette.readable(p, dark: false)
    #expect(RGB.contrast(fixed.ink, fixed.paper) >= 7)
    #expect(passes(fixed, dark: false))
    #expect(fixes.first?.hasPrefix("Text darkened: ") == true)
}

@Test func readableSwapsInvertedDirection() {
    let dark = PalettePreset.dark.palette
    let (fixed, fixes) = PhotoPalette.readable(dark, dark: false)
    #expect(fixed.paper == dark.ink && fixed.ink == dark.paper)
    #expect(fixes.first?.hasPrefix("Paper and text swapped") == true)
    #expect(passes(fixed, dark: false))
}

@Test func readableTerminatesOnFlatGrey() {
    var p = PalettePreset.paper.palette
    p = Palette(paper: RGB(0x808080), ink: RGB(0x808080), mute: RGB(0x808080), border: RGB(0x808080),
                accent: RGB(0x808080), message: RGB(0x808080), chromatic: Array(repeating: RGB(0x808080), count: 12))
    for dark in [false, true] {
        let (fixed, _) = PhotoPalette.readable(p, dark: dark)
        #expect(passes(fixed, dark: dark))
    }
}

@Test func namedPalettesRoundTrip() {
    let list = [NamedPalette(name: "HARBOUR", palette: PalettePreset.sepia.palette),
                NamedPalette(name: "NIGHT", palette: PalettePreset.dark.palette)]
    #expect(NamedPalette.decodeList(NamedPalette.encodeList(list)) == list)
    #expect(NamedPalette.decodeList(NamedPalette.encodeList([])) == [])
    #expect(NamedPalette.decodeList(Data("garbage".utf8)) == [])
    #expect(NamedPalette.decodeList(Data("[{\"name\":\"X\"}]".utf8)) == [])
}
