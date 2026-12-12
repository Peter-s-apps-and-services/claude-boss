import AppKit
import SwiftUI
import BossCore

/// True while any app window is on screen: the mascot timeline pauses otherwise (no CPU when hidden).
@MainActor @Observable
final class WindowVisibility {
    static let shared = WindowVisibility()
    var visible = true
    @ObservationIgnored private var token: NSObjectProtocol?
    private init() {
        token = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main
        ) { _ in MainActor.assumeIsolated { WindowVisibility.shared.refresh() } }
    }
    func refresh() {
        visible = NSApp.windows.contains { $0.isVisible && $0.occlusionState.contains(.visible) }
    }
}

/// Scenes picked by click, per empty slot, until relaunch.
@MainActor @Observable
final class MascotPicks {
    static let shared = MascotPicks()
    var bySlot: [Int: Int] = [:]
}

/// One plain AppKit view ticking at 8 fps: each tick redraws only this view, so SwiftUI never re-evaluates the
/// window's graph for an animation frame (a SwiftUI TimelineView at 8 fps cost ~10% CPU, M3 bench).
/// No timer under Reduce Motion (static frame 0); ticks are skipped while the window is hidden or occluded.
final class PixelTicker: NSView {
    var paint: (CGContext, CGSize, Int) -> Void = { _, _, _ in }
    private var timer: Timer?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }   // clicks, hover and keys stay with SwiftUI
    static var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    override init(frame: NSRect) { super.init(frame: frame); clipsToBounds = true }   // macOS 14+ defaults to NO: off-grid pixels would paint over neighbours
    required init?(coder: NSCoder) { super.init(coder: coder); clipsToBounds = true }

    override func viewDidMoveToWindow() {
        timer?.invalidate(); timer = nil
        guard window != nil, !Self.reduce else { return }
        let t = Timer(timeInterval: 0.125, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    private func tick() {
        guard let w = window, w.occlusionState.contains(.visible), !isHiddenOrHasHiddenAncestor, !Self.reduce else { return }
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        paint(g, bounds.size, Self.reduce ? 0 : Int(Date().timeIntervalSinceReferenceDate * 8))
    }
}

/// SwiftUI wrapper: a new `paint` (scene, colors, text) arrives through updateNSView only when SwiftUI state changes.
struct PixelCanvas: NSViewRepresentable {
    let paint: (CGContext, CGSize, Int) -> Void
    var width: CGFloat? = nil
    func makeNSView(context: Context) -> PixelTicker { PixelTicker() }
    func updateNSView(_ v: PixelTicker, context: Context) { v.paint = paint; v.needsDisplay = true }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: PixelTicker, context: Context) -> CGSize? {
        width.map { CGSize(width: $0, height: 15) }
    }
}

/// Idle scene for an empty matrix slot: a redrawn Clawd-style pixel crab (own sprites, nothing bundled) doing off-duty things.
/// Drawn by PixelTicker at 8 fps; SwiftUI only re-renders when the scene changes (45 s epoch or a click).
struct MascotView: View {
    let slot: Int   // ordinal among the empty slots
    static let sceneCount = 12
    static let epochSeconds = 45.0
    private static let titles = ["grilling…", "sunbathing…", "gone fishing…", "napping…", "coffee break…", "typing…", "brainwave…", "strolling…", "peekaboo…", "head banging…", "skydiving…", "unicorning…"]

    private func auto(_ now: Double) -> Int {
        mascotScene(slot: slot, epoch: Int(now / Self.epochSeconds), count: Self.sceneCount)
    }

    private func next() {
        let cur = MascotPicks.shared.bySlot[slot] ?? auto(Date().timeIntervalSinceReferenceDate)
        MascotPicks.shared.bySlot[slot] = nextMascotScene(after: cur, count: Self.sceneCount)
    }

