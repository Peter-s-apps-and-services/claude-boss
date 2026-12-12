import AppKit
import SwiftUI
import SwiftTerm
import BossCore

struct ContentView: View {
    let store: Store

    var body: some View {
        VStack(spacing: 0) {
            TitleBar(store: store)
            Rectangle().fill(Theme.border).frame(height: Theme.line)
            GeometryReader { geo in
              let mw = ManagerWidth.clamp(store.managerWidth, window: geo.size.width)
              HStack(spacing: 0) {
                // Default 460, was 360: the manager is read the most. Draggable via the handle.
                ManagerColumn(store: store).frame(width: mw)
                Rectangle().fill(Theme.border).frame(width: Theme.line)
                    .overlay { DividerHandle(width: mw, windowWidth: geo.size.width) { store.managerWidth = $0 }.frame(width: 12) }
                    .zIndex(1)
                // Exact size, so the HStack never probes the matrix's flexibility: that probe re-sized every
                // tile's nested stacks on each change (run4: 46% of main-thread time during spawn/stop churn).
                MatrixView(store: store)
                    .frame(width: max(0, geo.size.width - mw - 290 - 2 * Theme.line), height: geo.size.height)
                Rectangle().fill(Theme.border).frame(width: Theme.line)
                LeaderboardView(store: store).frame(width: 290)
              }
            }
        }
        .background(Theme.paper)
        .foregroundStyle(Theme.ink)
        .ignoresSafeArea()
        // Not while it shows on the NEEDS YOU window (NeedsWindowView has the same sheet).
        .sheet(item: Binding(get: { store.sheetOnNeeds ? nil : store.catalog.open }, set: { store.catalog.open = $0 })) { v in
            if v == .needCard { NeedCardSheet(store: store) } else { CatalogSheet(catalog: store.catalog, viewer: v) }
        }
        .sheet(isPresented: Binding(get: { ThemeStore.shared.sheetOpen },
                                    set: { ThemeStore.shared.sheetOpen = $0 })) {
            ColorsSheet(theme: ThemeStore.shared)
        }
        .sheet(isPresented: Binding(get: { store.updater.sheetOpen }, set: { store.updater.sheetOpen = $0 })) {
            UpdateSheet(updater: store.updater)
        }
        .sheet(item: Binding(get: { store.setupDraft }, set: { store.setupDraft = $0 })) { d in
            SetupSheet(store: store, draft: d, firstRun: store.files.needsSetup)
        }
        .sheet(isPresented: Binding(get: { store.checksOpen && store.setupDraft == nil }, set: { store.checksOpen = $0 })) {
            ChecksSheet(store: store)
        }
        // SwiftUI shows one sheet at a time and silently drops a second one, so the run popup
        // waits until no other sheet is up, then appears. The setter is a no-op: a dismissal
        // caused by that gating must not cancel the run; CANCEL (Esc) is the only way out.
        // While AFK it is held too (nobody is there to finish a login); it shows when AFK goes off.
        .sheet(item: Binding(get: { store.otherSheetOpen || store.afk ? nil : store.runQueue.first }, set: { _ in })) { r in
            AskRunSheet(store: store, run: r)
        }
    }
}

struct TitleBar: View {
    let store: Store

