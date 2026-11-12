import AppKit
import SwiftUI
import BossCore

/// Preflight (Q1, Q2, Q12, Q14, Q32): checks `claude` before any session starts, and the
/// fallbacks when the account cannot do what Boss assumes.
extension Store {
    /// What sessions run with: the user's choice, or default when settings turn auto mode off.
    var permissionMode: PermissionMode {
        preflight?.policy.autoModeDisabled == true ? .default : files.config.permissionMode
    }

    /// Runs off the main thread (zsh -lic sources .zshrc), then calls `then` on main.
    func runPreflightCheck(then: @escaping @MainActor (Preflight) -> Void) {
        preflightRunning = true
        let script = preflightScript(edition: appEdition)
        let userSettings = files.claudeHome.appendingPathComponent("settings.json")
        DispatchQueue.global(qos: .userInitiated).async {
            // The account line in the script selects the account; never let ours leak in.
            let env = ProcessInfo.processInfo.environment.filter { k, _ in
                k != "CLAUDECODE" && k != "CLAUDE_CONFIG_DIR" && !k.hasPrefix("CLAUDE_CODE_") && !k.hasPrefix("BOSS_")
            }
            let out = runPreflight(exe: "/bin/zsh", args: ["-lic", script], env: env)
            let policy = policyFlags(
                managed: try? Data(contentsOf: URL(fileURLWithPath: "/Library/Application Support/ClaudeCode/managed-settings.json")),
                user: try? Data(contentsOf: userSettings))
            let p = evaluatePreflight(version: out.version, auth: out.auth, policy: policy)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.preflightRunning = false
                    self.preflight = p
                    Log.info("preflight: " + p.checks.map { "\($0.title)=\($0.level.rawValue)" }.joined(separator: " "))
                    then(p)
                }
            }
        }
    }

    /// Boot: sessions start only when nothing blocks; otherwise the checklist opens.
    func preflightThenStart() {
        runPreflightCheck { [weak self] p in
            guard let self else { return }
            self.applyPreflight(p)
            if p.blocking { self.checksOpen = true; return }
            self.restoreOrStartDay()
        }
    }

    /// RECHECK in the checklist: starts the day once the blocker is gone.
    func recheck() {
        runPreflightCheck { [weak self] p in
            guard let self else { return }
            self.applyPreflight(p)
            if !p.blocking && !self.restored { self.checksOpen = false; self.restoreOrStartDay() }
        }
    }

    /// START ANYWAY: the check can be wrong (an odd .zshrc); the tile then shows the real error.
    func startDespiteChecks() {
        checksOverridden = true
        checksOpen = false
        if !restored { restoreOrStartDay() }
    }

    /// Q12: a persisted REMOTE that cannot work would crash-loop the manager on every launch.
    private func applyPreflight(_ p: Preflight) {
        if let why = p.remoteUnavailable, remote {
            remote = false
            persist()
            notices.post(String(localized: "REMOTE turned off: \(why)"), level: .warning, now: Date())
        }
        if p.billedPerToken {
            notices.post(String(localized: "This account is billed per token (API key or cloud provider): SPEND is real money"), level: .info, now: Date())
        }
    }

    /// LOG IN: a Terminal window running `claude auth login` on the sessions' account.
    func openLogin() {
        let cmd = files.support.appendingPathComponent("login.command")
        let body = "#!/bin/zsh -li\n\(appEdition.shellAccountLine)\nclaude auth login\necho; echo 'Done: go back to \(appEdition.appName) and press RECHECK.'\n"
        do {
            try FileManager.default.createDirectory(at: files.support, withIntermediateDirectories: true)
            try body.write(to: cmd, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cmd.path)
            NSWorkspace.shared.open(cmd)
        } catch { notices.post(String(localized: "Could not open a login window: \(error.localizedDescription)"), now: Date()) }
    }

    /// AUTO / ASK in the checklist. Applies to sessions launched after the change.
    func setPermissionMode(_ m: PermissionMode) {
        var c = files.config
        c.permissionMode = m
        do { try files.saveConfig(c); files = AppFiles.make() }
        catch { notices.post(String(localized: "Could not save the permission mode: \(error.localizedDescription)"), now: Date()) }
    }

    /// Q2: a session refused auto mode. Switch everything to default once and relaunch it;
    /// a second refusal (already default) is a real error and stays on the tile.
    /// Returns true when it handled the exit.
    func autoModeRefused(_ dead: Session) -> Bool {
        // One retry per session: on a boot every restored session is refused at once, and each
        // must be relaunched, not only the first. A second refusal stays on the tile.
        guard isAutoModeRefusal(dead.exitReason), !autoRetried.contains(dead.spec.sessionID) else { return false }
        autoRetried.insert(dead.spec.sessionID)
        if dead.isManager { relaunchManager(after: dead) } else { resume(dead) }
        guard files.config.permissionMode == .auto else { return true }   // already switched by an earlier one
        setPermissionMode(.default)
        notices.post(String(localized: "Auto mode is not available to this account: switched to ASK mode (permissions come to the app). Change it in CHECKS"),
                     level: .warning, now: Date())
        return true
    }

    /// Q13: BOSS_MANAGER_MODEL, if it looks like a model name; a typo would kill every manager launch.
    func managerModel() -> String? {
        guard let m = ProcessInfo.processInfo.environment["BOSS_MANAGER_MODEL"], !m.isEmpty else { return nil }
        guard isPlausibleModel(m) else {
            notices.post(String(localized: "BOSS_MANAGER_MODEL '\(m)' is not a model name: using the default model"), level: .warning, now: Date())
            return nil
        }
        return m
    }

    /// Q14: a prompted session with no hook event long after launch. Once per session.
    func checkHooksReach() {
        for case let s? in [manager] + teams where !hookWarned.contains(s.spec.sessionID) {
            guard hooksLookBlocked(launchedAt: s.startedAt, prompted: s.state == .starting || s.state.isNeedsYou,
                                   anyHookSeen: s.sawHook, alive: s.isAlive, now: Date()) else { continue }
            hookWarned.insert(s.spec.sessionID)
            let why = preflight?.policy.hooksBlocked ?? String(localized: "check its terminal; settings may block hooks (disableAllHooks, allowManagedHooksOnly)")
            notices.post(String(localized: "No hook events from \(s.spec.name): tiles will not turn red or show permissions (\(why))"),
                         level: .warning, now: Date())
        }
    }
}

