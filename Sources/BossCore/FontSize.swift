import Foundation

/// Terminal text size, shared by the manager and every tile. Cmd+= / Cmd+- / Cmd+0
/// step it; the result is stored in UserDefaults, so stored values are untrusted.
public enum TerminalFontSize {
    /// Below 9pt Claude Code's box drawing smears; above 18pt a 3x3 tile shows too few columns.
    public static let range = 9...18
    /// 12pt medium reads at arm's length. Cost: a 3x3 tile on a 1512pt laptop window fits ~36 columns.
    public static let standard = 12

    public enum Step { case bigger, smaller, reset }

    /// A stored value made safe. UserDefaults returns 0 for a missing key, so 0 (or
    /// any non-positive garbage) means "never set": the standard size, not the minimum.
    public static func sanitize(_ stored: Int) -> Int {
        let size = stored <= 0 ? standard : min(max(stored, range.lowerBound), range.upperBound)
        assert(range.contains(size))
        assert(!range.contains(stored) || size == stored, "in-range values pass through unchanged")
        return size
    }

    /// Size for a small 3x3 tile: one point under N, so a tile keeps ~40+ columns while the
    /// manager and a focused tile read at N. Clamped: at the minimum both tiers are equal.
    public static func tile(_ n: Int) -> Int {
        let size = max(sanitize(n) - 1, range.lowerBound)
        assert(range.contains(size))
        assert(size <= sanitize(n))
        return size
    }

    /// How much the app's own text (headers, buttons, lists) grows with N, so TEXT + helps
    /// everywhere, not only in terminals. 5% per point above the standard, up to 1.3 at 18pt.
    /// Below the standard it stays 1: chrome is already at its smallest legible size.
    public static func uiScale(_ n: Int) -> Double {
        let scale = 1 + Double(max(sanitize(n) - standard, 0)) * 0.05
        assert(scale >= 1 && scale <= 1.3 + 1e-9)
        return scale
    }

    /// One keypress. Steps at the ends stay put rather than wrap.
    public static func apply(_ step: Step, to current: Int) -> Int {
        let base = sanitize(current)
        let next: Int
        switch step {
        case .bigger: next = min(base + 1, range.upperBound)
        case .smaller: next = max(base - 1, range.lowerBound)
        case .reset: next = standard
        }
        assert(range.contains(next))
        assert(abs(next - base) <= 1 || step == .reset)
        return next
    }
}
