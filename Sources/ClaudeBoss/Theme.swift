import AppKit
import SwiftUI
import SwiftTerm
import BossCore

/// The one source of truth for colors. Views read `Theme.*`, which reads `palette`
/// here; @Observable makes every view that drew a color redraw when it changes.
@MainActor @Observable
final class ThemeStore {
    static let shared = ThemeStore()
    static let key = "palette"

    /// Stored values are untrusted (an older build, a hand edit): garbage falls back to Ivory.
    var palette: Palette = UserDefaults.standard.data(forKey: ThemeStore.key).flatMap(Palette.decode)
        ?? (appEdition.isHome ? PalettePreset.paper.palette : .standard) {
        didSet {
            guard palette != oldValue else { return }
            UserDefaults.standard.set(palette.encoded(), forKey: ThemeStore.key)
            onChange?()
        }
    }
    var sheetOpen = false
    /// Presets the user saved from a picture suggestion. Same name replaces.
    var custom: [NamedPalette] = UserDefaults.standard.data(forKey: "customPalettes").map(NamedPalette.decodeList) ?? [] {
        didSet { UserDefaults.standard.set(NamedPalette.encodeList(custom), forKey: "customPalettes") }
    }
    func savePreset(_ preset: NamedPalette) {
        custom.removeAll { $0.name == preset.name }
        custom.append(preset)
    }
    /// Idle mascot scenes in empty matrix slots. On unless switched off in COLORS.
    var mascot: Bool = UserDefaults.standard.object(forKey: "mascot") as? Bool ?? true {
        didSet { UserDefaults.standard.set(mascot, forKey: "mascot") }
    }
    /// READING FONT in THEME, for prose (Q&A, READ, document sheets): "" = off (SF Mono, the
    /// default), or one of Theme.readingFonts. Anything else stored loads as off.
    var readingFont: String = {
        let f = UserDefaults.standard.string(forKey: "readingFont") ?? ""
        return Theme.readingFonts.contains(f) ? f : ""
    }() {
        didSet { UserDefaults.standard.set(readingFont, forKey: "readingFont") }
    }
    /// MONO FONT in THEME: a fixed-pitch family for chrome and terminals; "" = SF Mono.
    /// A saved family that is no longer installed loads as SF Mono (the pref is kept, so
    /// reinstalling it brings it back). ponytail: checked at launch only, not if removed mid-run.
    var monoFont: String = {
        let f = UserDefaults.standard.string(forKey: "monoFont") ?? ""
        return Theme.monoFamilies.contains(f) ? f : ""
    }() {
        didSet {
            guard monoFont != oldValue else { return }
            UserDefaults.standard.set(monoFont, forKey: "monoFont")
            onChange?()
        }
    }
    /// Store restyles every live terminal here: terminals are AppKit views, not observers.
    @ObservationIgnored var onChange: (() -> Void)?
}

/// Every color comes from ThemeStore.palette. Red-ish `accent` only ever means "needs you".
@MainActor
enum Theme {
    private static var p: Palette { ThemeStore.shared.palette }
    static func ns(_ c: RGB) -> NSColor {
        NSColor(srgbRed: CGFloat(c.r) / 255, green: CGFloat(c.g) / 255, blue: CGFloat(c.b) / 255, alpha: 1)
    }
    static func color(_ c: RGB) -> SwiftUI.Color { SwiftUI.Color(nsColor: ns(c)) }

    static var paper: SwiftUI.Color { color(p.paper) }
    static var ink: SwiftUI.Color { color(p.ink) }
    static var mute: SwiftUI.Color { color(p.mute) }
    static var border: SwiftUI.Color { color(p.border) }
    static var accent: SwiftUI.Color { color(p.accent) }
    /// The palette's ANSI green: the UPDATE dot.
    static var green: SwiftUI.Color { color(p.chromatic[1]) }
    /// Solid fills for an "active" top-bar button, darkened so white text reads at 4.5:1.
    static var activeGreen: SwiftUI.Color { color(p.chromatic[1].fillForWhiteText()) }
    static var activeRed: SwiftUI.Color { color(p.accent.fillForWhiteText()) }
    /// Hazard yellow: only ever means "APPROVE ALL is on". Always carries `warnInk` text.
    // ponytail: fixed per light/dark, not a Palette field; add one if a palette needs its own.
    static var warn: SwiftUI.Color { color(RGB(p.isDark ? 0xE8B930 : 0xF2C230)) }
    static var warnInk: SwiftUI.Color { color(RGB(0x141413)) }
    /// The one border weight: between grid cells, columns, headers and footers.
    static let line: CGFloat = 2
    /// Row separators inside lists, deliberately quieter than a border.
    static var rule: SwiftUI.Color { border.opacity(0.2) }