    var body: some View {
        let c = Colors.current
        TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: Self.epochSeconds)) { ctx in
            let scene = MascotPicks.shared.bySlot[slot] ?? auto(ctx.date.timeIntervalSinceReferenceDate + 1)
            VStack(spacing: 4) {
                PixelCanvas { g, size, tick in
                    let day = PixelTicker.reduce ? 0.3 : (Date().timeIntervalSinceReferenceDate / 60).truncatingRemainder(dividingBy: 1)
                    Scenes.render(scene, g, size, c, n: tick, day: day)
                }
                Text(LocalizedStringKey(Self.titles[scene])).font(Theme.mono(10)).foregroundStyle(Theme.mute)
            }
            .padding(10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.paper)
        .contentShape(Rectangle())
        .onTapGesture { next() }
        .onHover { $0 ? NSCursor.pointingHand.push() : NSCursor.pop() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Show another mascot scene")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { next() }
        .focusable()
        .onKeyPress(.return) { next(); return .handled }
        .onKeyPress(.space) { next(); return .handled }
    }
}

/// Theme colors as AppKit colors. Read in a SwiftUI body, so a palette change re-renders and hands the view new ones.
struct Colors {
    let paper, ink, mute: NSColor
    @MainActor static var current: Colors {
        let p = ThemeStore.shared.palette
        return Colors(paper: Theme.ns(p.paper), ink: Theme.ns(p.ink), mute: Theme.ns(p.mute))
    }
}

extension NSColor {
    func opacity(_ a: Double) -> NSColor { withAlphaComponent(CGFloat(a)) }
}

private func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
private let orange = rgb(0.851, 0.467, 0.341)   // Claude orange, our own crab
private let orangeDark = rgb(0.69, 0.36, 0.24)
private let yellow = rgb(0.91, 0.72, 0.29)
private let gold = rgb(0.75, 0.55, 0.16)          // unicorn horn spiral
private let pink = rgb(0.93, 0.56, 0.70)          // unicorn costume headband
private let brickRed = rgb(0.62, 0.24, 0.18)
private let rainbow = [rgb(0.86, 0.33, 0.30), orange, yellow, rgb(0.45, 0.70, 0.40),
                       rgb(0.35, 0.55, 0.85), rgb(0.60, 0.42, 0.78)]   // unicorn puff, top to bottom
private let eyeBlack = rgb(0.08, 0.07, 0.07)       // Clawd's eyes stay black on every theme

/// Pixel pen: one logical pixel = `s` points.
struct Pen {
    let g: CGContext
    let s: CGFloat, ox: CGFloat, oy: CGFloat
    let c: Colors
    func r(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ col: NSColor) {
        let x0 = (ox + CGFloat(x) * s).rounded(.down), y0 = (oy + CGFloat(y) * s).rounded(.down)   // snap: half-point pixels stay crisp
        g.setFillColor(col.cgColor)
        g.fill(CGRect(x: x0, y: y0, width: (ox + CGFloat(x + w) * s).rounded(.down) - x0, height: (oy + CGFloat(y + h) * s).rounded(.down) - y0))
    }
    /// Clawd: 8x6 block body, 1x1 square eyes, 2x2 arm nubs, four 2-high legs (12x8 in all).
    /// `armL`/`armR`: vertical arm offset (negative = raised). `eyes`: 0 open, 1 closed, 2 sunglasses.
    /// `legs`: -1 hidden, 0 standing, 1 mid-step.
    mutating func crab(_ x: Int, _ y: Int, armL: Int = 0, armR: Int = 0, eyes: Int = 0, legs: Int = 0) {
        r(x, y, 8, 6, orange)
        r(x - 2, y + 2 + armL, 2, 2, orange)
        r(x + 8, y + 2 + armR, 2, 2, orange)
        switch eyes {
        case 1: r(x + 1, y + 2, 2, 1, eyeBlack); r(x + 5, y + 2, 2, 1, eyeBlack)   // closed: a 2x1 dash per eye
        case 2: r(x + 1, y + 1, 6, 1, eyeBlack); r(x + 1, y + 2, 2, 1, eyeBlack); r(x + 5, y + 2, 2, 1, eyeBlack)
        default: r(x + 1, y + 1, 1, 1, eyeBlack); r(x + 6, y + 1, 1, 1, eyeBlack)
        }
        if legs >= 0 { for lx in (legs == 0 ? [0, 2, 5, 7] : [1, 3, 4, 6]) { r(x + lx, y + 6, 1, 2, orangeDark) } }
    }
    mutating func ground(_ y: Int) { r(0, y, Int(Scenes.w), 1, c.mute.opacity(0.5)) }
    mutating func smoke(_ x: Int, _ y: Int, _ n: Int, rows: Int = 8) {
        for i in 0..<3 {
            let p = (n / 2 + i * 3) % rows
            r(x + (i % 2) * 2 + (p / 2) % 2, y - p, i == 1 ? 2 : 1, i == 1 ? 2 : 1, c.mute.opacity(1 - Double(p) / Double(rows)))
        }
    }
}

