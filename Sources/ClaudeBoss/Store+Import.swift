import Foundation
import BossCore

/// Importing a past Claude Code session (e.g. one started in cmux) into a free tile.
/// Kept in its own extension: Store.swift is shared with other work in progress.
extension Store {
    /// Resumes session `id` in a tile named `name`. Returns an error text, nil on success.
    /// `force` skips the "may still be open elsewhere" guard.
    func importSession(id: String, name rawName: String, task: String?, force: Bool) -> String? {
        // Same test prefix as spawn (idempotent): session names are global on this Mac.
        let name = teamSessionName(rawName, files.paths)
        guard let past = findSession(id: id, claudeHome: files.claudeHome) else {
            return "no session '\(id)' with a prompt and a folder under " + tildePath(files.claudeHome.path) + "/projects"
        }
        guard session(id: id) == nil else { return "session '\(id)' is already in a tile" }
        // Two processes resuming one id would fork its transcript.
        guard force || !mayBeOpenElsewhere(past) else {
            return "session changed in the last 2 minutes and may still be open elsewhere; " +
                "close it there first, or force it"
        }
        let title = (task ?? "").trimmingCharacters(in: .whitespaces)
        let t = title.isEmpty ? past.title : title
        switch validateSpawn(SpawnRequest(name: name, dir: past.dir, task: t, brief: nil, model: nil)) {
        case .failure(let why): return why.text
        case .success: break
        }
        // The original cwd, not the symlink-resolved one: the transcript folder is named after
        // it, and launch() would start fresh (colliding with this id) if it can't find it.
        let spec = LaunchSpec(name: name, dir: past.dir, sessionID: id, task: t, model: nil, role: .team)
        let s = makeSession(spec)
        if let i = teams.firstIndex(where: { $0.spec.name == name && !$0.isAlive }) {
            teams[i] = s
        } else {
            teams.append(s)
        }
        assert(teams.count <= maxTeams)
        launch(s, resume: true, prompt: importBrief(name: name, task: t, files.paths))
        assert(s.spec.sessionID == id)
        return nil
    }

    func importRoute(_ body: Data, _ reply: Reply) {
        guard let r = try? JSONDecoder().decode(ImportRequest.self, from: body) else {
            reply.send(400, json(["error": "expected JSON {id, name, task?, force?}"])); return
        }
        if let old = preflight?.claudeTooOld { reply.send(409, json(["error": old])); return }
        guard let why = importSession(id: r.id, name: r.name, task: r.task, force: r.force == true) else {
            reply.send(200, json(["ok": "imported \(r.id) as \(teamSessionName(r.name, files.paths))"])); return
        }
        reply.send(why.hasPrefix("matrix full") ? 409 : 400, json(["error": why]))
    }

    private func json(_ d: [String: String]) -> Data {
        do { return try JSONEncoder().encode(d) } catch {
            Log.error("encode failed: \(error)")
            return Data("{}".utf8)
        }
    }
}
