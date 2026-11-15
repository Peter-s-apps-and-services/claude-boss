import AppKit
import SwiftUI
import UniformTypeIdentifiers
import BossCore

/// FROM A PICTURE: the user drops or chooses an image, a one-shot `claude -p` (cheap model,
/// Read only, confined to a private temp dir holding a downscaled copy) suggests a light and a
/// dark palette, BossCore checks and fixes contrast, and the suggestion is previewed live.
@MainActor @Observable
final class PhotoPaletteModel {
    static let shared = PhotoPaletteModel()
    nonisolated static let model = "haiku"
    nonisolated static let timeout: TimeInterval = 90

    var image: URL?
    var running = false
    var error: String?
    var suggestion: PhotoSuggestion?
    var showDark = false
    var presetName = ""
    var saveToTaste = false
    var note: String?
    /// The palette before the preview, restored by CANCEL. Non-nil while previewing.
    private var before: Palette?

    var shown: Palette? { suggestion.map { showDark ? $0.dark : $0.light } }

    func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        pick(url)
    }

    func pick(_ url: URL) {
        image = url
        note = nil
        run()
    }

    func run() {
        guard let image, !running else { return }
        running = true
        error = nil
        Task.detached {
            let result = Self.suggest(image)
            await MainActor.run { self.finish(result) }
        }
    }

    private func finish(_ result: Result<PhotoSuggestion, Error>) {
        running = false
        switch result {
        case .success(let s):
            suggestion = s
            presetName = s.name
            showDark = ThemeStore.shared.palette.isDark
            preview()
        case .failure(let e):
            error = (e as? PhotoPaletteError)?.description ?? e.localizedDescription
        }
    }

    func setDark(_ dark: Bool) { showDark = dark; preview() }

    /// The whole app (chrome and terminals) is the preview: ThemeStore follows live.
    private func preview() {
        guard let shown else { return }
        if before == nil { before = ThemeStore.shared.palette }
        ThemeStore.shared.palette = shown
    }

    func apply() {
        guard let s = suggestion, let shown else { return }
        if saveToTaste {
            do { note = try saveTaste(s) } catch { self.error = "Save to Taste failed: \(error.localizedDescription)"; return }
        }
        ThemeStore.shared.palette = shown
        reset()
    }

    func cancel() {
        if let before { ThemeStore.shared.palette = before }
        reset()
        image = nil
    }

    func savePreset() {
        guard let shown else { return }
        let name = presetName.trimmingCharacters(in: .whitespaces).uppercased()
        guard !name.isEmpty else { return }
        ThemeStore.shared.savePreset(NamedPalette(name: name, palette: shown))
        note = "Saved preset \(name)"
    }

    /// DONE while previewing keeps the preview, like editing a picker; forget CANCEL's palette.
    func keep() { reset(); image = nil }

    private func reset() {
        before = nil
        suggestion = nil
        error = nil
    }

    // MARK: claude

    /// Only the downscaled copy leaves this machine: the original stays where it is, and
    /// the run can read nothing but its own temp dir (--restricted, --tools Read).
    nonisolated static func suggest(_ image: URL) -> Result<PhotoSuggestion, Error> {
        let fm = FileManager.default
        let dir = NSTemporaryDirectory() + "boss-photo-\(UUID().uuidString)"
        do {
            try fm.createDirectory(atPath: dir, withIntermediateDirectories: false,
                                   attributes: [.posixPermissions: 0o700])
        } catch { return .failure(error) }
        defer { try? fm.removeItem(atPath: dir) }
        guard let png = downscaled(image, maxSide: 768) else { return .failure(fail("Cannot read that picture.")) }
        guard fm.createFile(atPath: dir + "/photo.png", contents: png, attributes: [.posixPermissions: 0o600]) else {
            return .failure(fail("Cannot write the temp copy."))
        }
        let wrapped = shellWrapped([
            "-p", PhotoPalette.prompt(file: "photo.png"),
            "--model", model, "--restricted", "--strict-mcp-config", "--tools", "Read",
            "--disable-slash-commands", "--no-session-persistence",
            "--output-format", "json", "--json-schema", PhotoPalette.schema,
        ], edition: appEdition)
        let out = dir + "/out.json"
        fm.createFile(atPath: out, contents: nil)
        guard let h = FileHandle(forWritingAtPath: out) else { return .failure(fail("Cannot write the temp output.")) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: wrapped.exe)
        p.arguments = wrapped.args
        // appEdition decides the account (work, Home, or the test instance's own dir).
        var env = ProcessInfo.processInfo.environment.filter { k, _ in
            k != "CLAUDECODE" && k != "CLAUDE_CONFIG_DIR" && !k.hasPrefix("CLAUDE_CODE_") && !k.hasPrefix("BOSS_")
        }
        appEdition.apply(to: &env)
        p.environment = env
        p.currentDirectoryURL = URL(fileURLWithPath: dir)
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = h
        p.standardError = FileHandle.nullDevice   // zsh -i chatter without a tty
        do { try p.run() } catch { return .failure(error) }
        let timedOut = TimeoutFlag()
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
            if p.isRunning { timedOut.value = true; p.terminate() }
        }
        p.waitUntilExit()
        try? h.close()
        if timedOut.value { return .failure(fail("Claude did not answer within \(Int(timeout))s. Try again.")) }
        let data = fm.contents(atPath: out) ?? Data()
        do { return .success(try PhotoPalette.parse(data)) } catch {
            if data.isEmpty { return .failure(fail("claude exited \(p.terminationStatus) with no output. Is it logged in?")) }
            return .failure(error)
        }
    }

    /// PNG re-encode at most `maxSide` px: cheaper tokens, and EXIF/GPS metadata is dropped.
    nonisolated static func downscaled(_ url: URL, maxSide: CGFloat) -> Data? {
        guard let src = NSImage(contentsOf: url), let cg = src.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let scale = min(1, maxSide / max(w, h))
        let size = NSSize(width: (w * scale).rounded(), height: (h * scale).rounded())
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.cgContext.draw(cg, in: CGRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    nonisolated private static func fail(_ s: String) -> NSError {
        NSError(domain: "ClaudeBoss", code: 1, userInfo: [NSLocalizedDescriptionKey: s])
    }

    // MARK: Taste

    /// Only when SAVE TO TASTE is ticked: the original picture into Taste/images and an entry
    /// with both variants' core colors at the end of Taste.md.
    private func saveTaste(_ s: PhotoSuggestion) throws -> String {
        guard let image else { throw Self.fail("No picture.") }
        // The workspace's Taste folder if there is one (Home starter), else the vault's.
        let paths = BossApp.store.files.paths
        // Never create one: a stray new Taste folder would hide the entry from the user.
        guard let dir = [paths.root + "/Taste", paths.vault + "/Taste"].first(where: { FileManager.default.fileExists(atPath: $0) })
        else { throw Self.fail("No Taste folder found in the workspace or vault.") }
        let taste = URL(fileURLWithPath: dir)
        let images = taste.appendingPathComponent("images")
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        let day = String(ISO8601DateFormatter().string(from: Date()).prefix(10))
        let slug = s.name.lowercased().split(separator: " ").joined(separator: "-")
        var file = "\(day)-palette-\(slug).\(image.pathExtension.lowercased())"
        var n = 2
        while FileManager.default.fileExists(atPath: images.appendingPathComponent(file).path) {
            file = "\(day)-palette-\(slug)-\(n).\(image.pathExtension.lowercased())"; n += 1
        }
        try FileManager.default.copyItem(at: image, to: images.appendingPathComponent(file))
        func line(_ p: Palette) -> String {
            "paper \(p.paper.hex), ink \(p.ink.hex), mute \(p.mute.hex), border \(p.border.hex), accent \(p.accent.hex), message \(p.message.hex)"
        }
        let entry = "\n### \(day) · Photo palette \(s.name)\n![[images/\(file)]]\nClaude Boss palette suggested from this picture.\n- Light: \(line(s.light))\n- Dark: \(line(s.dark))\n"
        let md = taste.appendingPathComponent("Taste.md")
        if let h = try? FileHandle(forWritingTo: md) {
            defer { try? h.close() }
            try h.seekToEnd()
            try h.write(contentsOf: Data(entry.utf8))
        } else {
            try Data(("# Taste\n" + entry).utf8).write(to: md)
        }
        return "Saved to Taste: images/\(file)"
    }
}

private final class TimeoutFlag: @unchecked Sendable { var value = false }

/// The FROM A PICTURE section of the COLORS sheet.
struct PhotoPaletteSection: View {
    let model: PhotoPaletteModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("FROM A PICTURE").font(Theme.mono(11, .heavy)).tracking(2)
            dropZone
            if let error = model.error {
                Text(verbatim: error).font(Theme.mono(11, .heavy)).foregroundStyle(Theme.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let s = model.suggestion, let p = model.shown { suggestion(s, p) }
            if let note = model.note {
                Text(verbatim: note).font(Theme.mono(10)).foregroundStyle(Theme.mute)
            }
        }
    }

    private var dropZone: some View {
        HStack(spacing: 10) {
            if let url = model.image, let img = NSImage(contentsOf: url) {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 64, height: 64).clipped()
                    .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: Theme.line))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(model.running ? "CLAUDE IS LOOKING…" : "DROP A PICTURE HERE")
                    .font(Theme.mono(11, .heavy))
                Text("Only a small copy is sent, to \(PhotoPaletteModel.model). Text is checked for 7:1 contrast.")
                    .font(Theme.mono(10)).foregroundStyle(Theme.mute)
            }
            Spacer()
            if model.running { ProgressView().controlSize(.small) }
            BlockButton(title: "CHOOSE…") { model.choose() }.frame(width: 90).disabled(model.running)
        }
        .padding(10)
        .overlay(Rectangle().strokeBorder(Theme.border, style: StrokeStyle(lineWidth: Theme.line, dash: [6, 4])))
        .contentShape(Rectangle())
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, !model.running else { return false }
            model.pick(url)
            return true
        }
    }

    private func suggestion(_ s: PhotoSuggestion, _ p: Palette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(verbatim: "SUGGESTED: \(s.name)").font(Theme.mono(11, .heavy))
                Text("· PREVIEWING LIVE").font(Theme.mono(10)).foregroundStyle(Theme.mute)
                Spacer()
                BlockButton(title: "LIGHT", filled: !model.showDark) { model.setDark(false) }.frame(width: 64)
                BlockButton(title: "DARK", filled: model.showDark) { model.setDark(true) }.frame(width: 64)
            }
            HStack(spacing: 0) {
                ForEach(Array(([p.paper, p.ink, p.mute, p.border, p.accent, p.message] + p.chromatic).enumerated()), id: \.offset) { _, c in
                    Rectangle().fill(Theme.color(c)).frame(height: 22)
                }
            }
            .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: Theme.line))
            ForEach(showFixes(s), id: \.self) { fix in
                Text(verbatim: "fixed · " + fix).font(Theme.mono(10)).foregroundStyle(Theme.mute)
            }
            HStack(spacing: 8) {
                TextField("Preset name", text: Binding(get: { model.presetName }, set: { model.presetName = $0 }))
                    .textFieldStyle(.plain).font(Theme.mono(11)).padding(.horizontal, 6).frame(height: 24)
                    .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: Theme.line))
                BlockButton(title: "SAVE AS PRESET") { model.savePreset() }.frame(width: 130)
            }
            Toggle(isOn: Binding(get: { model.saveToTaste }, set: { model.saveToTaste = $0 })) {
                Text("ALSO SAVE PICTURE + PALETTE TO TASTE ON APPLY").font(Theme.mono(10, .heavy))
            }.toggleStyle(.checkbox)
            HStack(spacing: 8) {
                BlockButton(title: "CANCEL") { model.cancel() }.frame(width: 90)
                BlockButton(title: "TRY AGAIN") { model.run() }.frame(width: 100).disabled(model.running)
                Spacer()
                BlockButton(title: "APPLY", filled: true) { model.apply() }.frame(width: 90)
            }
        }
        .padding(10)
        .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: Theme.line))
    }

    private func showFixes(_ s: PhotoSuggestion) -> [String] {
        let prefix = model.showDark ? "Dark: " : "Light: "
        return s.fixes.filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
    }
}
