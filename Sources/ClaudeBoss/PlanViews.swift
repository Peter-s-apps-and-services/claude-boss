import SwiftUI
import BossCore

/// A5 (the user's pick, Q306): the done/total count in a chip that fills left to right.
/// Ink bars: outline chip with a green fill. Red and yellow bars (R4, round 3): an ink chip that fills
/// with paper, the text flipping paper to ink at the fill edge, so no colour competes with the alarm.
struct PlanChip: View {
    let plan: PlanProgress
    let fg: SwiftUI.Color
    let alarm: Bool
    /// 5x3 tiles: thinner border and padding, so the name keeps more room.
    var compact = false
    /// Where the fill ended before scope grew (done/total), drawn as a tick while +N shows.
    var ghost: Double? = nil

    // ponytail: fixed Ivory colours from the mockups; tune per palette if another palette needs it.
    private static let ink = hex(0x141413), paper = hex(0xF1EAD8), green = hex(0x7DC47A).opacity(0.6)

    var body: some View {
        let empty = alarm ? Self.paper : fg
        let full = alarm ? Self.ink : fg
        label(empty)
            .background(alarm ? Self.ink : .clear)
            .overlay(alignment: .leading) {
                GeometryReader { g in
                    let w = g.size.width * CGFloat(plan.done) / CGFloat(max(plan.total, 1))
                    ZStack(alignment: .leading) {
                        (alarm ? Self.paper : Self.green).frame(width: w)
                        if alarm { label(full).mask(alignment: .leading) { Rectangle().frame(width: w) } }
                    }
                }
            }
            .overlay { if !alarm { label(fg) } }   // text above the green fill
            .overlay(alignment: .leading) {
                if let ghost {
                    // Contrasts with what is under it: paper on an alarm chip's ink, ink once its paper fill passes; the bar's text colour on ink chips.
                    let under = ghost < Double(plan.done) / Double(max(plan.total, 1))
                    let stroke: CGFloat = compact ? 1 : 1.5
                    // A ruler tick through the top and bottom edges: it pokes `out` past the chip, so it reads as a mark
                    // rather than a notch in the border (the user: too small on ink chips), and reaches only 1pt past the
                    // border inside, so it never crosses the digits; kept inside the border at 0 or 1.
                    // Alarm chips keep it inside (paper on ink already contrasts): the needs-you frame covers the top poke.
                    let out: CGFloat = alarm ? 0 : compact ? 2 : 3
                    GeometryReader { g in
                        let tick = Rectangle().fill(alarm ? (under ? Self.ink : Self.paper) : fg).frame(width: 2, height: out + stroke + 1)
                        VStack(spacing: 0) { tick; Spacer(minLength: 0); tick }
                            .frame(height: g.size.height + 2 * out)
                            .offset(x: min(max(g.size.width * ghost - 1, stroke), g.size.width - stroke - 2), y: -out)
                    }
                }
            }
            .overlay(Rectangle().strokeBorder(alarm ? Self.ink : fg, lineWidth: compact ? 1 : 1.5))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Plan \(plan.done) of \(plan.total) done")
    }

    private func label(_ color: SwiftUI.Color) -> some View {
        Text(plan.count).font(Theme.mono(10, .heavy)).lineLimit(1).fixedSize()
            .foregroundStyle(color).padding(.horizontal, compact ? 2 : 4).padding(.vertical, 1)
    }