    var body: some View {
        HStack {
            Text(appEdition.title).font(Theme.mono(13, .heavy)).tracking(2)
            Button { store.catalog.show(.changelog, paths: store.files.paths, claudeHome: store.files.claudeHome) } label: {
                Text(AppVersion.label).font(Theme.mono(11)).foregroundStyle(Theme.mute)
            }.buttonStyle(.plain).help("Open the changelog").disabled(store.catalog.open != nil)
            NoticeBar(store: store)
            Spacer()
            if let mail = store.mailWatch { MailButton(status: mail) }
            UpdateButton(updater: store.updater)
            AwakeButton(store: store)
            ChecksButton(store: store)
            SettingsButton(store: store)
            ColorsButton(theme: ThemeStore.shared)
            FontControl(store: store)
            let alive = store.teams.filter(\.isAlive).count
            Text(verbatim: String(localized: "\(Date.now.formatted(.dateTime.weekday().day().month())) · \(alive)/\(maxTeams) RUNNING")
                 + (store.afk ? String(localized: " · AFK") : "")
                 + (store.afk && !store.runQueue.isEmpty ? String(localized: " · RUN WAITING") : "")   // held until AFK goes off
                 + (store.restartPending ? String(localized: " · RESTARTING…") : "")
                 + (store.dayClosedShown ? String(localized: " · DAY CLOSED — SAFE TO QUIT") : ""))
                .font(Theme.mono(11))
        }
        // Leaves room for the traffic lights of the hidden title bar.
        .padding(.leading, 80).padding(.trailing, 12).frame(height: 30)
        // Behind the bar's content, so only a click on an empty part reaches it.
        .background { TitleBarBackground() }
    }
}

/// The empty part of the top bar: drags the window and, on a double-click, does what System Settings >
/// Desktop & Dock > "Double-click a window's title bar to" says (the hidden title bar gets no system one).
struct TitleBarBackground: NSViewRepresentable {
    final class V: NSView {
        // Default is true for a clear view: AppKit would then drag the window itself and swallow the double-click.
        override var mouseDownCanMoveWindow: Bool { false }
        // So the first click on an inactive window drags it, like a real title bar.
        override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
        override func mouseDown(with e: NSEvent) {
            guard e.clickCount == 2, let w = window else { window?.performDrag(with: e); return }
            // Unset means Fill, the macOS default.
            switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "Fill" {
            case "Minimize": w.miniaturize(nil)
            case "Fill", "Maximize": w.zoom(nil)
            default: break   // "None"
            }
        }
    }
    func makeNSView(context: Context) -> V { V() }
    func updateNSView(_ v: V, context: Context) {}
}

/// The newest title-bar message (click or × dismisses it) and a "!N" counter that opens
/// the last 20 with times. Info and warnings fade on their own; errors stay until dismissed.
struct NoticeBar: View {
    let store: Store

    var body: some View {
        if let n = store.notices.current {
            Button { store.notices.dismiss(n.id) } label: {
                HStack(spacing: 6) {
                    Text("\(n.level == .error ? "!" : "·") \(n.text)").lineLimit(1)
                    Text("×").font(Theme.mono(12, .heavy))
                }
                .font(Theme.mono(11, .bold)).foregroundStyle(n.level == .error ? Theme.accent : Theme.ink)
            }
            .buttonStyle(.plain).help("Dismiss")
            .accessibilityLabel(n.text)
            .accessibilityHint("Dismisses this message")
        }
        if !store.notices.history.isEmpty {
            Button { store.noticesOpen.toggle() } label: {
                Text("!\(store.notices.history.count)").font(Theme.mono(10, .heavy))
                    .padding(.horizontal, 3).overlay(Rectangle().strokeBorder(Theme.border, lineWidth: 1))
            }
            .buttonStyle(.plain).help("Recent messages")
            .accessibilityLabel("Recent messages, \(store.notices.history.count)")
            .popover(isPresented: Binding(get: { store.noticesOpen }, set: { store.noticesOpen = $0 })) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(store.notices.history) { n in
                        Text("\(n.date.formatted(date: .omitted, time: .standard))  \(n.text)")
                            .font(Theme.mono(10)).textSelection(.enabled)
                            .foregroundStyle(n.level == .error ? Theme.accent : Theme.ink)
                    }
                }
                .padding(10).frame(maxWidth: 520, alignment: .leading)
            }
        }
    }
}

/// "TEXT 13PT - +": the terminal size N, stepped like Cmd+- / Cmd+=.
struct FontControl: View {
    let store: Store