enum Scenes {
    static let w: CGFloat = 36, h: CGFloat = 22

    /// Fits the 36x22 grid into `size` with whole-point pixels. The unicorn gets a pen at half that size (72x44) so its
    /// costume details read; it draws Clawd himself with a 2x pen, so he is the same size as in every other scene.
    static func render(_ i: Int, _ g: CGContext, _ size: CGSize, _ c: Colors, n: Int, day: Double) {
        let s = max(1, min(14, floor(min(size.width / w, size.height / h))))
        var pen = Pen(g: g, s: i == 11 ? s / 2 : s, ox: ((size.width - s * w) / 2).rounded(), oy: ((size.height - s * h) / 2).rounded(), c: c)
        draw(i, &pen, n: n, day: day)
    }

    static func draw(_ i: Int, _ p: inout Pen, n: Int, day: Double) {
        switch i {
        case 0: grill(&p, n)
        case 1: deckchair(&p, n, day)
        case 2: fishing(&p, n)
        case 3: hammock(&p, n)
        case 4: coffee(&p, n)
        case 5: typing(&p, n)
        case 6: thinking(&p, n)
        case 7: strolling(&p, n)
        case 8: peekaboo(&p, n)
        case 9: headBanging(&p, n)
        case 10: skydiving(&p, n)
        default: unicorning(&p, n)
        }
    }

    static func grill(_ p: inout Pen, _ n: Int) {
        p.ground(19)
        p.r(20, 12, 10, 3, p.c.ink); p.r(21, 15, 1, 4, p.c.ink); p.r(28, 15, 1, 4, p.c.ink)
        p.r(20, 11, 10, 1, p.c.mute)
        let sizzle = n % 4 < 2
        p.r(22, 10, 2, 1, orangeDark); p.r(26, sizzle ? 9 : 10, 2, 1, orangeDark)   // sausages hop
        p.smoke(25, 8, n)
        let flip = (n / 6) % 2 == 0
        p.r(17, flip ? 5 : 7, 1, 5, p.c.ink); p.r(16, flip ? 4 : 6, 3, 1, p.c.ink)   // spatula
        p.crab(8, 11, armR: flip ? -2 : 0, legs: (n / 4) % 2)
    }

    static func deckchair(_ p: inout Pen, _ n: Int, _ day: Double) {
        p.ground(19)
        let sx = 2 + Int(day * 28), sy = 1 + Int(3 * (1 - abs(day - 0.5) * 2))
        p.r(sx, sy, 4, 4, yellow)
        if (n / 4) % 2 == 0 { p.r(sx + 1, sy - 2, 2, 1, yellow); p.r(sx + 1, sy + 5, 2, 1, yellow); p.r(sx - 2, sy + 1, 1, 2, yellow); p.r(sx + 5, sy + 1, 1, 2, yellow) }
        else { p.r(sx - 1, sy - 1, 1, 1, yellow); p.r(sx + 4, sy - 1, 1, 1, yellow); p.r(sx - 1, sy + 4, 1, 1, yellow); p.r(sx + 4, sy + 4, 1, 1, yellow) }
        for k in 0..<7 { p.r(6 + k, 9 + k, 2, 1, p.c.mute) }   // backrest
        p.r(10, 16, 10, 1, p.c.mute); p.r(10, 17, 1, 2, p.c.mute); p.r(19, 17, 1, 2, p.c.mute)
        p.crab(11, 10, armR: (n / 8) % 3 == 0 ? -2 : 0, eyes: 2, legs: -1)
        p.r(24, 15, 3, 4, p.c.ink); p.r(25, 13, 1, 2, p.c.ink)   // cold drink
        p.r(26, 12, 1, 1, p.c.ink)
        p.r(25, 15, 1, 3, yellow)
    }

