import Foundation

/// Width of the manager column, dragged by the user and stored in UserDefaults (untrusted).
public enum ManagerWidth {
    public static let min: Double = 280
    /// Matches the old fixed width.
    public static let standard: Double = 460
    public static let maxFraction = 0.6

    /// Within [280, 60% of the window]. A stored 0 (never set) is the standard width.
    /// A window so small that 60% < 280 still gets 280: the minimum wins.
    public static func clamp(_ stored: Double, window: Double) -> Double {
        let w = stored.isFinite && stored > 0 ? stored : standard
        let r = Swift.min(Swift.max(w, min), Swift.max(window * maxFraction, min))
        assert(r >= min)
        return r
    }
}
