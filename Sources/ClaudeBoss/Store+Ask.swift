import Foundation
import BossCore

/// `boss ask`: questions pinned under Q&A > QUESTIONS, kept in state.json.
extension Store {
    func askRoute(_ body: Data, _ reply: Reply) {
        guard var r = try? JSONDecoder().decode(AskRequest.self, from: body) else {
            reply.send(400, askBody(["error": "expected JSON {question, options, task} or {done}"])); return
        }
        if let id = r.done {
            guard asks.contains(where: { $0.id == id }) else { reply.send(404, askBody(["error": "no open question \(id)"])); return }
            asks.removeAll { $0.id == id }
            persist()
            reply.send(200, askBody(["done": id]))
            return
        }
        let r0 = r
        let limit = r.fromQueue == nil ? askMaxOpen : askMaxOpenEmail   // read before r = a drops fromQueue
        if let n = r.fromQueue {
            let built = fromQueueAsk(files.paths, line: n) { try? String(contentsOfFile: $0, encoding: .utf8) }
            guard let a = built.ask else { reply.send(400, askBody(["error": built.error ?? "bad queue line"])); return }
            // The app pins new lines itself (pumpMailQueue). A manager on the old prompt asking for a line
            // the app already pinned gets that pin back, or nothing once answered; only `--later` re-pins.
            if let open = asks.first(where: { sameMailPin($0.question, a.question ?? "") }) { reply.send(200, askBody(["id": open.id])); return }
            if r.again != true, n <= queuePinned ?? 0 { reply.send(200, askBody(["id": "already pinned by the app"])); return }
            r = a
        }
        let pinned = pinAsk(r, limit: limit)
        guard let id = pinned.id else { reply.send(400, askBody(["error": pinned.error ?? "bad question"])); return }
        // A manager pin moves the app's count past its line; only once pinned, so a capped line is retried.
        if let n = r0.fromQueue, let p = queuePinned, n == p + 1 { queuePinned = n; persist() }
        reply.send(200, askBody(["id": id]))
    }

    /// Pins `r` under Q&A > QUESTIONS and saves; the id, or why not.
    func pinAsk(_ r: AskRequest, limit: Int = askMaxOpen) -> (id: String?, error: String?) {
        let made = newQuestion(r, id: String(nextAsk), open: asks.count, limit: limit)
        guard var q = made.q else { return (nil, made.error ?? "bad question") }
        let task = (r.taskID ?? r.task.map(String.init)).flatMap { findTask($0, in: tasks.items) }
        if let id = r.taskID, task == nil { return (nil, "no task with id \(id) in Tasks.md") }
        q.taskTitle = task?.title
        q.taskID = task?.key
        if q.team == nil { q.team = task?.team }
        if let f = q.followup { q.asked = askReplies[f] }   // unknown id: still pinned, with the note only
        asks.append(q)
        nextAsk += 1
        showQA = true
        qaPick = nil   // a new question shows QUESTIONS
        persist()
        return (q.id, nil)
    }

    /// `boss answer`: save (or replace) a factual answer, or `--done` retire one.
    func answerRoute(_ body: Data, _ reply: Reply) {
        guard var r = try? JSONDecoder().decode(AnswerRequest.self, from: body) else {
            reply.send(400, askBody(["error": "expected JSON {question, text, task} or {done}"])); return
        }
        if let id = r.done {
            guard answers.contains(where: { $0.id == id }) else { reply.send(404, askBody(["error": "no saved answer \(id)"])); return }
            dismissAnswer(id)
            reply.send(200, askBody(["done": id]))
            return
        }
        if let ref = r.taskID ?? r.task.map(String.init) {
            guard let t = findTask(ref, in: tasks.items) else { reply.send(400, askBody(["error": "no task \(ref) in Tasks.md"])); return }
            r.task = t.number
            r.taskID = t.key
        }
        let made = saveAnswer(r, into: answers, id: String(nextAnswer), at: ISO8601DateFormatter().string(from: Date()))
        guard let id = made.id else { reply.send(400, askBody(["error": made.error ?? "bad answer"])); return }
        if id == String(nextAnswer) { nextAnswer += 1 }
        answers = made.answers
        foldedAnswers.remove(id)   // ponytail: no auto-switch; mgr saves after every factual reply, TASKS would keep jumping
        if let old = made.retired { foldedAnswers.remove(old) }
        persist()
        reply.send(200, askBody(made.retired.map { ["id": id, "retired": $0] } ?? ["id": id]))
    }