    var body: some View {
        HStack(spacing: 4) {
            Text("TEXT \(store.fontSize)PT").font(Theme.mono(11))
            step("−", .smaller, at: TerminalFontSize.range.lowerBound, help: "Smaller terminal text (Cmd+-)")
                .accessibilityLabel("Smaller text")
            step("+", .bigger, at: TerminalFontSize.range.upperBound, help: "Bigger terminal text (Cmd+=)")
                .accessibilityLabel("Bigger text")
        }
        .padding(.trailing, 8)
    }

    private func step(_ title: String, _ s: TerminalFontSize.Step, at end: Int, help: LocalizedStringKey) -> some View {
        Button { store.stepFont(s) } label: {
            Text(title).font(Theme.mono(11, .heavy)).frame(width: 16, height: 16)
                .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: 2))
        }
        .buttonStyle(.plain).help(help)
        // Muted at a clamp end: the click would do nothing.
        .foregroundStyle(store.fontSize == end ? Theme.mute : Theme.ink)
    }
}

/// Column header strip used by all three columns.
struct Header: View {
    let title: Text
    var trailing: String = ""
    /// Ink bar with paper text (manager and tile titles); red replaces ink for needs-you.
    var inverted = false
    var red = false

    /// `title` is looked up in Localizable.strings; `verbatim` is shown as is (file names).
    /// `trailing` is shown as is: pass `String(localized:)` for fixed text.
    init(title: LocalizedStringKey, trailing: String = "", inverted: Bool = false, red: Bool = false) {
        self.init(text: Text(title), trailing: trailing, inverted: inverted, red: red)
    }

    init(verbatim: String, trailing: String = "", inverted: Bool = false, red: Bool = false) {
        self.init(text: Text(verbatim: verbatim), trailing: trailing, inverted: inverted, red: red)
    }

    private init(text: Text, trailing: String, inverted: Bool, red: Bool) {
        title = text; self.trailing = trailing; self.inverted = inverted; self.red = red
    }

    var body: some View {
        HStack {
            title.font(Theme.mono(12, .heavy)).tracking(2)
            Spacer()
            Text(verbatim: trailing).font(Theme.mono(11))
        }
        .padding(.horizontal, 10).frame(height: 30)
        .foregroundStyle(inverted ? Theme.paper : Theme.ink)
        .background(inverted ? (red ? Theme.accent : Theme.ink) : Color.clear)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: Theme.line) }
        // One heading for VoiceOver (column and sheet titles), read with its status.
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(red ? "needs you" : "")
    }
}

/// Hosts a session's live terminal view. The same NSView instance moves between
/// the tile and the focused view, so the process and scrollback are never lost.
struct TerminalHost: NSViewRepresentable {
    let session: Session

    func makeNSView(context: Context) -> NSView {
        let box = DropBox()
        box.session = session
        session.host = box
        attach(to: box)
        return box
    }

    func updateNSView(_ box: NSView, context: Context) {
        // The font is not set here: Store.applyFonts sets it on every terminal at once.
        // Only the owner: on expand, SwiftUI still updates the outgoing tile's box after it made the
        // new one, and pulling the terminal back there left it in no window (empty expanded tile).
        if session.host === box, session.terminal.superview !== box { attach(to: box) }
    }

    private func attach(to box: NSView) {
        let t = session.terminal
        t.removeFromSuperview()
        t.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(t)
        NSLayoutConstraint.activate([
            t.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 4),
            t.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -4),
            t.topAnchor.constraint(equalTo: box.topAnchor, constant: 2),
            t.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -2),
        ])
    }
}

