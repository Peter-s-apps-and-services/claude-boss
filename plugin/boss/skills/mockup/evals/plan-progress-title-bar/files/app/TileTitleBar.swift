import SwiftUI

// Title bar on top of each session tile.
// Grid densities: 5x3 -> tile width 118pt, 2x2 -> tile width 298pt.
struct TileTitleBar: View {
    let title: String          // team name, e.g. "planner-web" or "proj-3391-brand-enricher"
    let isSelected: Bool
    let isBlocked: Bool        // shows Palette.warning dot

    var body: some View {
        HStack(spacing: 4) {
            if isBlocked { Circle().fill(Palette.warning).frame(width: 6, height: 6) }
            Text(title)
                .font(.custom(Palette.titleFont, size: 11).weight(.semibold))
                .foregroundColor(Palette.ink)
                .lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .frame(height: 20)
        .background(Palette.paper)
        .overlay(Rectangle().stroke(isSelected ? Palette.accent : Palette.ink, lineWidth: 1))
    }
}
