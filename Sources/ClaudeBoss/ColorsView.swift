import AppKit
import SwiftUI
import BossCore

/// THEME sheet: presets, a picker per core token, the 12 ANSI hues, and reset.
/// Every edit writes ThemeStore.palette, so the whole app and every terminal follow live.
struct ColorsSheet: View {
    let theme: ThemeStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Header(title: "THEME", trailing: String(localized: "CHANGES APPLY LIVE"))
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    presets
                    PhotoPaletteSection(model: PhotoPaletteModel.shared)
                    Toggle(isOn: Binding(get: { theme.mascot }, set: { theme.mascot = $0 })) {
                        Text("IDLE MASCOT IN EMPTY MATRIX SLOTS").font(Theme.mono(11, .heavy)).tracking(1)
                    }.toggleStyle(.switch).controlSize(.mini).tint(Theme.ink)
                    HStack(spacing: 8) {
                        Text("READING FONT").font(Theme.mono(11, .heavy)).tracking(1)
                        Picker("", selection: Binding(get: { theme.readingFont }, set: { theme.readingFont = $0 })) {
                            Text("Off (mono)").tag("")
                            ForEach(Theme.readingFonts, id: \.self) { Text(verbatim: $0).tag($0) }
                        }.labelsHidden().fixedSize()
                        Text("questions, answers and documents").font(Theme.mono(10)).foregroundStyle(Theme.mute)
                    }
                    HStack(spacing: 8) {
                        Text("MONO FONT").font(Theme.mono(11, .heavy)).tracking(1)
                        Picker("", selection: Binding(get: { theme.monoFont }, set: { theme.monoFont = $0 })) {
                            Text("SF Mono (default)").tag("")
                            ForEach(Theme.monoFamilies, id: \.self) { Text(verbatim: $0).tag($0) }
                        }.labelsHidden().fixedSize()
                    }
                    tokens
                    hues
                }
                .padding(14)
                .themedScroller()
            }
            Rectangle().fill(Theme.border).frame(height: Theme.line)
            HStack(spacing: 8) {
                BlockButton(title: "RESET TO DEFAULT") { theme.palette = .standard }.frame(width: 150)
                Spacer()
                BlockButton(title: "DONE", filled: true) { PhotoPaletteModel.shared.keep(); theme.sheetOpen = false }.frame(width: 90)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(10)
        }
        .frame(width: 560, height: 680)
        .background(Theme.paper)
        .foregroundStyle(Theme.ink)
    }

    private var presets: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("PRESETS").font(Theme.mono(11, .heavy)).tracking(2)
            // Light presets on the first row, dark ones on the second.
            ForEach([false, true], id: \.self) { dark in
                HStack(spacing: 6) {
                    ForEach(PalettePreset.allCases.filter { $0.isDark == dark }, id: \.self) { preset in
                        BlockButton(title: LocalizedStringKey(preset.title), filled: theme.palette == preset.palette) {
                            theme.palette = preset.palette
                        }
                    }
                }
            }
            if !theme.custom.isEmpty {
                // Saved from pictures; right-click to delete.
                HStack(spacing: 6) {
                    ForEach(theme.custom, id: \.name) { preset in
                        BlockButton(verbatim: preset.name, filled: theme.palette == preset.palette) {
                            theme.palette = preset.palette
                        }
                        .contextMenu { Button("Delete preset") { theme.custom.removeAll { $0.name == preset.name } } }
                    }
                }
            }
        }
    }

    private var tokens: some View {
        let p = theme.palette
        return VStack(alignment: .leading, spacing: 6) {
            Text("COLORS").font(Theme.mono(11, .heavy)).tracking(2)
            row("Background", \.paper, note: nil)
            row("Text", \.ink, note: ratio(p.ink, on: p.paper))
            row("Muted text", \.mute, note: ratio(p.mute, on: p.paper))
            row("Borders", \.border, note: nil)
            row("Accent (needs you)", \.accent, note: nil)
            row("Message box", \.message, note: ratio(p.ink, on: p.message), prefix: String(localized: "text on it "))
        }
    }

    /// The 12 ANSI hues Claude Code uses for diffs, spinners, links and tool output.
    private var hues: some View {
        let names = ["red", "green", "yellow", "blue", "magenta", "cyan"]
        return VStack(alignment: .leading, spacing: 6) {
            Text("TERMINAL HUES  (NORMAL · BRIGHT)").font(Theme.mono(11, .heavy)).tracking(2)
            ForEach(0..<6, id: \.self) { i in
                HStack(spacing: 10) {
                    Text(names[i]).font(Theme.mono(11)).frame(width: 140, alignment: .leading)
                    picker(hue(i))
                    picker(hue(i + 6))
                    Text(ratioText(RGB.contrast(theme.palette.chromatic[i], theme.palette.paper)))
                        .font(Theme.mono(11)).foregroundStyle(Theme.mute)
                    Spacer()
                }
            }
            Text("Terminals raise any text below 7:1 to 7:1 when drawing, so hues stay readable.")
                .font(Theme.mono(10)).foregroundStyle(Theme.mute)
        }
    }

    private func row(_ label: LocalizedStringKey, _ key: WritableKeyPath<Palette, RGB>, note: Double?,
                     prefix: String = "") -> some View {
        HStack(spacing: 10) {
            Text(label).font(Theme.mono(11)).frame(width: 140, alignment: .leading)
            picker(Binding(get: { theme.palette[keyPath: key] }, set: { theme.palette[keyPath: key] = $0 }))
            Text(theme.palette[keyPath: key].hex).font(Theme.mono(11)).frame(width: 64, alignment: .leading)
            if let note {
                // 7:1 is WCAG AAA, the floor DECISIONS #2 chose for every text color here.
                let low = note < 7
                Text(prefix + ratioText(note) + (low ? String(localized: "  BELOW 7:1") : ""))
                    .font(Theme.mono(11, low ? .heavy : .regular))
                    .foregroundStyle(low ? Theme.accent : Theme.mute)
            }
            Spacer()
        }
    }

    private func ratio(_ text: RGB, on bg: RGB) -> Double { RGB.contrast(text, bg) }

    /// "7.2:1", with the locale's decimal separator.
    private func ratioText(_ r: Double) -> String { r.formatted(.number.precision(.fractionLength(1))) + ":1" }

    private func hue(_ i: Int) -> Binding<RGB> {
        precondition((0..<12).contains(i))
        return Binding(get: { theme.palette.chromatic[i] }, set: { theme.palette.chromatic[i] = $0 })
    }

    /// Native ColorPicker, bridged to RGB. A color that cannot be expressed in sRGB
    /// (a pattern, say) is ignored: keeping the old value beats guessing one.
    private func picker(_ value: Binding<RGB>) -> some View {
        ColorPicker("", selection: Binding(
            get: { Theme.color(value.wrappedValue) },
            set: { picked in
                guard let rgb = Self.rgb(picked) else { return }
                value.wrappedValue = rgb
            }
        ), supportsOpacity: false)
        .labelsHidden().frame(width: 44)
    }

    static func rgb(_ color: SwiftUI.Color) -> RGB? {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        func byte(_ v: CGFloat) -> UInt8 { UInt8((min(max(v, 0), 1) * 255).rounded()) }
        let rgb = RGB(r: byte(c.redComponent), g: byte(c.greenComponent), b: byte(c.blueComponent))
        assert(rgb.hex.count == 7)
        return rgb
    }
}

/// Title bar button next to TEXT -/+.
struct ColorsButton: View {
    let theme: ThemeStore

    var body: some View {
        Button { theme.sheetOpen = true } label: {
            Text("THEME").font(Theme.mono(11, .heavy)).padding(.horizontal, 4).frame(height: 16)
                .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: 2))
        }
        .buttonStyle(.plain).help("Presets and custom colors for the app and terminals")
        .padding(.trailing, 8)
    }
}
