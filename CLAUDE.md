# Claude Boss

Native macOS manager for Claude Code sessions. Read README.md first, then DECISIONS.md.

- Build: `./scripts/bundle.sh`. Test: `./scripts/test.sh` (BossCore tests only, a few seconds; it passes the swift-testing plugin path that Command Line Tools need). It does not compile the app: `swift build` checks UI code compiles.
- No Xcode on this machine, so SwiftUI macros (`@State`, `@Entry`, `#Preview`) are unavailable. Use `@Observable` stores and `TimelineView`.
- Pure logic goes in `Sources/BossCore` with tests. AppKit, SwiftUI and SwiftTerm code goes in `Sources/ClaudeBoss`.
- Never test against the real vault. Use `BOSS_VAULT=<scratch vault> BOSS_MANAGER_MODEL=haiku`, with Tasks.md pointing only at harmless tasks: a fresh launch makes the manager spawn real teams. Never seed a scratch vault with copies of the user's real Rules.md, Tasks.md or logs: write synthetic content (test sessions run with the real $HOME; a copied rule once sent a test manager to the real email-watch queue).
- Accounts: the work app ("Claude Boss") never lets `CLAUDE_CONFIG_DIR` through to sessions (it unsets it), except a work test instance (BOSS_VAULT), which sets ~/.claude-boss-test. Only the Home Edition ("Claude Boss Home", `BossEdition=home` in its Info.plist) sets it, to its own `BossClaudeConfigDir` (`~/.claude-personal`). Never pass an inherited one through. See `Sources/BossCore/Edition.swift`.
- Test instances run in the background (`BOSS_BACKGROUND=1`): never use System Events keystrokes, `frontmost` or `activate` on them. Drive them with `scripts/test-drive.swift`, `/api/peek` and `/api/action type`. Recipe in README, Developing.