    static func fishing(_ p: inout Pen, _ n: Int) {
        p.r(0, 17, 14, 1, p.c.ink); p.r(2, 18, 1, 3, p.c.ink); p.r(11, 18, 1, 3, p.c.ink)
        for k in 0..<5 { p.r(15 + k * 4 + (n / 4) % 2, 16, 2, 1, p.c.mute) }        // waves
        for k in 0..<4 { p.r(16 + k * 5 - (n / 4) % 2, 19, 3, 1, p.c.mute.opacity(0.5)) }
        p.crab(4, 9, armR: n % 16 > 12 ? -1 : 0)
        for k in 0..<6 { p.r(13 + k, 10 - k, 1, 1, p.c.ink) }   // rod
        let bite = n % 56 > 44                                    // fish nibbles the bobber now and then
        let bob = bite ? (n % 2) * 2 : (n / 3) % 2
        p.r(19, 5, 1, 10 + bob, p.c.mute)
        p.r(18, 15 + bob, 2, 1, orange)
        let t = n % 56 - 44
        if t >= 0 && t < 10 { p.r(24 + t, 14 - min(t, 9 - t), 3, 1, orange); p.r(27 + t, 13 - min(t, 9 - t), 1, 3, orange) }   // fish leaps
        if t >= 10 { p.r(26, 12, 1, 1, p.c.ink) }
    }

    static func hammock(_ p: inout Pen, _ n: Int) {
        p.r(3, 8, 1, 11, p.c.ink); p.r(32, 8, 1, 11, p.c.ink); p.ground(19)
        let sway = (n / 6) % 2
        for x in 4...31 {
            let t = (Double(x) - 17.5) / 13.5
            p.r(x, 12 + Int(3.0 * (1 - t * t)) + sway, 1, 2, p.c.mute)
        }
        let breath = (n / 20) % 2   // slow rise and fall, slower than the hammock sway
        p.crab(14, 8 + sway - breath, eyes: 1, legs: -1)
        for k in 0..<2 {   // Zzz drifts up
            let q = (n / 2 + k * 6) % 12
            let zx = 24 + q / 2, zy = 8 - q / 2 + k
            let w = q < 4 ? 3 : q < 8 ? 4 : 5   // grows as it floats up
            let col = p.c.ink.opacity(1 - Double(q) / 16)
            p.r(zx, zy, w, 1, col); p.r(zx, zy + w - 1, w, 1, col)
            for i in 1..<(w - 1) { p.r(zx + w - 1 - i, zy + i, 1, 1, col) }   // diagonal, top right to bottom left
        }
    }

    static func coffee(_ p: inout Pen, _ n: Int) {
        p.ground(19)
        p.r(22, 15, 12, 1, p.c.ink); p.r(25, 16, 1, 3, p.c.ink); p.r(31, 16, 1, 3, p.c.ink)
        p.r(24, 12, 4, 3, p.c.mute); p.r(28, 13, 1, 1, p.c.mute)   // cup
        p.r(30, 13, 2, 2, yellow)                                  // croissant
        p.smoke(25, 11, n, rows: 6)
        let sip = (n / 10) % 3 == 2
        p.crab(10, 11, armR: sip ? -2 : 0, eyes: sip ? 1 : 0, legs: 0)
    }

