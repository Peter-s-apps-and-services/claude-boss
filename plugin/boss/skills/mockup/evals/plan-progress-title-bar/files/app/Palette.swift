import SwiftUI

// Tile palette used by every grid tile.
enum Palette {
    static let paper   = Color(hex: "#F7F3EA")   // tile background
    static let ink     = Color(hex: "#1D1B18")   // title text, outlines
    static let accent  = Color(hex: "#5B3DF5")   // selection, focus ring
    static let warning = Color(hex: "#D7263D")   // alarm only: failed/blocked
    static let titleFont = "JetBrains Mono"      // tile title bar font, 11pt semibold
}
