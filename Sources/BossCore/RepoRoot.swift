import Foundation

/// The main worktree a session dir belongs to, so PROJECT groups `claude-boss-m3` under `claude-boss`.
/// Reads git's own files (what `git rev-parse --git-common-dir` reads), no `git` process:
/// a linked worktree's `.git` is a file "gitdir: <common>/worktrees/<n>", whose `commondir`
/// points back at the common `.git`; its parent is the main worktree. Walks up like git does, but
/// only a linked worktree claims a subfolder: a plain checkout above `dir` (~/Local Dev is one)
/// would otherwise swallow every non-git project under it.
/// A dir that no longer exists maps to a sibling `<repo>` only when `<repo>-<suffix>` is still
/// listed in that repo's `.git/worktrees`; anything else keeps its own dir.
public func repoRoot(_ dir: String) -> String {
    let fm = FileManager.default
    guard dir.hasPrefix("/") else { return dir }
    guard fm.fileExists(atPath: dir) else { return listedWorktreeOwner(dir) ?? dir }
    let start = URL(fileURLWithPath: dir).standardized
    var d = start
    while d.path != "/" {
        if let root = mainWorktree(of: d) { return root == d.path && d != start ? dir : root }
        d.deleteLastPathComponent()
    }
    return dir
}

/// nil when `dir` has no `.git` entry.
private func mainWorktree(of dir: URL) -> String? {
    let git = dir.appendingPathComponent(".git")
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: git.path, isDirectory: &isDir) else { return nil }
    if isDir.boolValue { return dir.path }
    guard let text = try? String(contentsOf: git, encoding: .utf8), text.hasPrefix("gitdir:") else { return nil }
    let gitDir = resolve(String(text.dropFirst(7)), against: dir)
    // No commondir: a submodule, which is its own project.
    guard let rel = try? String(contentsOf: gitDir.appendingPathComponent("commondir"), encoding: .utf8) else { return dir.path }
    let common = resolve(rel, against: gitDir)
    if common.lastPathComponent == ".git" { return common.deletingLastPathComponent().path }
    // Bare repo ("repo.git"): name the project after it.
    return common.pathExtension == "git" ? common.deletingPathExtension().path : common.path
}

/// A path read from a git file: absolute, or relative to the folder `base` (not to its parent).
private func resolve(_ path: String, against base: URL) -> URL {
    let p = path.trimmingCharacters(in: .whitespacesAndNewlines)
    return (p.hasPrefix("/") ? URL(fileURLWithPath: p) : base.appendingPathComponent(p)).standardized
}

/// For a deleted dir `<parent>/<repo>-<suffix>`: `<parent>/<repo>` when its git metadata still lists it.
private func listedWorktreeOwner(_ dir: String) -> String? {
    let fm = FileManager.default
    let url = URL(fileURLWithPath: dir).standardized
    let name = url.lastPathComponent, parent = url.deletingLastPathComponent()
    let siblings = (try? fm.contentsOfDirectory(atPath: parent.path)) ?? []
    for repo in siblings.filter({ name.hasPrefix($0 + "-") }).sorted(by: { $0.count > $1.count }) {
        let worktrees = parent.appendingPathComponent(repo).appendingPathComponent(".git/worktrees")
        for wt in (try? fm.contentsOfDirectory(atPath: worktrees.path)) ?? [] {
            let file = worktrees.appendingPathComponent(wt).appendingPathComponent("gitdir")
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            let listed = URL(fileURLWithPath: text.trimmingCharacters(in: .whitespacesAndNewlines)).standardized
            if listed.deletingLastPathComponent().path == url.path { return parent.appendingPathComponent(repo).path }
        }
    }
    return nil
}

/// `repoRoot` cached per dir. `known` (dirs that resolved to another root) is saved in state.json,
/// so a worktree keeps its repo after `git worktree remove` erases the metadata.
public final class RepoRoots {
    public private(set) var known: [String: String]
    private var same: Set<String> = []   // ponytail: in-memory only; a non-git dir is re-checked next launch

    public init(_ known: [String: String] = [:]) { self.known = known }

    public func root(_ dir: String) -> String {
        if let r = known[dir] { return r }
        if same.contains(dir) { return dir }
        let r = repoRoot(dir)
        if r == dir { same.insert(dir) } else { known[dir] = r }
        return r
    }
}