    /// Clawd typing on a laptop: arms tap, code scrolls, cursor blinks, eyes blink now and then.
    static func typing(_ p: inout Pen, _ n: Int) {
        p.ground(19)
        p.r(16, 15, 19, 1, p.c.ink); p.r(17, 16, 1, 3, p.c.ink); p.r(33, 16, 1, 3, p.c.ink)   // desk
        p.r(18, 14, 16, 1, p.c.mute)                                                           // keyboard
        p.r(22, 4, 12, 1, p.c.ink); p.r(22, 13, 12, 1, p.c.ink); p.r(22, 4, 1, 10, p.c.ink); p.r(33, 4, 1, 10, p.c.ink)   // screen
        let top = n / 4
        for i in 0..<4 {
            let len = 2 + ((top + i) * 5) % 6
            p.r(24, 6 + i * 2, len, 1, i % 2 == 0 ? p.c.mute : orangeDark)
        }
        if n % 4 < 2 { p.r(24 + 2 + (top * 5) % 6 + 1, 12, 1, 1, orange) }   // cursor
        p.crab(8, 11, armL: 0, armR: n % 2 == 0 ? 0 : 1, eyes: n % 40 > 37 ? 1 : 0, legs: 0)
    }

    /// Dots build up, then a lightbulb flashes and Clawd hops.
    static func thinking(_ p: inout Pen, _ n: Int) {
        p.ground(19)
        let t = n % 40
        let idea = t >= 20
        let hop = idea && t < 24 ? 1 : 0
        p.crab(12, 11 - hop, armR: idea ? -3 : 0, legs: 0)
        if !idea {
            for i in 0..<min(3, t / 5) { p.r(23 + i * 3, 7 - i, 2, 2, p.c.mute) }
        } else {
            p.r(23, 3, 5, 4, yellow); p.r(24, 2, 3, 1, yellow); p.r(24, 7, 3, 1, p.c.ink); p.r(24, 8, 3, 1, p.c.ink)
            if (n / 2) % 2 == 0 { p.r(22, 0, 1, 1, yellow); p.r(28, 0, 1, 1, yellow); p.r(21, 4, 1, 1, yellow); p.r(29, 4, 1, 1, yellow); p.r(25, 0, 1, 1, yellow) }
        }
    }

    /// Clawd walks back and forth, hopping a little with each step.
    static func strolling(_ p: inout Pen, _ n: Int) {
        p.ground(19)
        let period = 72, t = n % period, half = period / 2
        let leg = t < half ? t : period - t              // triangle wave 0...36
        let x = 4 + leg / 2                              // 4...22: crab (x-2...x+10) and dust (x-4, x+12) stay on the 36 grid
        let step = (n / 2) % 2
        p.crab(x, 11 - step, armL: step == 0 ? 0 : -1, armR: step == 0 ? -1 : 0, legs: step)
        let behind = t < half ? x - 4 : x + 12            // dust puff trails
        if step == 0 { p.r(behind, 18, 2, 1, p.c.mute.opacity(0.6)) }
    }

    /// Clawd peeks over a laptop lid, waves, ducks back down.
    static func peekaboo(_ p: inout Pen, _ n: Int) {
        let t = n % 56
        let rise = t < 8 ? 0 : t < 16 ? (t - 8) / 2 : t < 40 ? 4 : t < 48 ? 4 - (t - 40) / 2 : 0
        let wave = t >= 22 && t < 38
        p.crab(14, 12 - rise, armL: wave && (n / 2) % 2 == 0 ? -3 : 0, armR: wave && (n / 2) % 2 == 1 ? -3 : 0, legs: -1)
        p.r(6, 12, 24, 7, p.c.ink); p.r(17, 14, 2, 2, orange)   // lid seen from behind
        p.r(4, 19, 28, 1, p.c.mute)
    }

