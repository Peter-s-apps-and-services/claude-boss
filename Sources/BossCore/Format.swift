import Foundation

/// "2h 14m 08s" under a day, "3d 06h 51m" above, "now" when passed.
public func countdown(from now: Date, to target: Date) -> String {
    let s = Int(target.timeIntervalSince(now).rounded(.down))
    guard s > 0 else { return "now" }
    let d = s / 86_400, h = (s % 86_400) / 3600, m = (s % 3600) / 60, sec = s % 60
    if d > 0 { return String(format: "%dd %02dh %02dm", d, h, m) }
    return String(format: "%dh %02dm %02ds", h, m, sec)
}

/// 41_234_567 -> "41.2M", 9_800 -> "9.8K", 512 -> "512" in en_US; "41,2 Mio." in de_DE.
/// The locale's compact notation, one decimal; below 1000 a plain number.
public func compactTokens(_ n: Int, locale: Locale = .current) -> String {
    precondition(n >= 0)
    guard n >= 1_000 else { return n.formatted(.number.locale(locale)) }
    return Double(n).formatted(.number.notation(.compactName).precision(.fractionLength(1)).locale(locale))
}

/// US dollars ("$12.34" in en_US, "12,34 $" in de_DE), never grouped: "$1234.50".
/// Narrow symbol: "$", not "US$", in locales whose own currency is not the dollar (en_IL).
/// `digits` is the number of decimals (4 for sub-cent costs).
public func usd(_ v: Double, digits: Int = 2, locale: Locale = .current) -> String {
    precondition(v >= 0 && v.isFinite && digits >= 0)
    return v.formatted(.currency(code: "USD").presentation(.narrow).grouping(.never)
        .precision(.fractionLength(digits)).locale(locale))
}