/// Drop target around a terminal: files, or raw image data (browser, Preview, screenshot
/// thumbnail), become a bracketed paste of their paths in that session. Never presses Enter.
final class DropBox: NSView {
    weak var session: Session?
    private static let types: [NSPasteboard.PasteboardType] = [.fileURL, .png, .tiff]

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes(Self.types)
        wantsLayer = true
        layer?.borderColor = NSColor(Theme.accent).cgColor
    }
    required init?(coder: NSCoder) { fatalError() }

    private func highlight(_ on: Bool) { layer?.borderWidth = on ? 4 : 0 }

    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { highlight(true); return .copy }
    override func draggingExited(_ s: NSDraggingInfo?) { highlight(false) }
    override func draggingEnded(_ s: NSDraggingInfo) { highlight(false) }

    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        highlight(false)
        let pb = s.draggingPasteboard
        var paths = (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []).map(\.path)
        if paths.isEmpty, let png = Self.pngData(pb), let f = Self.saveTemp(png) { paths = [f] }
        guard let text = dropPaste(paths), let session, session.isAlive else { return false }
        session.terminal.send(txt: text)
        return true
    }

    private static func pngData(_ pb: NSPasteboard) -> Data? {
        if let d = pb.data(forType: .png) { return d }
        guard let t = pb.data(forType: .tiff) else { return nil }
        return NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:])
    }

    static var dropDir: URL {
        let name = appEdition.supportDirName(isTest: ProcessInfo.processInfo.environment["BOSS_VAULT"] != nil)
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(name).appendingPathComponent("drops", isDirectory: true)
    }

    private static func saveTemp(_ png: Data) -> String? {
        let url = dropDir.appendingPathComponent("drop-\(UUID().uuidString.prefix(8)).png")
        do {
            try FileManager.default.createDirectory(at: dropDir, withIntermediateDirectories: true)
            try png.write(to: url)
            return url.path
        } catch {
            Log.error("drop: cannot save image: \(error)")
            DispatchQueue.main.async { BossApp.store.error = String(localized: "Image drop failed: could not save it to \(dropDir.path): \(error.localizedDescription)") }
            return nil
        }
    }

    /// Called at launch: raw-data drops older than a day go away.
    static func cleanup() {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: dropDir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let dated = files.compactMap { u in
            (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { (u.path, $0) }
        }
        for p in expiredDrops(dated, now: Date()) { try? fm.removeItem(atPath: p) }
    }
}


/// Drag handle on the manager/matrix separator: wide invisible hit area, resize cursor, a
/// down-pointing triangle grip at the top, double-click resets. AppKit so cursor and drag stay
/// stable while the view itself moves under the pointer.
struct DividerHandle: NSViewRepresentable {
    let width: Double
    let windowWidth: Double
    let set: (Double) -> Void

    func makeNSView(context: Context) -> DividerNSView { DividerNSView() }
    func updateNSView(_ v: DividerNSView, context: Context) {
        v.width = width; v.windowWidth = windowWidth; v.set = set
    }
}

final class DividerNSView: NSView {
    var width = ManagerWidth.standard, windowWidth = 1500.0, set: (Double) -> Void = { _ in }
    private var startX = 0.0, startWidth = 0.0

    override var isFlipped: Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
    override func mouseDown(with e: NSEvent) {
        if e.clickCount == 2 { set(ManagerWidth.standard); return }
        startX = NSEvent.mouseLocation.x; startWidth = width
    }
    override func mouseDragged(with e: NSEvent) {
        set(ManagerWidth.clamp(startWidth + NSEvent.mouseLocation.x - startX, window: windowWidth))
    }
    override func draw(_ r: NSRect) {
        // One down-pointing triangle at the top of the line, hanging from the title bars' bottom
        // border (Header is 30 high), sized like the title-bar Notches.
        let c = bounds.midX, w = Double(Notches.width), top = 30.0
        NSColor(Theme.border).setFill()
        let p = NSBezierPath()
        p.move(to: NSPoint(x: c - w, y: top))
        p.line(to: NSPoint(x: c + w, y: top))
        p.line(to: NSPoint(x: c, y: top + w))
        p.fill()
    }
}