    /// × on a card (Alex) or `boss answer --done` (manager).
    func dismissAnswer(_ id: String) {
        answers.removeAll { $0.id == id }
        foldedAnswers.remove(id)
        persist()
    }

    /// The manager's AskUserQuestion: also pinned here, one pin per question, so it is never
    /// left only in the terminal. Answering a pin answers the held request (Session.sendAsk).
    func pinHeldAsk(_ p: PendingPermission) {
        for q in p.prompts {
            let id = String(nextAsk)
            nextAsk += 1
            asks.append(OpenQuestion(id: id, question: q.question, options: q.options, task: nil))
            heldAsks[id] = (p.id, q.question)
        }
        showQA = true
        qaPick = nil
        persist()
    }

    /// Pins whose held request was answered elsewhere (card, terminal, timeout) go away.
    func dropHeldAsks() {
        let live = Set(manager?.pending.map(\.id) ?? [])
        let gone = heldAsks.filter { !live.contains($0.value.request) }.map(\.key)
        guard !gone.isEmpty else { return }
        for id in gone { heldAsks[id] = nil }
        asks.removeAll { gone.contains($0.id) }
        persist()
    }

    /// SEND in the sheet. False: not sent (dead manager), so the sheet keeps the draft open.
    func answerAsk(_ q: OpenQuestion, _ text: String) -> Bool {
        guard asks.contains(where: { $0.id == q.id }) else { error = String(localized: "Q\(q.id) was withdrawn by the manager"); return true }
        // ponytail: after an app restart the pin outlives its request and falls through to typing it to mgr.
        if let h = heldAsks[q.id], let m = manager, let p = m.pending.first(where: { $0.id == h.request }) {
            p.picks[h.question] = [text]
            m.sendAsk(p)   // waits until every question of that call has an answer
            heldAsks[q.id] = nil
            askReplies = keepReply(askReplies, id: q.id, reply: text)
            asks.removeAll { $0.id == q.id }
            persist()
            return true
        }
        guard typeToManager(askAnswerMessage(q, text)) else { return false }
        askReplies = keepReply(askReplies, id: q.id, reply: text)
        asks.removeAll { $0.id == q.id }
        persist()
        return true
    }

    /// Types into the manager; a dead one would swallow the text, so say so instead.
    func typeToManager(_ text: String) -> Bool {
        guard let m = manager, m.isAlive else { error = String(localized: "Manager not running: not sent"); return false }
        m.type(text)
        return true
    }

    /// A REVIEW comment: typed (through the Courier, never into a draft) into the team's tile,
    /// or to the manager with the team name when that tile is not running. Returns who got it.
    func deliverReviewComment(team: String, path: String, text: String) -> String? {
        let name = teamSessionName(team, files.paths)
        if let s = session(named: name), s.isAlive, !s.isManager,
           let m = reviewCommentMessage(path: path, text: text, team: team, user: files.paths.user, toManager: false) {
            s.type(m)
            return name
        }
        guard let m = reviewCommentMessage(path: path, text: text, team: team, user: files.paths.user, toManager: true), typeToManager(m) else { return nil }
        return files.paths.managerName
    }

    /// ANSWER on a [?] task also answers the questions linked to it with --task.
    func dropAsks(task: TaskItem) {
        guard asks.contains(where: { $0.isLinked(to: task) }) else { return }
        asks.removeAll { $0.isLinked(to: task) }
        persist()
    }

    /// Alex answered `team`'s NEEDS-HUMAN in its tile: the pinned questions about it are answered too.
    func closeAsks(team: String, answer: String) {
        let gone = asksClosed(byTeam: team, asks: asks, tasks: tasks.items)
        guard !gone.isEmpty else { return }
        asks.removeAll { q in gone.contains { $0.id == q.id } }
        persist()
        for q in gone { _ = typeToManager(askClosedInTileMessage(q, team: team, answer: answer)) }   // dead mgr: still closed
    }

    /// Tasks that left [?]: close questions linked to the task or the team running it.
    func closeAsks(tasksLeftWaiting left: [TaskItem]) {
        var closed: [String] = []
        for t in left {
            let gone = asks.filter { q in q.isLinked(to: t) || (t.team != nil && q.team == t.team) }
            asks.removeAll { q in gone.contains { $0.id == q.id } }
            for q in gone where !closed.contains(q.id) {
                closed.append(q.id)
                _ = typeToManager(askClosedTaskMessage(q, task: t))
            }
        }
        if !closed.isEmpty { persist() }
    }

    private func askBody(_ d: [String: String]) -> Data { (try? JSONEncoder().encode(d)) ?? Data() }
}