    /// Clawd backs up, charges and bonks a brick wall: wall shakes, "!", stars, dust; a crack grows over a few bonks, then resets.
    static func headBanging(_ p: inout Pen, _ n: Int) {
        p.ground(19)
        let t = n % 24, bonks = n / 24 % 6
        let xs = [14, 14, 14, 14, 14, 14, 14, 14, 13, 13, 12, 12, 12, 12, 12, 12, 15, 17, 18, 18, 17, 16, 15, 14]
        let x = xs[t], hit = t == 18 || t == 19, dazed = t >= 19
        if dazed {                                      // dust slides down the wall face; drawn first so the crab hides it until it backs off
            let d = t - 19
            for k in 0..<2 where 12 + d * 2 + k <= 18 { p.r(25 - k, 12 + d * 2 + k, 1, 1, p.c.mute.opacity(1 - Double(d) / 6)) }
        }
        p.crab(x, hit ? 10 : 11, armL: t >= 12 && t < 16 ? -1 : 0, eyes: hit || (t == 6) ? 1 : 0,
               legs: (t >= 8 && t < 12) || t == 16 || t == 17 ? n % 2 : 0)
        let wx = 26 + (t == 18 ? 1 : 0)                 // wall jolts on impact; drawn over the crab's front arm
        p.r(wx, 5, 8, 14, p.c.ink)                      // mortar
        for row in 0..<5 {
            let off = row % 2 == 0 ? 0 : -2
            for col in 0..<3 {
                let bx = max(wx, wx + off + col * 4), bw = min(wx + 8, wx + off + col * 4 + 3) - bx
                if bw > 0 { p.r(bx, 5 + row * 3, bw, 2, (row + col) % 3 == 0 ? orange : brickRed) }
            }
        }
        if bonks >= 3 {                                 // crack spreads from the impact spot over three bonks
            let crack = [(27, 12), (28, 11), (28, 13), (29, 10), (29, 14), (30, 9), (30, 15), (31, 10)]
            for (cx, cy) in crack.prefix(2 + (bonks - 3) * 3) { p.r(cx + wx - 26, cy, 1, 1, p.c.ink) }
        }
        if t == 18 { p.r(x + 4, 4, 1, 3, p.c.ink); p.r(x + 4, 8, 1, 1, p.c.ink) }   // "!"
        if dazed {                                       // two stars circle the head
            let a = (t + n / 24) % 2
            for (sx, sy) in [(x + 1 + a * 4, 7 - a), (x + 5 - a * 4, 6 + a)] {
                p.r(sx, sy - 1, 1, 3, yellow); p.r(sx - 1, sy, 3, 1, yellow)
            }
        }
    }

    /// Clawd free-falls flailing while clouds rush up, pops a striped chute, drifts down to the ground and lands; 8 s loop.
    static func skydiving(_ p: inout Pen, _ n: Int) {
        let t = n % 64
        let fall = t < 24, open = t >= 24 && t < 28, landed = t >= 52
        let rate = fall ? 2 : 1, div = fall ? 1 : 2      // clouds rush past in free fall, slow under the chute
        for (cx, ph) in [(3, 0), (25, 11), (12, 21)] {
            let cy = 23 - ((n * rate / div + ph) % 32)
            if fall || cy < 15 { p.r(cx, cy, 6, 1, p.c.mute.opacity(0.5)); p.r(cx + 1, cy - 1, 3, 1, p.c.mute.opacity(0.5)) }
        }
        if !fall { p.ground(max(19, 22 - (t - 24) / 3)) }   // ground rises into view once the chute is open
        let y = fall ? 6 : open ? 5 : min(11, 5 + (t - 28) / 4)
        let x = fall ? 14 + (n / 3) % 2 : landed ? 14 : 14 + (t / 6) % 2   // wobble in the air
        if fall {
            p.crab(x, y, armL: n % 2 == 0 ? -2 : -1, armR: n % 2 == 0 ? -1 : -2, legs: n % 2)
            p.r(x - 3, y + 9 + n % 2, 1, 2, p.c.mute.opacity(0.6)); p.r(x + 10, y + 10 - n % 2, 1, 2, p.c.mute.opacity(0.6))   // wind streaks
            return
        }
        p.crab(x, y, armL: landed && t >= 58 ? -2 : -1, armR: landed && t >= 58 ? -2 : -1, legs: 0)
        func stripes(_ x0: Int, _ yy: Int, _ w: Int) { for i in 0..<w { p.r(x0 + i, yy, 1, 1, (x0 + i - x + 4) / 2 % 2 == 0 ? yellow : brickRed) } }
        if landed {                                       // canopy settles in a heap to the right
            if t < 55 { stripes(x + 9, 14 + (t - 52) * 2, 8) } else { stripes(x + 11, 18, 7); stripes(x + 12, 17, 4) }
            return
        }
        if t == 24 { p.r(x + 3, y - 3, 2, 2, brickRed); return }   // pilot bundle
        let cy = y - 5
        if t == 25 { stripes(x + 1, cy + 1, 6); stripes(x, cy + 2, 8) } else {
            stripes(x - 1, cy, 10); stripes(x - 2, cy + 1, 12); stripes(x - 3, cy + 2, 14)
        }
        for ly in (cy + 3)...(y + 1) { p.r(x - 2, ly, 1, 1, p.c.mute); p.r(x + 9, ly, 1, 1, p.c.mute) }   // lines to the raised arms
    }