    /// For fixed widths that hold text (number and label columns), so they grow with it.
    static var uiScale: CGFloat { CGFloat(TerminalFontSize.uiScale(BossApp.store.fontSize)) }

    /// Every chrome font. Scales with the TEXT setting (Store.fontSize, observed, so views
    /// redraw when it steps); only views call this, never Store's init.
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let scaled = (size * uiScale * 2).rounded() / 2
        let family = ThemeStore.shared.monoFont
        return family.isEmpty ? .system(size: scaled, weight: weight, design: .monospaced)
            : .custom(family, size: scaled).weight(weight)
    }

    /// READING FONT choices besides off. IBM Plex Sans is bundled (Resources/Fonts).
    static let readingFonts = ["SF Pro", "IBM Plex Sans"]

    /// Text people read (questions, answers, documents). The mono font unless THEME's READING FONT
    /// is set; then that font one point larger, since proportional text at the same size reads small.
    static func prose(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let family = ThemeStore.shared.readingFont
        guard !family.isEmpty else { return mono(size, weight) }
        let scaled = ((size + 1) * uiScale * 2).rounded() / 2
        return family == "SF Pro" ? .system(size: scaled, weight: weight) : .custom(family, size: scaled).weight(weight)
    }

    /// The fonts in Resources/Fonts (JetBrains Mono, IBM Plex Mono and Sans), for this process only.
    /// A debug build run from .build has no bundle Resources, so it simply lists none of them.
    private static func registerBundledFonts() {
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("Fonts"),
              let urls = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        else { return }
        let ttf = urls.filter { $0.pathExtension == "ttf" }
        CTFontManagerRegisterFontURLs(ttf as CFArray, .process, true) { errors, _ in
            for e in errors as? [CFError] ?? [] { Log.error("font not registered: \(e)") }
            return true
        }
    }

    /// Installed fixed-pitch families for the MONO FONT picker (SF Mono itself is the "" default).
    /// Registers the bundled fonts first: ThemeStore reads this list before any font is drawn.
    static let monoFamilies: [String] = { registerBundledFonts(); return NSFontManager.shared.availableFontFamilies }().filter { family in
        guard !family.hasPrefix("."), let name = NSFontManager.shared.availableMembers(ofFontFamily: family)?.first?.first as? String
        else { return false }
        return NSFont(name: name, size: 12)?.isFixedPitch == true
    }

    static let terminalFontSizeKey = "terminalFontSize"

    /// Medium, not regular: regular strokes at 12pt look washed out on ivory.
    /// Sizes come from Store.applyFonts (N for manager and focused tile, N-1 for small tiles).
    static func terminalFont(_ size: Int) -> NSFont {
        precondition(TerminalFontSize.range.contains(size))
        let family = ThemeStore.shared.monoFont
        // NSFontManager weight 6 is medium, like the SF Mono default; falls back when the family has none.
        let font = (family.isEmpty ? nil : NSFontManager.shared.font(withFamily: family, traits: [], weight: 6, size: CGFloat(size)))
            ?? NSFont.monospacedSystemFont(ofSize: CGFloat(size), weight: .medium)
        assert(font.pointSize == CGFloat(size))
        return font
    }

    /// Terminals take the palette like the rest of the app. Claude Code runs with its
    /// "light-ansi" theme (see sessionSettingsJSON), so every color it draws, the
    /// user-message box included, is one of these 16 slots. Re-run on every change.
    static func style(_ t: TerminalView) {
        let pal = p
        precondition(pal.ansi.count == 16)
        t.nativeBackgroundColor = ns(pal.paper)
        t.nativeForegroundColor = ns(pal.ink)
        t.caretColor = ns(pal.ink)
        // Programs other than Claude Code (and its faint/dim text) can still emit colors
        // that vanish on the background. SwiftTerm's floor darkens or lightens any glyph
        // below 7:1 (WCAG AAA) at draw time, whatever its source. Cheap: SwiftTerm adjusts once
        // per distinct style and caches it until fonts, colors or this ratio change, so heavy
        // output costs a dictionary lookup per run, not contrast math per glyph.
        t.minimumContrastRatio = 7
        t.selectedTextBackgroundColor = ns(pal.selection)
        t.installColors(pal.ansi.map { c in
            // SwiftTerm colors are 16-bit per channel: scale 0-255 by 257.
            SwiftTerm.Color(red: UInt16(c.r) * 257, green: UInt16(c.g) * 257, blue: UInt16(c.b) * 257)
        })
        // No font here: Store.applyFonts sets it when the session joins manager/teams.
        t.optionAsMetaKey = true
        assert(t.nativeBackgroundColor == ns(pal.paper))
    }
}