    private static func hex(_ v: Int) -> SwiftUI.Color {
        SwiftUI.Color(red: Double(v >> 16 & 0xFF) / 255, green: Double(v >> 8 & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

/// The checklist shown on hover (popover) and as the expanded tile's right rail.
struct PlanChecklist: View {
    let plan: PlanProgress
    let history: PlanHistory?
    let footer: String?
    var rail = false
    let doneOpen: Binding<Bool>

    var body: some View {
        let current = plan.items.firstIndex { !$0.done }
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("PLAN \(plan.count)").font(Theme.mono(rail ? 12 : 11, .heavy))
                Spacer()
                Text("\(plan.done * 100 / max(plan.total, 1))%").font(Theme.mono(11, .heavy))
            }
            // Remaining steps first, done ones folded into a count (the user 2026-11-13: a wall of crossed-out text).
            let open = plan.items.indices.filter { !plan.items[$0].done }, done = plan.items.indices.filter { plan.items[$0].done }
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(open, id: \.self) { i in row(plan.items[i], current: i == current) }
                    if !done.isEmpty {
                        // A whole-row button: a DisclosureGroup only toggles from its small chevron.
                        Button { doneOpen.wrappedValue.toggle() } label: {
                            Text("\(doneOpen.wrappedValue ? "▾" : "▸") ✓ \(done.count) done").font(Theme.mono(rail ? 12 : 11, .heavy))
                                .foregroundStyle(Theme.mute).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain).padding(.top, rail ? 2 : 0).frame(height: rail ? nil : Self.rowHeight + 2, alignment: .bottom)
                        if doneOpen.wrappedValue { ForEach(done, id: \.self) { i in row(plan.items[i], current: false) } }
                    }
                }
            }
            // A legacy (always-shown) scroll bar would narrow rows below the measured width.
            .scrollIndicators(rail ? .automatic : .never)
            // The popover gets its height up front: NSPopover took seconds to follow a ScrollView's
            // ideal size, leaving blank space or hiding rows after "N done" was folded or unfolded.
            .frame(maxHeight: rail ? .infinity : 260 * Theme.uiScale)
            .frame(height: rail ? nil : min(260 * Theme.uiScale, (open + (doneOpen.wrappedValue ? done : [])).reduce(0) { $0 + height(plan.items[$1], current: $1 == current) + 1 }
                                                 + (done.isEmpty ? 0 : Self.rowHeight + 2)))
            if let footer {
                Rectangle().fill(Theme.ink).frame(height: Theme.line)
                Text(growthNote + footer).font(Theme.mono(10)).foregroundStyle(Theme.mute)
                    .lineLimit(4).fixedSize(horizontal: false, vertical: true)   // the whole path, wrapped
            }
        }
        .padding(.horizontal, rail ? 12 : 10).padding(.vertical, rail ? 10 : 8)
        .frame(width: rail ? nil : 290)
        .background(Theme.paper)
        .overlay { if !rail { Rectangle().strokeBorder(Theme.ink, lineWidth: Theme.line) } }   // apart from the tile under it
    }

    /// "+3 added 14:02 · " while the latest growth shows.
    private var growthNote: String {
        guard let g = history?.growth else { return "" }
        return "+\(g.added) added \(g.at.formatted(date: .omitted, time: .shortened)) · "
    }

    /// Up to maxLines per step in the popover (full text on hover); the rail has room, so it wraps fully.
    private func row(_ item: PlanProgress.Item, current cur: Bool) -> some View {
        let fg = cur && rail ? Theme.paper : item.done ? Theme.mute : Theme.ink
        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text((item.done ? "[x] " : "[ ] ") + item.text)
                .font(Theme.mono(rail ? 12 : 11, cur ? .heavy : .regular))
                .lineLimit(rail ? nil : Self.maxLines).truncationMode(.tail)
            // Added after the plan started: a boxed "new" tag that never truncates away.
            if history?.isNew(item.text) == true {
                Text("new").font(Theme.mono(9, .heavy)).padding(.horizontal, 2)
                    .overlay(Rectangle().strokeBorder(fg, lineWidth: 1)).fixedSize()
            }
        }
            .foregroundStyle(fg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cur ? (rail ? Theme.ink : Theme.border.opacity(0.15)) : .clear)
            .frame(height: rail ? nil : height(item, current: cur))
            .help(item.text)
    }

    /// One popover row line (11pt mono, scaled with TEXT); rows are fixed to their measured height so the list's height is known.
    private static var rowHeight: CGFloat { (15 * Theme.uiScale).rounded(.up) }
    private static let maxLines = 3

    /// A popover row's height: rowHeight plus one font line per extra wrapped line (up to maxLines), measured in
    /// the font and at the text width the row renders at (popover 290 - padding 20, less the "new" tag and spacing).
    private func height(_ item: PlanProgress.Item, current cur: Bool) -> CGFloat {
        let font = Self.nsMono(11, heavy: cur)
        var width: CGFloat = 268   // 270, less 2pt so text at the edge measures as wrapping, as SwiftUI wraps it
        if history?.isNew(item.text) == true {
            width -= 4 + 4 + ("new" as NSString).size(withAttributes: [.font: Self.nsMono(9, heavy: true)]).width
        }
        let line = NSLayoutManager().defaultLineHeight(for: font)
        let h = ((item.done ? "[x] " : "[ ] ") + item.text as NSString).boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin], attributes: [.font: font]).height
        let lines = min(Self.maxLines, max(1, Int((h / line).rounded())))
        // SwiftUI spaces lines ~1pt wider than NSLayoutManager's line height (SF Mono 11: 14 vs 13).
        return Self.rowHeight + CGFloat(lines - 1) * (line.rounded(.up) + 1)
    }

    /// The NSFont Theme.mono renders (same TEXT scaling and family), for measuring.
    private static func nsMono(_ size: CGFloat, heavy: Bool) -> NSFont {
        let scaled = (size * Theme.uiScale * 2).rounded() / 2
        let family = ThemeStore.shared.monoFont
        return (family.isEmpty ? nil : NSFontManager.shared.font(withFamily: family, traits: [], weight: heavy ? 11 : 5, size: scaled))
            ?? .monospacedSystemFont(ofSize: scaled, weight: heavy ? .heavy : .regular)
    }
}
