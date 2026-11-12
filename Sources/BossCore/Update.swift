import Foundation

/// True when dotted version `a` is newer than `b` ("0.10.0" > "0.9.0"). Missing parts count as 0;
/// a non-numeric part counts as 0, so a garbled VERSION never reports an update.
public func versionNewer(_ a: String, than b: String) -> Bool {
    func parts(_ s: String) -> [Int] {
        s.trimmingCharacters(in: .whitespacesAndNewlines).drop(while: { $0 == "v" }).split(separator: ".").map { Int($0) ?? 0 }
    }
    let x = parts(a), y = parts(b)
    for i in 0..<max(x.count, y.count) {
        let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
        if p != q { return p > q }
    }
    return false
}

/// The body of "## [version]" in a Keep-a-Changelog file, up to the next "## " heading.
/// nil when that version has no section.
public func changelogSection(_ markdown: String, version: String) -> String? {
    let v = version.trimmingCharacters(in: .whitespacesAndNewlines).drop(while: { $0 == "v" })
    var out: [Substring] = []
    var inside = false, found = false
    for line in markdown.split(separator: "\n", omittingEmptySubsequences: false) {
        if line.hasPrefix("## ") {
            if inside { break }
            inside = line.hasPrefix("## [\(v)]"); found = found || inside
            continue
        }
        if inside { out.append(line) }
    }
    guard found else { return nil }
    return out.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
}

/// What the UPDATE button does for one click.
public struct UpdatePlan: Equatable {
    public var pull: Bool          // git pull --ff-only (always followed by install)
    public var install: Bool       // scripts/install.sh
    public var skipNote: String?   // one line saying exactly why a pull or install was skipped
    public init(pull: Bool, install: Bool, skipNote: String?) { self.pull = pull; self.install = install; self.skipNote = skipNote }
}

/// Step 1 of UPDATE. Pull + install when origin is newer, the tree is clean and it fast-forwards.
/// Install without a pull when local HEAD's VERSION is already newer than the installed app
/// (HEAD == origin but nobody ran install.sh). `treeClean` ignores untracked files: they never
/// block a pull and never end up in the build; uncommitted tracked changes block both.
public func planUpdate(originNewer: Bool, localNewer: Bool, treeClean: Bool, fastForwardable: Bool) -> UpdatePlan {
    let dirty = "the source tree has uncommitted changes to tracked files"
    if originNewer {
        if !treeClean { return UpdatePlan(pull: false, install: false, skipNote: "Skipped the pull and install: \(dirty).") }
        if fastForwardable { return UpdatePlan(pull: true, install: true, skipNote: nil) }
        let note = "Skipped the pull: the branch has diverged from origin."
        return UpdatePlan(pull: false, install: localNewer, skipNote: localNewer ? note + " Installing local HEAD instead." : note)
    }
    guard localNewer else { return UpdatePlan(pull: false, install: false, skipNote: nil) }
    if !treeClean { return UpdatePlan(pull: false, install: false, skipNote: "Skipped the install of local HEAD: \(dirty).") }
    return UpdatePlan(pull: false, install: true, skipNote: nil)
}

/// An installed app's identity: Info.plist version + BossGitSha + file mtime.
public struct AppStamp: Equatable, Sendable {
    public var version: String, sha: String, mtime: Date
    public init(version: String, sha: String, mtime: Date) { self.version = version; self.sha = sha; self.mtime = mtime }
}

/// True when a build (staged or installed) is worth a RELAUNCH: another commit than the running one
/// (`-dirty` ignored) and not an older version. Equal or older means idle. Commits can't be ordered without
/// git, so a different commit at the same version counts as newer; the running commit itself never does.
public func isNewerBuild(version: String, sha: String, running: (version: String, sha: String)) -> Bool {
    bareSha(sha) != bareSha(running.sha) && !versionNewer(running.version, than: version)
}

/// True when the installed app is a newer build than the running one. Its mtime is not compared:
/// install.sh reinstalls both editions, so the other edition's RELAUNCH rewrites ours with the same build.
public func installedDiffers(running: (version: String, sha: String), installed: AppStamp?) -> Bool {
    guard let installed else { return false }
    return isNewerBuild(version: installed.version, sha: installed.sha, running: running)
}

/// Step 2: relaunch when step 1 installed something or the installed app differs from the running one.
public func shouldRelaunch(installed pulled: Bool, installedDiffers: Bool) -> Bool { pulled || installedDiffers }

/// The remote a ref like "origin/main" belongs to ("origin"). A bare branch name falls back to "origin".
public func remoteName(ofRef ref: String) -> String {
    let parts = ref.split(separator: "/", maxSplits: 1)
    return parts.count == 2 ? String(parts[0]) : "origin"
}

/// Why UPDATE must not pull or install from `repo`, or nil when it is a git clone of claude-boss.
/// `remoteURL` is `git remote get-url <remote>` (nil when that failed). Any host or fork passes,
/// as long as the repository is named claude-boss.
public func updateRepoProblem(repo: String, hasGitDir: Bool, remote: String, remoteURL: String?) -> String? {
    guard hasGitDir else {
        return "\(repo) is not a git clone (no .git). This app was built from there; it was moved, deleted or downloaded as a ZIP. Clone the repo again, run scripts/install.sh in it, and UPDATE works from then on."
    }
    guard let url = remoteURL?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty else {
        return "\(repo) has no git remote \"\(remote)\". Add it (git remote add \(remote) <claude-boss url>) or reinstall from a fresh clone."
    }
    var name = url.split(whereSeparator: { $0 == "/" || $0 == ":" }).last.map(String.init) ?? ""
    if name.hasSuffix(".git") { name.removeLast(4) }
    guard name.lowercased() == "claude-boss" else {
        return "\(repo)'s remote \"\(remote)\" is \(url), not a claude-boss repository. UPDATE only pulls from claude-boss."
    }
    return nil
}

/// Background UPDATE: idle -> building (pull + `install.sh --stage`) -> ready (RELAUNCH button) or failed (log).
public enum UpdatePhase: Equatable, Sendable { case idle, building, ready, failed }

/// A build `install.sh --stage` left behind: its `.stamp` file holds "version sha".
public struct StageStamp: Equatable, Sendable {
    public var version: String, sha: String
    public init?(_ text: String) {
        let p = text.split(whereSeparator: \.isWhitespace)
        guard p.count == 2 else { return nil }
        version = String(p[0]); sha = String(p[1])
    }
}

/// bundle.sh appends "-dirty" for any untracked file, which planUpdate deliberately ignores.
public func bareSha(_ sha: String) -> String { sha.hasSuffix("-dirty") ? String(sha.dropLast(6)) : sha }

/// Worth a RELAUNCH: another commit than the running app and not an older version (a stale leftover).
public func stagedUsable(_ s: StageStamp, running: (version: String, sha: String)) -> Bool {
    isNewerBuild(version: s.version, sha: s.sha, running: running)
}

/// The staged build already is `head`: no need to build it again.
public func stagedIsHead(_ s: StageStamp?, head: String) -> Bool {
    guard let s, !head.isEmpty else { return false }
    return bareSha(s.sha) == head
}

/// The title bar shows UPDATE CHECK FAILED after this many origin checks failed in a row (about an hour:
/// launch, then every 30 min), so a laptop briefly offline stays quiet but a clone that can never fetch
/// (https without credentials, expired ssh agent, revoked access) does not stay on an old build unnoticed.
public func updateCheckFailedVisible(failuresInARow: Int) -> Bool { failuresInARow >= 3 }