/// Thick black box: the one brutalist primitive everything is built from.
struct Boxed: ViewModifier {
    /// nil = the palette's border, resolved at draw time so it follows palette changes.
    var color: SwiftUI.Color?
    func body(content: Content) -> some View {
        content.overlay(Rectangle().strokeBorder(color ?? Theme.border, lineWidth: Theme.line))
    }
}

extension View {
    func boxed(_ color: SwiftUI.Color? = nil) -> some View { modifier(Boxed(color: color)) }
}

/// Flat square button: inverted when `filled`.
struct BlockButton: View {
    let title: Text
    var filled = false
    /// nil = the palette's ink, resolved at draw time.
    var tint: SwiftUI.Color?
    /// Lines before the title shrinks, then cuts ("…"); nil: wraps freely (AskUserQuestion options, in a scroll view).
    var lines: Int? = 1
    let action: () -> Void

    /// `title` is looked up in Localizable.strings; `verbatim` is shown as is (names, paths).
    init(title: LocalizedStringKey, filled: Bool = false, tint: SwiftUI.Color? = nil, action: @escaping () -> Void) {
        self.init(text: Text(title), filled: filled, tint: tint, action: action)
    }

    init(verbatim: String, filled: Bool = false, tint: SwiftUI.Color? = nil, lines: Int? = 1, action: @escaping () -> Void) {
        self.init(text: Text(verbatim: verbatim), filled: filled, tint: tint, action: action)
        self.lines = lines
    }

    private init(text: Text, filled: Bool, tint: SwiftUI.Color?, action: @escaping () -> Void) {
        title = text; self.filled = filled; self.tint = tint; self.action = action
    }

    var body: some View {
        let color = tint ?? Theme.ink
        Button(action: action) {
            title
                .font(Theme.mono(10, .heavy))
                .lineLimit(lines).minimumScaleFactor(0.7)
                .padding(.horizontal, 4).padding(.vertical, 3)
                .frame(maxWidth: .infinity)
                .foregroundStyle(filled ? Theme.paper : color)
                .background(filled ? color : Theme.paper)
                .overlay(Rectangle().strokeBorder(color, lineWidth: 2))
        }
        .buttonStyle(.plain)
    }
}

/// The app's checkbox, used instead of the blue system one: a square ink border, filled with ink
/// and a paper check when on. A plain Button underneath, so a label click, Space with keyboard
/// navigation and VoiceOver ("checkbox, on") all work; it follows the palette, dark included.
struct BoxToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { BoxToggle(config: configuration) }
}

private struct BoxToggle: View {
    let config: ToggleStyleConfiguration
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button { config.isOn.toggle() } label: {
            HStack(alignment: .top, spacing: 8) {
                ZStack {
                    Rectangle().fill(config.isOn ? Theme.ink : Theme.paper)
                    if config.isOn {
                        Image(systemName: "checkmark").font(.system(size: 9, weight: .black)).foregroundStyle(Theme.paper)
                    }
                }
                .frame(width: 14, height: 14)
                .overlay(Rectangle().strokeBorder(Theme.ink, lineWidth: Theme.line))
                .padding(.top, 1)
                config.label.foregroundStyle(Theme.ink)
            }
            .padding(3)
            // Focus ring: our own, square and in ink, so it reads on every palette.
            .overlay(Rectangle().strokeBorder(Theme.ink, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2])).opacity(focused ? 1 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($focused)
        .focusEffectDisabled()
        .opacity(enabled ? 1 : 0.5)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(config.isOn ? "on" : "off")
    }
}

/// Top-bar button look: an outline button, or, while `active`, a solid `fill` with white text
/// and an ink frame (the palette's border; black in the light presets). RELAUNCH uses green,
/// AWAKE (while holding) red. The fill comes from Theme.active*, already 4.5:1 for white.
struct TopBarLabel: ViewModifier {
    var active: Bool
    var fill: SwiftUI.Color
    func body(content: Content) -> some View {
        content
            .font(Theme.mono(11, .heavy)).padding(.horizontal, 4).frame(height: 16)
            .foregroundStyle(active ? SwiftUI.Color.white : Theme.ink)
            // A shape, not `.background(Color)`: a color background ignores safe areas and bled past the frame
            // into the title bar. Inset by half the line so the fill ends under the border, never outside it.
            .background(Rectangle().fill(active ? fill : SwiftUI.Color.clear).padding(Theme.line / 2))
            .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: Theme.line))
    }
}

extension View {
    func topBarLabel(active: Bool, fill: SwiftUI.Color) -> some View {
        modifier(TopBarLabel(active: active, fill: fill))
    }
}
