import SwiftUI
import BossCore

/// Read-only Markdown for the LOG and RULES sheets. Blocks come from BossCore's
/// parseMarkdown; inline syntax goes through AttributedString(markdown:).
/// ponytail: re-parses on every redraw. The files are a few KB; cache the blocks if a
/// sheet ever shows something large enough to stutter.
struct MarkdownView: View {
    let text: String
    /// Error text (a missing note) is drawn in accent, like the rest of the app's alerts.
    var color: SwiftUI.Color = Theme.ink

    /// Past ~90 monospaced characters a line is hard to track back to its start.
    nonisolated static let readableWidth: CGFloat = 760

    var body: some View {
        let blocks = parseMarkdown(text)
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { i, block in
                view(block).padding(.top, topGap(block, first: i == 0))
            }
        }
        .foregroundStyle(color)
        // Links in the text color (underlined in inline()): the app has no link color, and
        // accent is reserved for "needs you".
        .tint(color)
        .textSelection(.enabled)
        .frame(maxWidth: Self.readableWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Headings get air above them so sections read as sections; nothing else does.
    private func topGap(_ block: MarkdownBlock, first: Bool) -> CGFloat {
        guard !first else { return 0 }
        guard case .heading(let level, _) = block else { return 0 }
        return level <= 2 ? 12 : 6
    }

    @ViewBuilder private func view(_ block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let t):
            Text(Self.inline(t)).font(Self.headingFont(level)).fixedSize(horizontal: false, vertical: true)
        case .paragraph(let t):
            Text(Self.inline(t)).font(Theme.prose(12)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        case .listItem(let depth, let marker, let t):
            ListItemRow(depth: depth, marker: marker, text: t, color: color)
        case .code(_, let t):
            // Wrapped, not a horizontal scroller: a scroller nested in the sheet's vertical one
            // eats trackpad gestures, and log code is short lines anyway.
            Text(t).font(Theme.mono(11)).lineSpacing(2).padding(8)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.rule.opacity(0.5))
                .overlay(Rectangle().strokeBorder(Theme.rule, lineWidth: 1))
        case .quote(let t):
            HStack(alignment: .top, spacing: 8) {
                Rectangle().fill(Theme.mute).frame(width: 3)
                Text(Self.inline(t)).font(Theme.prose(12)).foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .rule:
            Rectangle().fill(Theme.rule).frame(height: 1).padding(.vertical, 4)
        case .table(let header, let alignments, let rows):
            TableBlock(header: header, alignments: alignments, rows: rows)
        }
    }

    static func headingFont(_ level: Int) -> Font {
        precondition((1...6).contains(level))
        switch level {
        case 1: return Theme.mono(18, .heavy)
        case 2: return Theme.mono(15, .heavy)
        case 3: return Theme.mono(13, .bold)
        default: return Theme.mono(12, .bold)
        }
    }

    /// Bold, italic, strikethrough, code spans and links. Wiki links become plain text first,
    /// since `[[x]]` is not Markdown and would otherwise show its brackets.
    static func inline(_ s: String) -> AttributedString {
        let plain = plainWikiLinks(s)
        let opts = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        // Unparseable Markdown falls back to the raw text: never hide the log behind a parse error.
        var out = (try? AttributedString(markdown: plain, options: opts)) ?? AttributedString(plain)
        let codeRanges = out.runs.filter { $0.inlinePresentationIntent?.contains(.code) == true }.map(\.range)
        // Everything is already monospaced, so a code span needs a tint to stand out.
        for r in codeRanges {
            out[r].backgroundColor = Theme.rule
            // Code stays mono when the reading font is SF Pro.
            if !ThemeStore.shared.readingFont.isEmpty { out[r].font = Theme.mono(12) }
        }
        let linkRanges = out.runs.filter { $0.link != nil }.map(\.range)
        for r in linkRanges { out[r].underlineStyle = .single }
        assert(plain.isEmpty || !out.characters.isEmpty)
        return out
    }
}

