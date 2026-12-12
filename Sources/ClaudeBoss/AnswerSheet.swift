import SwiftUI
import BossCore

/// ANSWER sheet, for a [?] task or a `boss ask` question (then `task` is the linked task, if any).
/// Task: the waiting text as the question, the team log's "## Question for <user>" block as
/// context and quick answers; SEND types "[BOSS] ANSWER task n "title": ...". A task waiting on someone
/// else gets RESUME only. Question: SEND types "[BOSS] ANSWER Q<id>: ..." and unpins it.
struct AnswerSheet: View {
    let catalog: Catalog
    let task: TaskItem?
    let ask: OpenQuestion?

    var body: some View {
        let user = catalog.paths?.user ?? "you"
        let waiting = ask == nil ? task?.waiting : nil
        // No waiting field at all: still answerable, the manager decides what it means.
        let forUser = waiting == nil || waiting!.who.lowercased() == user.lowercased()
        let who = waiting?.who ?? user
        let headline = ask?.question ?? waiting?.what ?? ""
        let body = ask == nil ? catalog.question?.body ?? "" : ""
        let options = ask?.options ?? catalog.question?.options ?? []
        let title: String = ask.map { q in String(localized: "Q\(q.id) · QUESTION FOR YOU") }
            ?? String(localized: "TASK \(task?.ref ?? "?") · ANSWER")
        VStack(alignment: .leading, spacing: 0) {
            Header(verbatim: title, trailing: task?.team ?? "")
            VStack(alignment: .leading, spacing: 10) {
                if let t = task {
                    (ask == nil ? Text(verbatim: t.title) : Text("Task \(t.ref): \(t.title)")).font(Theme.mono(13, .bold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("WAITING ON: \(who.uppercased())").font(Theme.mono(11, .heavy))
                    .foregroundStyle(forUser ? Theme.accent : Theme.mute)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let q = ask, q.asked != nil || q.note != nil { FollowupBlock(asked: q.asked, note: q.note, followup: q.followup != nil) }
                        // The question box hugs its text; the whole column scrolls when it is long.
                        VStack(alignment: .leading, spacing: 10) {
                            if !headline.isEmpty {
                                Text(headline).font(Theme.prose(17, .bold)).textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if !body.isEmpty { MarkdownView(text: body) }
                            if headline.isEmpty && body.isEmpty {
                                Text("No question written down. Ask \(catalog.paths?.managerName ?? "mgr") what this task waits on.")
                                    .font(Theme.mono(13)).foregroundStyle(Theme.mute)
                            }
                        }
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(Rectangle().stroke(Theme.border, lineWidth: Theme.line))
                        if forUser && !options.isEmpty {
                            // A card fills the answer box with its label, so it can be edited before SEND.
                            ForEach(options, id: \.self) { o in OptionCard(catalog: catalog, option: o) }
                        }
                    }
                    .padding(1)   // keeps the 2pt borders inside the scroll clip
                }
                .frame(maxHeight: .infinity)
                if let t = task {
                    HStack(spacing: 8) {
                        Text([t.team, t.dir].compactMap { $0 }.joined(separator: " · "))
                            .font(Theme.mono(10)).foregroundStyle(Theme.mute).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        if t.team != nil, let p = catalog.paths {
                            BlockButton(title: "OPEN LOG") { catalog.showLog(t, paths: p) }.frame(width: 80)
                        }
                    }
                }
                if forUser {
                    TextEditor(text: Binding(get: { catalog.answerText }, set: { catalog.answerText = $0 }))
                        .font(Theme.prose(12)).scrollContentBackground(.hidden).padding(4)
                        .frame(height: 90)
                        .overlay(Rectangle().stroke(Theme.border, lineWidth: Theme.line))
                } else {
                    Text("This task waits on \(who), not you. RESUME asks the manager to re-check it.")
                        .font(Theme.mono(11)).fixedSize(horizontal: false, vertical: true)
                }
            }.padding(14)
            Rectangle().fill(Theme.border).frame(height: Theme.line)
            HStack(spacing: 8) {
                if forUser { Text("⌘↩ sends").font(Theme.mono(10)).foregroundStyle(Theme.mute) }
                Spacer()
                BlockButton(title: "CANCEL") { catalog.open = nil }.frame(width: 90)
                    .keyboardShortcut(.cancelAction)
                if forUser {
                    BlockButton(title: "SEND", filled: true) {
                        if let q = ask { catalog.sendAsk(q) } else if let t = task { catalog.sendAnswer(t) }
                    }
                    .frame(width: 90)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(typedAnswer(catalog.answerText) == nil)
                } else if let t = task {
                    BlockButton(title: "RESUME", filled: true) { catalog.resume(t); catalog.open = nil }.frame(width: 90)
                        .disabled(catalog.sendStatus(t) != .none)
                }
            }.padding(10)
        }
        .sheetFrame(680, 680)
        .background(Theme.paper)
        .foregroundStyle(Theme.ink)
    }
}

/// Above a `boss ask --followup` question: what Alex asked when he last answered it, and the
/// manager's answer (markdown, a COPY row per link, like an ANSWERS card).
struct FollowupBlock: View {
    let asked: String?
    let note: String?
    /// False for a new question's `--note`: then the note is context, not an answer.
    var followup = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let a = asked {
                Text("YOU ASKED").font(Theme.mono(10, .heavy)).foregroundStyle(Theme.mute)
                Text(a).font(Theme.prose(12)).foregroundStyle(Theme.mute).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let n = note {
                // Alone, a bare "ANSWER" would read as an answer to the question below it.
                Text(asked != nil ? "ANSWER" : followup ? "ANSWER TO YOUR EARLIER QUESTION" : "NOTE").font(Theme.mono(10, .heavy))
                    .foregroundStyle(Theme.mute).padding(.top, asked == nil ? 0 : 8)
                MarkdownView(text: n)
                ForEach(answerLinks(n), id: \.self) { link in LinkRow(link: link) }
            }
        }
        .padding(.leading, 12).padding([.trailing, .vertical], 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .qaCard(Theme.green)
    }
}

/// One quick answer as a large card: the label in body-size bold, its `Label::why` explanation
/// (always shown: one or two sentences read faster than a toggle) below in muted text.
struct OptionCard: View {
    let catalog: Catalog
    let option: String

    var body: some View {
        let (label, explain) = splitOption(option)
        let selected = catalog.answerText == label
        let hover = catalog.hoverOption == option
        Button { catalog.answerText = label } label: {
            HStack(alignment: .top, spacing: 10) {
                Text(selected ? "■" : "□").font(Theme.mono(15, .bold))
                VStack(alignment: .leading, spacing: 4) {
                    Text(label).font(Theme.prose(15, .bold))
                        .fixedSize(horizontal: false, vertical: true)
                    if !explain.isEmpty {
                        Text(explain).font(Theme.prose(13))
                            .foregroundStyle(selected ? Theme.paper.opacity(0.85) : Theme.mute)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(selected ? Theme.paper : Theme.ink)
            .background(selected ? Theme.ink : hover ? Theme.rule : Theme.paper)
            .overlay(Rectangle().strokeBorder(selected || hover ? Theme.ink : Theme.border, lineWidth: Theme.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { catalog.hoverOption = $0 ? option : (catalog.hoverOption == option ? nil : catalog.hoverOption) }
    }
}
