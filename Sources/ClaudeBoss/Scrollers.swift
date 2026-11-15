import AppKit
import SwiftUI
import BossCore

/// Called from main.swift before any window exists. When the user's "Show scroll bars" is
/// Always, or a mouse is connected, AppKit draws legacy scrollers: a wide white track
/// that clashes with the palette. Writing the key into this app's own defaults domain
/// shadows the global setting for Claude Boss only (it never touches NSGlobalDomain).
/// `register(defaults:)` would not do: the registration domain ranks below the global one.
func preferOverlayScrollers() {
    UserDefaults.standard.set("WhenScrolling", forKey: "AppleShowScrollBars")
}

/// Thin square knob in the palette's mute color, with no track. Colors are read at draw
/// time, so a palette change only needs a redraw (see ThemedScrollerHook.updateNSView).
final class ThemedScroller: NSScroller {
    override class var isCompatibleWithOverlayScrollers: Bool { self == ThemedScroller.self }

    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}   // no track

    override func drawKnob() {
        let knob = rect(for: .knob)
        guard !knob.isEmpty else { return }
        // Inset to a slim bar on the trailing edge, whatever width AppKit reserves.
        let width: CGFloat = 4
        let bar = NSRect(x: knob.maxX - width - 2, y: knob.minY + 2, width: width, height: knob.height - 4)
        Theme.ns(ThemeStore.shared.palette.mute).setFill()
        bar.fill()
    }
}

/// Sits inside a SwiftUI ScrollView's content (a background on the ScrollView itself is a
/// sibling with no enclosing scroll view) and swaps in the themed scroller.
private struct ThemedScrollerHook: NSViewRepresentable {
    /// Read in the body-equivalent so observation reruns updateNSView on palette changes.
    let palette = ThemeStore.shared.palette

    func makeNSView(context: Context) -> NSView { HookView() }

    func updateNSView(_ view: NSView, context: Context) {
        (view as? HookView)?.install()
        view.enclosingScrollView?.verticalScroller?.needsDisplay = true
    }

    final class HookView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            install()
        }

        func install() {
            guard let scroll = enclosingScrollView else { return }   // not in a window yet
            if !(scroll.verticalScroller is ThemedScroller) {
                scroll.verticalScroller = ThemedScroller()
            }
            // Re-set after the swap: assigning a scroller can restore the legacy style.
            scroll.scrollerStyle = .overlay
        }
    }
}

extension View {
    /// Apply to the content inside a ScrollView, not to the ScrollView.
    func themedScroller() -> some View { background(ThemedScrollerHook()) }
}