    /// Clawd in a unicorn costume (headband with ears and a horn, rainbow mane tufts, little tail) trots back and forth,
    /// shuts its eyes mid-pass and leaves a rainbow puff with sparkles. Clawd is the normal crab on the 36x22 grid;
    /// only the costume and puff use the 2x finer pen `p` (72x44).
    static func unicorning(_ p: inout Pen, _ n: Int) {
        var big = Pen(g: p.g, s: p.s * 2, ox: p.ox, oy: p.oy, c: p.c)
        big.ground(19)
        let t = n % 80, tl = t % 40, dir = t < 40 ? 1 : -1
        func xAt(_ k: Int) -> Int { dir > 0 ? 5 + k * 16 / 40 : 21 - k * 16 / 40 }   // crab x on the 36 grid
        let cx = xAt(tl), step = (n / 2) % 2, cy = 11 - step
        let bx = cx * 2, by = cy * 2                        // body top-left on the fine grid (16x12 there)
        func q(_ o: Int, _ y: Int, _ w: Int, _ h: Int, _ col: NSColor) {   // costume piece; o counts from the back edge
            p.r(dir > 0 ? bx + o : bx + 16 - o - w, by + y, w, h, col)
        }
        let age = tl - 18                                   // puff at mid-pass, gone before the turn
        if age >= 0 {                                       // drawn first: Clawd trots out of it
            let ex = dir > 0 ? xAt(18) * 2 - 6 : xAt(18) * 2 + 22, ey = 20 - age / 3
            let fade = age < 8 ? 1 : max(0, 1 - Double(age - 8) / 14)
            let len = min(20, 4 + age * 2)
            for i in 0..<len {
                let x = ex - dir * i, wave = (i / 3 + age / 2) % 4 < 2 ? 0 : 1
                let cut = i == 0 || i == len - 1 ? 2 : i == 1 || i == len - 2 ? 1 : 0   // rounded ends
                for (b, col) in rainbow.enumerated() {
                    let top = b == 0 ? cut : 0, bot = b == 5 ? cut : 0
                    if top + bot < 2 { p.r(x, ey + b * 2 + wave + top, 1, 2 - top - bot, col.opacity(fade)) }
                }
            }
            if age >= 2 && age < 20 {                       // four-point sparkles twinkle around the puff
                for (j, (sx, sy)) in [(ex - dir * 4, ey - 4), (ex - dir * 12, ey - 3), (ex - dir * 17, ey + 15), (ex - dir * 8, ey + 16)].enumerated() {
                    let ph = (age + j) % 3
                    if ph == 0 { p.r(sx, sy - 2, 1, 5, yellow.opacity(fade)); p.r(sx - 2, sy, 5, 1, yellow.opacity(fade)); p.r(sx, sy, 1, 1, NSColor.white.opacity(fade)) }
                    else if ph == 1 { p.r(sx, sy - 1, 1, 3, yellow.opacity(fade)); p.r(sx - 1, sy, 3, 1, yellow.opacity(fade)) }
                }
            }
        }
        let swish = (n / 3) % 2                             // little rainbow tail, low on the back
        for b in 0..<3 { q(-3 - b - swish * (b == 2 ? 1 : 0), 8 + b * 2 - swish * (b == 0 ? 1 : 0), 3 + b, 2, rainbow[b * 2 + 1]) }
        big.crab(cx, cy, armL: step == 0 ? 0 : -1, armR: step == 0 ? -1 : 0, eyes: age >= 0 && age < 4 ? 1 : 0, legs: step)
        q(0, 0, 16, 1, pink)                                // headband
        for o in [6, 13] { q(o, -2, 2, 2, .white); q(o + (o == 6 ? 0 : 1), -3, 1, 1, .white); q(o + (o == 6 ? 1 : 0), -1, 1, 1, pink) }   // ears
        for b in 0..<3 { q(b * 2, -2 - (b + step) % 2, 2, 2 + (b + step) % 2, rainbow[b * 2]) }   // rainbow mane tufts
        for j in 0..<9 {                                    // spiral horn between the ears, leaning forward, white tip
            q(9 + j / 3, -1 - j, j < 3 ? 3 : j < 6 ? 2 : 1, 1, j == 8 ? .white : (j / 2) % 2 == 0 ? yellow : gold)
        }
    }
}

