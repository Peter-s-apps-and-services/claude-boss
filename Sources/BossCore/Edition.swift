import Foundation

/// Which app this is: the work "Claude Boss" or "Claude Boss Home" (personal account).
/// One binary, two bundles: the edition comes from the bundle's Info.plist (`BossEdition`,
/// `BossClaudeConfigDir`), written by scripts/bundle.sh. No key (old bundle, CLI, debug
/// binary) means work, with exactly the values work had before editions existed.
public struct Edition: Equatable, Sendable {
    public let isHome: Bool
    /// The CLAUDE_CONFIG_DIR sessions run with: nil = unset (work, ~/.claude); a work test
    /// instance gets its own dir (workTestConfigDirName).
    public let claudeConfigDir: String?
    /// CLAUDE.md files sessions must not load (`claudeMdExcludes` in the session settings).
    /// Claude Code reads `<dir>/.claude/CLAUDE.md` in every ancestor of the cwd as project
    /// memory, so any Home session under $HOME loads the work rules in ~/.claude even with
    /// CLAUDE_CONFIG_DIR set. Home excludes them; work excludes nothing.
    public let claudeMdExcludes: [String]

    public static let work = Edition(isHome: false, claudeConfigDir: nil)

    /// A work test instance's own account dir (under the real home, so one login survives every
    /// scratch vault and fake home): its sessions must never write the real ~/.claude.
    public static let workTestConfigDirName = ".claude-boss-test"

    public init(isHome: Bool, claudeConfigDir: String?, claudeMdExcludes: [String] = []) {
        precondition(isHome || claudeConfigDir == nil || claudeConfigDir!.hasSuffix("/" + Edition.workTestConfigDirName),
                     "only the home edition (or a work test instance) may set CLAUDE_CONFIG_DIR")
        precondition(isHome || claudeMdExcludes.isEmpty, "only the home edition may exclude memory files")
        precondition(claudeConfigDir?.hasPrefix("/") ?? true)
        self.isHome = isHome
        self.claudeConfigDir = claudeConfigDir
        self.claudeMdExcludes = claudeMdExcludes
    }

    /// `home` must be the real home (not CFFIXED_USER_HOME): sessions run claude with the
    /// real $HOME, so the personal login lives there even in a test instance.
    /// A work test instance (`isTest`) runs on `<home>/.claude-boss-test` (log in there once);
    /// Home tests already stay out of ~/.claude.
    public init(info: [String: Any]?, home: String, isTest: Bool = false) {
        guard info?["BossEdition"] as? String == "home" else {
            self = isTest ? Edition(isHome: false, claudeConfigDir: home + "/" + Edition.workTestConfigDirName) : .work
            return
        }
        let raw = info?["BossClaudeConfigDir"] as? String ?? "~/.claude-personal"
        let dir = expandPath(raw, home: home)
        precondition(dir.hasPrefix("/") && !dir.contains("'"), "bad BossClaudeConfigDir: \(raw)")
        let work = home + "/.claude"
        precondition(dir != work, "Home must not share the work config dir")
        self.init(isHome: true, claudeConfigDir: dir,
                  claudeMdExcludes: [work + "/CLAUDE.md", work + "/AGENTS.md", work + "/rules/**"])
    }

    public var appName: String { isHome ? "Claude Boss Home" : "Claude Boss" }
    /// The header label in the title bar.
    public var title: String { isHome ? "CLAUDE BOSS · HOME" : "CLAUDE BOSS" }
    public var remoteSessionName: String { isHome ? "Claude Boss Home mgr" : "Claude Boss mgr" }

    /// Under Application Support. Every edition × test combination gets its own folder:
    /// sharing one would resume the other's sessions and rewrite its hooks and bin/boss.
    public func supportDirName(isTest: Bool) -> String {
        (isHome ? "ClaudeBoss-home" : "ClaudeBoss") + (isTest ? "-test" : "")
    }

    /// Session names are global on this Mac: neither app may answer to the other's manager.
    public func managerName(isTest: Bool) -> String {
        (isHome ? "homemgr" : defaultManagerName) + (isTest ? "-test" : "")
    }

    public func teamPrefix(isTest: Bool) -> String {
        (isHome ? "home-" : "") + (isTest ? "test-" : "")
    }

    /// First line of the login-shell script every claude runs in. It runs after .zshrc, so
    /// nothing in the shell (direnv, wrappers) can switch accounts: work always unsets,
    /// home always sets its own dir.
    public var shellAccountLine: String {
        claudeConfigDir.map { "export CLAUDE_CONFIG_DIR='\($0)'" } ?? "unset CLAUDE_CONFIG_DIR"
    }

    /// Applies this edition's account to a child environment.
    public func apply(to env: inout [String: String]) {
        env["CLAUDE_CONFIG_DIR"] = claudeConfigDir
    }

    /// What the setup sheet suggests on a fresh install. Home probes nothing (the work projects
    /// folder is not a personal default) and suggests the home folder; SETUP asks for the real one.
    public func defaultConfig(home: String, fullName: String, isDir: (String) -> Bool) -> UserConfig {
        guard isHome else { return BossCore.defaultConfig(home: home, fullName: fullName, isDir: isDir) }
        var c = BossCore.defaultConfig(home: home, fullName: fullName, isDir: { _ in false })
        c.workspace = home + "/Documents/Claude Boss Home"
        return c
    }
}
