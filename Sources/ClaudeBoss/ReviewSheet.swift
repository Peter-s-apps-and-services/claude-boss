import AppKit
import SwiftUI
import BossCore

/// The real home folder, from the user database: CFFIXED_USER_HOME (test instances)
/// must not widen or move what counts as "inside home" for opening files.
let realHome: String = {
    if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir { return String(cString: dir) }
    return NSHomeDirectory()
}()

/// `/Users/x/.claude-personal` -> `~/.claude-personal`, for labels.
func tildePath(_ p: String) -> String { p.hasPrefix(realHome + "/") ? "~" + p.dropFirst(realHome.count) : p }

extension Store {
    func unreviewedCount(_ t: TaskItem) -> Int { reviewChipCount(t.status, t.team.flatMap { unreviewed[$0] }) }

    /// Counts unchecked review items in every task's team log. Read fresh each tick:
    /// teams append to their logs all day. The reads run off the main thread (an iCloud
    /// placeholder can stall a read); one scan at a time, a call during a scan reruns after it.
    /// ponytail: re-reads every log on each Logs/ change and the 45 s fallback tick (a few dozen small files); add an mtime cache if Logs/ grows large.
    func scanReviews() {
        guard !reviewScan.running else { reviewScan.again = true; return }
        reviewScan.running = true
        let (p, items, names) = (files.paths, tasks.items, teams.map(\.spec.name))
        Task.detached(priority: .utility) {
            let (counts, notes) = countUnreviewed(items, p)
            let plans = readPlans(names, p)
            await MainActor.run {
                if counts != self.unreviewed { self.unreviewed = counts }
                if notes != self.reviewNotes { self.reviewNotes = notes }
                self.reviewsScanned = true
                let history = advancePlanHistories(self.planHistory, old: self.plans, new: plans, names: names, now: Date())
                if history != self.planHistory { self.planHistory = history }
                if plans != self.plans { self.plans = plans }
                reviewScan.running = false
                if reviewScan.again { reviewScan.again = false; self.scanReviews() }
            }
        }
    }
}

/// Scan state lives here, not on Store (stored properties cannot go in an extension).
@MainActor private var reviewScan = (running: false, again: false)

/// Each team's plan from Logs/<session name>.md (the name already carries the test prefix).
private func readPlans(_ names: [String], _ p: BossPaths) -> [String: PlanProgress] {
    var out: [String: PlanProgress] = [:]
    for name in names where !name.contains("/") && !name.hasPrefix(".") {
        if let text = try? String(contentsOfFile: p.logs + "/" + name + ".md", encoding: .utf8),
           let plan = parsePlan(text) { out[name] = plan }
    }
    return out
}

/// The file reads behind `scanReviews`; runs off the main actor.
/// Also each team's first open note (the NEEDS YOU window's TO READ headline).
private func countUnreviewed(_ items: [TaskItem], _ p: BossPaths) -> ([String: ReviewCount], [String: String]) {
    var counts: [String: ReviewCount] = [:]
    var notes: [String: String] = [:]
    for team in Set(items.compactMap(\.team)) {
        guard let path = taskLogPath(team: team, p),
              let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
        let open = parseReview(text, user: p.user, home: realHome).filter { isReviewable($0.path, home: realHome) }
        let n = ReviewCount(open, user: p.user)
        if n.open > 0 { counts[team] = n }
        if let first = open.first(where: { !$0.reviewed && !$0.note.isEmpty }) { notes[team] = first.note }
    }
    return (counts, notes)
}

extension Catalog {
    /// Opens the REVIEW sheet: the items under "## For <user> to review" in the task's log.
    func showReview(_ task: TaskItem, paths: BossPaths) {
        self.paths = paths
        reviewItem = task
        reviewError = ""
        commentRow = nil
        reviewComments = commentsFile.map(loadReviewComments) ?? [:]
        reloadReview(task, paths)
        open = .review
    }