/// Top bar BUILDING indicator: a tiny Clawd (own 1 pt pixel grid, 11 px tall) hammering the version being
/// built; the digits jolt on each hit. Drawn by PixelTicker at 8 fps; a static raised hammer under Reduce Motion.
struct HammerClawd: View {
    let version: String

    var body: some View {
        let c = Colors.current
        let font = NSFont.monospacedSystemFont(ofSize: (11 * Theme.uiScale * 2).rounded() / 2, weight: .heavy)
        let text = NSAttributedString(string: version, attributes: [.font: font, .foregroundColor: c.ink])
        let tw = ceil(text.size().width)
        PixelCanvas(paint: { g, size, tick in
            let t = tick % 6
            var p = Pen(g: g, s: 1, ox: 0, oy: 1, c: c)
            Self.draw(&p, t)
            // digits jolt right (and down on the first frame) on each hit
            text.draw(at: CGPoint(x: 24 + (t >= 4 ? 1 : 0), y: (size.height - text.size().height) / 2 + (t == 4 ? 1 : 0)))
        }, width: 24 + tw + 1)
        .accessibilityElement()
        .accessibilityLabel(Text("Building \(version)"))
    }

    /// 24x14 grid. t 0-2 hammer up, 3 swinging, 4-5 striking the version on the right.
    static func draw(_ p: inout Pen, _ t: Int) {
        let arm = t < 3 ? -3 : t == 3 ? -1 : 0
        p.r(3, 3, 12, 8, orange)                                       // body
        p.r(0, 6, 3, 2, orange)                                        // left arm
        p.r(15, 6 + arm, 3, 2, orange)                                 // right arm, holding the hammer
        if t >= 4 { p.r(5, 6, 2, 1, eyeBlack); p.r(11, 6, 2, 1, eyeBlack) }   // squint on impact
        else { p.r(5, 5, 1, 2, eyeBlack); p.r(12, 5, 1, 2, eyeBlack) }
        for x in [4, 6, 11, 13] { p.r(x, 11, 1, 3, orangeDark) }       // legs
        switch t {
        case 0..<3: p.r(17, 2, 1, 2, p.c.mute); p.r(15, 0, 5, 2, p.c.ink)                 // raised: handle up, head on top
        case 3: p.r(18, 4, 1, 1, p.c.mute); p.r(19, 3, 1, 1, p.c.mute); p.r(19, 0, 3, 3, p.c.ink)   // swinging
        default:
            p.r(18, 6, 3, 1, p.c.mute); p.r(21, 4, 3, 5, p.c.ink)                         // down on the digits
            if t == 4 { p.r(22, 2, 1, 1, yellow); p.r(23, 10, 1, 1, yellow) }             // sparks
        }
    }
}