/// CHECKS: the preflight checklist. Opens by itself when something blocks START.
struct ChecksSheet: View {
    let store: Store

    var body: some View {
        let p = store.preflight
        VStack(alignment: .leading, spacing: 0) {
            Header(title: "CHECKS", trailing: store.preflightRunning ? String(localized: "CHECKING…") : (p?.blocking == true ? String(localized: "START IS BLOCKED") : String(localized: "READY")))
            VStack(alignment: .leading, spacing: 8) {
                ForEach(p?.checks ?? []) { c in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(c.level == .ok ? "OK" : c.level == .warn ? "!" : "✕")
                            .font(Theme.mono(11, .heavy)).frame(width: 22 * Theme.uiScale, alignment: .leading)
                            .foregroundStyle(c.level == .fail ? Theme.accent : Theme.ink)
                            .accessibilityLabel(c.level == .ok ? "OK" : c.level == .warn ? "Warning" : "Failed")
                        Text(c.title.uppercased()).font(Theme.mono(11, .heavy)).frame(width: 130 * Theme.uiScale, alignment: .leading)
                        Text(c.detail).font(Theme.mono(11)).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if p == nil { Text("Checking Claude Code…").font(Theme.mono(11)).foregroundStyle(Theme.mute) }
                Text("PERMISSIONS").font(Theme.mono(10, .heavy)).padding(.top, 8)
                Text("AUTO: sessions act without asking (needs auto mode on your plan). ASK: each permission comes to the app. New sessions only.")
                    .font(Theme.mono(10)).foregroundStyle(Theme.mute).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    BlockButton(title: "AUTO", filled: store.permissionMode == .auto) { store.setPermissionMode(.auto) }
                        .frame(width: 80).disabled(p?.policy.autoModeDisabled == true)
                    BlockButton(title: "ASK", filled: store.permissionMode == .default) { store.setPermissionMode(.default) }
                        .frame(width: 80)
                }
            }
            .padding(14)
            Spacer(minLength: 0)
            Rectangle().fill(Theme.border).frame(height: Theme.line)
            HStack(spacing: 8) {
                if p?.claudeFound == false {
                    BlockButton(title: "INSTALL GUIDE") { NSWorkspace.shared.open(URL(string: claudeInstallURL)!) }.frame(width: 120)
                }
                if p?.loggedOut == true {
                    BlockButton(title: "LOG IN") { store.openLogin() }.frame(width: 80)
                }
                Spacer()
                if p?.blocking == true && !store.checksOverridden {
                    BlockButton(title: "START ANYWAY") { store.startDespiteChecks() }.frame(width: 120)
                }
                BlockButton(title: "RECHECK") { store.recheck() }.frame(width: 90).disabled(store.preflightRunning)
                if p?.blocking != true || store.restored {
                    BlockButton(title: "CLOSE", filled: true) { store.checksOpen = false }.frame(width: 80).keyboardShortcut(.defaultAction)
                }
            }
            .padding(10)
        }
        .frame(width: 620, height: 440)
        .background(Theme.paper)
        .foregroundStyle(Theme.ink)
        .interactiveDismissDisabled(p?.blocking == true && !store.checksOverridden && !store.restored)
    }
}

/// Title bar button next to SETTINGS.
struct ChecksButton: View {
    let store: Store

    var body: some View {
        Button { store.checksOpen = true; if store.preflight == nil && !store.preflightRunning { store.recheck() } } label: {
            Text(store.preflight?.checks.contains { $0.level != .ok } == true ? "CHECKS !" : "CHECKS")
                .font(Theme.mono(11, .heavy)).padding(.horizontal, 4).frame(height: 16)
                .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: 2))
        }
        .buttonStyle(.plain).help("Claude Code install, login, auto mode, hooks and Remote Control")
        .padding(.trailing, 8)
    }
}