    /// After `boss review skip` changed a log: the open REVIEW sheet shows the new state.
    func reloadOpenReview(changed: Set<String>) {
        if open == .review || open == .reviewDoc, changed.contains(reviewPath), let t = reviewItem, let p = paths { reloadReview(t, p) }
    }

    private func reloadReview(_ task: TaskItem, _ paths: BossPaths) {
        reviewSelected = []
        if case .text(let path, let text) = loadTaskLog(task, paths) {
            reviewPath = path
            reviewItems = parseReview(text, user: paths.user, home: realHome)
        } else {
            reviewPath = ""
            reviewItems = []
            reviewError = String(localized: "cannot read the team log")
        }
    }

    /// Opens a file with its default app, a folder in Finder. Executables and packages
    /// are only revealed in Finder; anything outside home or missing is left alone.
    func openReview(_ item: ReviewItem) {
        switch reviewTarget(item.path, home: realHome) {
        case .open(let p): NSWorkspace.shared.open(URL(fileURLWithPath: p))
        case .executable(let p): NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)])
        case .outsideHome, .missing: break
        }
    }

    /// A row click: Markdown / text documents open in the in-app sheet, the rest as `openReview`.
    func showReviewItem(_ item: ReviewItem) {
        guard case .open(let p) = reviewTarget(item.path, home: realHome), isTextDoc(p) else { return openReview(item) }
        if commentRow != item.line { commentDraft = "" }   // a half-typed note follows only its own item
        commentRow = nil
        reviewDoc = item
        reviewDocText = readCapped(p)
        open = .reviewDoc
    }

    /// The first 128 KB (MarkdownView lays out every block eagerly: thousands of blocks stall the sheet), decoded leniently (a stray non-UTF-8 byte must not hide the file).
    /// Nil when unreadable: usually macOS privacy (Downloads) not granted to this build.
    private func readCapped(_ path: String) -> String? {
        let cap = 128 * 1024
        guard let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        guard let data = try? h.read(upToCount: cap + 1) else { return nil }
        let text = String(decoding: data.prefix(cap), as: UTF8.self)
        return data.count > cap ? text + "\n\n---\n\n" + String(localized: "*Shown: the first 128 KB. OPEN IN APP for the rest.*") : text
    }

    /// SEND on a comment box: delivers the draft about `item` to the team that listed it
    /// (or the manager), then keeps it in the item's short history. A failed send keeps the draft.
    func sendComment(_ item: ReviewItem) {
        guard let team = reviewItem?.team, typedAnswer(commentDraft) != nil else { return }
        guard let to = sendReviewComment(team, item.path, commentDraft) else {
            reviewError = String(localized: "not sent: neither the team nor the manager is running")
            return
        }
        addReviewComment(ReviewComment(text: typedAnswer(commentDraft)!, to: to, at: .now), path: item.path, to: &reviewComments)
        if let url = commentsFile { try? saveReviewComments(reviewComments, to: url) }   // ponytail: history is a convenience; a failed save only loses it
        commentDraft = ""
        reviewError = String(localized: "sent to \(to)")
    }

    /// Flips the item's `- [ ]` to `- [x]` in the log. Re-reads the file first and refuses
    /// when that line changed since the sheet loaded it (other lines may change: teams append).
    func markReviewed(_ item: ReviewItem) {
        guard let task = reviewItem, let paths, reviewPath.hasPrefix(paths.logs + "/") else { return }
        do {
            // In place, not an atomic rename: a team's concurrent `>>` append survives (Q27).
            guard try rewriteInPlace(reviewPath, { BossCore.markReviewed($0, item) }) else {
                reviewError = String(localized: "log changed on disk; list reloaded, try again")
                reloadReview(task, paths)
                return
            }
            reviewError = ""
        } catch {
            reviewError = String(localized: "save failed: \(error.localizedDescription)")
        }
        reloadReview(task, paths)
        BossApp.store.scanReviews()
    }
}