/// One list item, indented by depth, with its marker in a fixed-width gutter so wrapped
/// lines align under the text, not under the bullet.
private struct ListItemRow: View {
    let depth: Int
    let marker: ListMarker
    let text: String
    let color: SwiftUI.Color

    var body: some View {
        // Depth is clamped for drawing, not trusted: an absurd indent must not push text off-screen.
        assert(depth >= 0)
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            markerView.frame(minWidth: 16, alignment: .trailing)
            Text(MarkdownView.inline(text)).font(Theme.prose(12)).lineSpacing(3)
                .foregroundStyle(isDone ? Theme.mute : color)
                .strikethrough(isDone, color: Theme.mute)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.leading, CGFloat(min(depth, 8)) * 18)
    }

    private var isDone: Bool {
        if case .task(true) = marker { return true }
        return false
    }

    @ViewBuilder private var markerView: some View {
        switch marker {
        case .bullet:
            // Shape changes with depth, as in most renderers, so levels are told apart at a glance.
            Text(["•", "◦", "▪"][depth % 3]).font(Theme.mono(12, .bold))
        case .number(let n):
            Text("\(n).").font(Theme.mono(12, .bold))
        case .task(let done):
            Image(systemName: done ? "checkmark.square" : "square").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(done ? Theme.mute : color)
        }
    }
}

/// A GFM table as a bordered grid: header bold on the code-box tint, cells wrap. Columns
/// split the readable width by their longest cell (clamped), so short columns stay narrow.
/// Half-point borders per cell meet as one-point lines.
private struct TableBlock: View {
    let header: [String]
    let alignments: [TableAlignment]
    let rows: [[String]]

    var body: some View {
        let layout = TableRowLayout(weights: weights, minWidths: minWidths)
        VStack(spacing: 0) {
            layout { cells(header, bold: true) }.background(Theme.rule.opacity(0.5))
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                layout { cells(row, bold: false) }
            }
        }
        .border(Theme.rule, width: 0.5)
    }

    /// ponytail: raw source length, Markdown markers included; close enough for widths.
    private var weights: [CGFloat] {
        header.indices.map { c in
            let longest = ([header] + rows).map { $0[c].count }.max() ?? 0
            return CGFloat(min(max(longest, 4), 40))
        }
    }

    /// A header word never splits ("Stat/us"): its width plus padding is the column's floor.
    /// ponytail: 7.5 pt is the 12 pt mono advance (bold included), not measured.
    private var minWidths: [CGFloat] {
        header.map { CGFloat($0.split(separator: " ").map(\.count).max() ?? 0) * 7.5 + 14 }
    }

    @ViewBuilder private func cells(_ texts: [String], bold: Bool) -> some View {
        ForEach(Array(texts.enumerated()), id: \.offset) { c, t in
            let a = c < alignments.count ? alignments[c] : .left
            Text(MarkdownView.inline(t)).font(Theme.prose(12, bold ? .bold : .regular)).lineSpacing(2)
                .multilineTextAlignment(a == .right ? .trailing : a == .center ? .center : .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 6).padding(.vertical, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity,
                       alignment: a == .right ? .topTrailing : a == .center ? .top : .topLeading)
                .border(Theme.rule, width: 0.5)
        }
    }
}

/// One table row: each cell gets its floor plus a weighted share of what is left, and the
/// row's tallest height. Rows share weights, so their columns line up.
private struct TableRowLayout: Layout {
    let weights: [CGFloat]
    let minWidths: [CGFloat]

    private func widths(_ total: CGFloat) -> [CGFloat] {
        let spare = max(total - minWidths.reduce(0, +), 0)
        let sum = max(weights.reduce(0, +), 1)
        return zip(minWidths, weights).map { $0 + spare * $1 / sum }
    }

    private func height(_ subviews: Subviews, _ ws: [CGFloat]) -> CGFloat {
        zip(subviews, ws).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.max() ?? 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let total = proposal.width ?? MarkdownView.readableWidth
        return CGSize(width: total, height: height(subviews, widths(total)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ws = widths(bounds.width)
        var x = bounds.minX
        for (view, w) in zip(subviews, ws) {
            view.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: w, height: bounds.height))
            x += w
        }
    }
}