extension Catalog {
    /// SKIP (the selected waiting rows to `[-]`) or UNSKIP (back to `[ ]`): one in-place write, all or none.
    func skipReview(_ items: [ReviewItem], skip: Bool) {
        guard !items.isEmpty, let task = reviewItem, let paths, reviewPath.hasPrefix(paths.logs + "/") else { return }
        do {
            guard try rewriteInPlace(reviewPath, { markSkipped($0, items, skip: skip) }) else {
                reviewError = String(localized: "log changed on disk; list reloaded, try again")
                reloadReview(task, paths)
                return
            }
            reviewError = ""
        } catch {
            reviewError = String(localized: "save failed: \(error.localizedDescription)")
        }
        reloadReview(task, paths)
        BossApp.store.scanReviews()
    }
}

/// REVIEW on a task: documents the team left for the user. Click an item to open it.
struct ReviewSheet: View {
    let catalog: Catalog
    let task: TaskItem

    var body: some View {
        // Only items a click opens are listed and counted; the rest sit in a collapsed footer.
        let openable = catalog.reviewItems.filter { isReviewable($0.path, home: realHome) }
        let hidden = catalog.reviewItems.filter { !isReviewable($0.path, home: realHome) }
        let waiting = openable.filter { !$0.reviewed }
        VStack(spacing: 0) {
            Header(verbatim: String(localized: "TASK \(task.ref) · REVIEW \(waiting.count)"), trailing: task.team ?? "")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text(task.title).font(Theme.mono(13, .bold)).padding(10)
                    if openable.isEmpty {
                        Text("Nothing to open under \"## For \(catalog.paths?.user ?? "you") to review\".")
                            .font(Theme.mono(12)).foregroundStyle(Theme.mute).padding(10)
                    }
                    if waiting.count > 1 {
                        let all = waiting.allSatisfy { catalog.reviewSelected.contains($0.line) }
                        Toggle("select all waiting (\(waiting.count))", isOn: Binding(get: { all }, set: {
                            catalog.reviewSelected = $0 ? Set(waiting.map(\.line)) : []
                        })).toggleStyle(BoxToggleStyle()).font(Theme.mono(10)).padding(.horizontal, 10).padding(.bottom, 4)
                    }
                    // Waiting first, reviewed after, skipped last: the sheet is a to-do list.
                    ForEach(waiting + openable.filter { $0.reviewed && !$0.skipped } + openable.filter(\.skipped)) { item in
                        ReviewRow(item: item, catalog: catalog)
                    }
                    if !hidden.isEmpty {
                        Button { catalog.reviewHiddenOpen.toggle() } label: {
                            Text("\(catalog.reviewHiddenOpen ? "▾" : "▸") NOT REVIEWABLE (\(hidden.count))")
                                .font(Theme.mono(10, .heavy)).foregroundStyle(Theme.mute)
                                .padding(10).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain).help("Missing, outside your home folder, or executable: not opened (executables reveal in Finder)")
                        .accessibilityLabel("Not reviewable, \(hidden.count)")
                        .accessibilityValue(catalog.reviewHiddenOpen ? "expanded" : "collapsed")
                        if catalog.reviewHiddenOpen {
                            ForEach(hidden) { ReviewRow(item: $0, catalog: catalog) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .themedScroller()
            }
            Rectangle().fill(Theme.border).frame(height: Theme.line)
            HStack(spacing: 8) {
                Text(catalog.reviewError).font(Theme.mono(10, .bold)).foregroundStyle(Theme.accent).lineLimit(2)
                Spacer()
                if let p = catalog.paths {
                    BlockButton(title: "OPEN LOG") { catalog.showLog(task, paths: p) }.frame(width: 80)
                }
                let picked = waiting.filter { catalog.reviewSelected.contains($0.line) }
                BlockButton(title: picked.isEmpty ? "SKIP" : "SKIP \(picked.count)") { catalog.skipReview(picked, skip: true) }.frame(width: 80)
                    .disabled(picked.isEmpty)
                    .help("Take the selected items out of REVIEW without marking them reviewed")
                BlockButton(title: "OPEN ALL") { waiting.forEach(catalog.openReview) }.frame(width: 80)
                    .disabled(waiting.isEmpty)
                BlockButton(title: "CLOSE", filled: true) { catalog.open = nil }.frame(width: 80)
                    .keyboardShortcut(.cancelAction)
            }.padding(10)
        }
        .sheetFrame(720, 560)
        .background(Theme.paper)
        .foregroundStyle(Theme.ink)
    }
}

private struct ReviewRow: View {
    let item: ReviewItem
    let catalog: Catalog

    var body: some View {
        let target = reviewTarget(item.path, home: realHome)
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                if !item.reviewed, case .open = target {
                    Toggle(isOn: Binding(get: { catalog.reviewSelected.contains(item.line) }, set: {
                        if $0 { catalog.reviewSelected.insert(item.line) } else { catalog.reviewSelected.remove(item.line) }
                    })) { EmptyView() }
                    .toggleStyle(BoxToggleStyle()).help("Select for SKIP")
                    .accessibilityLabel("Select \((item.path as NSString).lastPathComponent) for skip")
                } else {
                    Color.clear.frame(width: 20, height: 1)   // the select column's width: thumbnails stay aligned
                }
                Button { catalog.showReviewItem(item) } label: {
                    HStack(alignment: .top, spacing: 10) {
                        thumbnail(target).frame(width: 64, height: 64)
                        VStack(alignment: .leading, spacing: 3) {
                            Text((item.path as NSString).lastPathComponent).font(Theme.mono(12, .heavy)).lineLimit(1)
                            if !item.note.isEmpty {
                                Text(item.note).font(Theme.mono(11)).fixedSize(horizontal: false, vertical: true)
                            }
                            Text(status(target)).font(Theme.mono(10, isProblem(target) ? .bold : .regular))
                                .foregroundStyle(isProblem(target) ? Theme.accent : Theme.mute)
                            Text(item.path).font(Theme.mono(9)).foregroundStyle(Theme.mute)
                                .lineLimit(1).truncationMode(.middle)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(item.path)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Open \((item.path as NSString).lastPathComponent)")
                .accessibilityValue([item.note, status(target), item.skipped ? String(localized: "skipped") : item.reviewed ? String(localized: "reviewed") : ""].filter { !$0.isEmpty }.joined(separator: ", "))
                VStack(alignment: .trailing, spacing: 6) {
                    if item.skipped {
                        Text("skipped").font(Theme.mono(10, .bold))
                        BlockButton(title: "UNSKIP") { catalog.skipReview([item], skip: false) }.frame(width: 70)
                            .help("Put it back in REVIEW")
                    } else {
                        Toggle("reviewed", isOn: Binding(get: { item.reviewed }, set: { if $0 { catalog.markReviewed(item) } }))
                            .toggleStyle(BoxToggleStyle()).font(Theme.mono(10)).disabled(item.reviewed)
                    }
                    let n = catalog.reviewComments[item.path]?.count ?? 0
                    BlockButton(title: catalog.commentRow == item.line ? "▾ NOTE" : (n > 0 ? "NOTE \(n)" : "NOTE")) {
                        if catalog.commentRow != item.line { catalog.commentDraft = "" }
                        catalog.commentRow = catalog.commentRow == item.line ? nil : item.line
                    }.frame(width: 70).help("Send a note about this item to the team that listed it")
                    .accessibilityLabel(n > 0 ? "Note, \(n) sent" : "Note")
                    .accessibilityValue(catalog.commentRow == item.line ? "open" : "")
                }
            }
            .padding(10)
            .opacity(item.reviewed ? 0.5 : 1)
            .background(catalog.reviewSelected.contains(item.line) ? Theme.ink.opacity(0.08) : Color.clear)
            if catalog.commentRow == item.line {
                CommentBox(item: item, catalog: catalog).padding(.horizontal, 10).padding(.bottom, 10)
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.rule).frame(height: 1) }
    }

    private func isProblem(_ t: ReviewTarget) -> Bool {
        if case .open = t { return false }
        return true
    }

    private func status(_ t: ReviewTarget) -> String {
        switch t {
        case .missing: return String(localized: "missing")
        case .outsideHome(let p): return String(localized: "not opened: outside your home folder (\(p))")
        case .executable: return String(localized: "not opened: executable. Click to reveal in Finder")
        case .open(let p):
            // Exists but unreadable: usually macOS privacy (Downloads, Desktop) not granted to this build.
            guard FileManager.default.isReadableFile(atPath: p),
                  let a = try? FileManager.default.attributesOfItem(atPath: p) else {
                return String(localized: "can't read (permission?). Click still opens it in its own app")
            }
            let when = (a[.modificationDate] as? Date).map { $0.formatted(date: .abbreviated, time: .shortened) } ?? ""
            if a[.type] as? FileAttributeType == .typeDirectory {
                let n = (try? FileManager.default.contentsOfDirectory(atPath: p).filter { !$0.hasPrefix(".") }.count)
                    .map { String(localized: "\($0) items") } ?? String(localized: "can't list (permission?)")
                return String(localized: "folder · \(n) · \(when)")
            }
            let size = ByteCountFormatter.string(fromByteCount: (a[.size] as? Int64) ?? 0, countStyle: .file)
            return "\(size) · \(when)"
        }
    }

    @ViewBuilder private func thumbnail(_ t: ReviewTarget) -> some View {
        if case .open(let p) = t {
            // ponytail: decodes the full image per render; fine for a handful of screenshots.
            let image = isImageFile(p) ? NSImage(contentsOfFile: p) : nil
            Image(nsImage: image ?? NSWorkspace.shared.icon(forFile: p))
                .resizable().aspectRatio(contentMode: .fit)
                .overlay(Rectangle().stroke(Theme.border, lineWidth: 1))
        } else {
            Rectangle().strokeBorder(Theme.accent, lineWidth: 2)
        }
    }
}

/// A Markdown / text review document rendered in the app, with its standalone images.
struct ReviewDocSheet: View {
    let catalog: Catalog
    let item: ReviewItem

    var body: some View {
        // The held item goes stale after MARK REVIEWED (raw line changed): look it up again by line.
        let current = catalog.reviewItems.first { $0.line == item.line && $0.path == item.path } ?? item
        let target = reviewTarget(item.path, home: realHome)
        let resolved: String? = { if case .open(let p) = target { return p }; return nil }()
        VStack(spacing: 0) {
            Header(verbatim: (item.path as NSString).lastPathComponent, trailing: current.skipped ? String(localized: "SKIPPED") : current.reviewed ? String(localized: "REVIEWED") : "")
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if !item.note.isEmpty {
                        Text(item.note).font(Theme.mono(11)).foregroundStyle(Theme.mute)
                    }
                    if let text = catalog.reviewDocText, let resolved {
                        let plain = (resolved as NSString).pathExtension.lowercased() == "txt"
                        let segs = plain ? [DocSegment.text(text)]
                            : splitDocImages(text, dir: (resolved as NSString).deletingLastPathComponent, home: realHome)
                        ForEach(Array(segs.enumerated()), id: \.offset) { _, seg in segment(seg, plain: plain) }
                    } else {
                        Text("Can't read this file here (permission?). OPEN IN APP still works.")
                            .font(Theme.mono(12, .bold)).foregroundStyle(Theme.accent)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .themedScroller()
            }
            // Team-written links: only web and mail go to the system. A file:// link could
            // otherwise launch a script past reviewTarget's executable check.
            .environment(\.openURL, OpenURLAction { url in
                ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") ? .systemAction(url) : .discarded
            })
            Rectangle().fill(Theme.border).frame(height: Theme.line)
            CommentBox(item: item, catalog: catalog).padding(10)
            Rectangle().fill(Theme.border).frame(height: Theme.line)
            HStack(spacing: 8) {
                Text(catalog.reviewError).font(Theme.mono(10, .bold)).foregroundStyle(Theme.accent).lineLimit(2)
                Spacer()
                BlockButton(title: "◂ REVIEW") { catalog.open = .review }.frame(width: 90)
                    .accessibilityLabel("Back to review list")
                BlockButton(title: "OPEN IN APP") { catalog.openReview(item) }.frame(width: 100)
                BlockButton(title: current.skipped ? "SKIPPED" : current.reviewed ? "REVIEWED" : "MARK REVIEWED") {
                    catalog.markReviewed(current)
                }.frame(width: 120).disabled(current.reviewed)
                BlockButton(title: "CLOSE", filled: true) { catalog.open = nil }.frame(width: 80)
                    .keyboardShortcut(.cancelAction)
            }.padding(10)
        }
        .sheetFrame(760, 620)
        .background(Theme.paper)
        .foregroundStyle(Theme.ink)
    }

    @ViewBuilder private func segment(_ s: DocSegment, plain: Bool) -> some View {
        switch s {
        case .text(let t):
            if plain {
                Text(t).font(Theme.mono(12)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            } else {
                MarkdownView(text: t)
            }
        case .image(let alt, let path):
            // ponytail: decodes each image on render; fine for the few screenshots a doc embeds.
            if let path, let img = NSImage(contentsOfFile: path) {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
                    .frame(maxWidth: min(img.size.width, MarkdownView.readableWidth), alignment: .leading)
                    .overlay(Rectangle().stroke(Theme.border, lineWidth: 1))
                    .help(alt)
                    .accessibilityLabel(alt.isEmpty ? String(localized: "Image") : alt)
            } else {
                Text("[image: \(alt.isEmpty ? String(localized: "not shown") : alt)]").font(Theme.mono(11)).foregroundStyle(Theme.mute)
            }
        }
    }
}

/// A note about one review item for the team that listed it. Cmd+Enter or SEND delivers it;
/// the item's last few sent notes show above the box.
struct CommentBox: View {
    let item: ReviewItem
    let catalog: Catalog

    var body: some View {
        let history = catalog.reviewComments[item.path] ?? []
        let team = catalog.reviewItem?.team ?? String(localized: "the team")
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(history.enumerated()), id: \.offset) { _, c in
                Text("\(c.at.formatted(date: .abbreviated, time: .shortened)) → \(c.to): \(c.text)")
                    .font(Theme.mono(10)).foregroundStyle(Theme.mute).fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextEditor(text: Binding(get: { catalog.commentDraft }, set: { catalog.commentDraft = $0 }))
                    .font(Theme.mono(12)).scrollContentBackground(.hidden).padding(4)
                    .frame(height: 54)
                    .overlay(Rectangle().stroke(Theme.border, lineWidth: Theme.line))
                    .accessibilityLabel("Note for \(team)")
                    .overlay(alignment: .topLeading) {
                        if catalog.commentDraft.isEmpty {
                            Text("Note for \(team) about this item…").font(Theme.mono(12)).foregroundStyle(Theme.mute)
                                .padding(.leading, 9).padding(.top, 4).allowsHitTesting(false)
                        }
                    }
                BlockButton(title: "SEND ⌘↵", filled: true) { catalog.sendComment(item) }.frame(width: 90)
                    .accessibilityLabel("Send note")
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(typedAnswer(catalog.commentDraft) == nil)
            }
        }
    }
}
