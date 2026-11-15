# prepush-gate

A git pre-push hook that runs [gitleaks](https://github.com/gitleaks/gitleaks) before every push and blocks the push if it finds a secret. It scans:

- the commits being pushed that no remote has yet;
- uncommitted and untracked files in the working tree. Gitignored files such as `.env` are not scanned.

A repo's own `.gitleaks.toml` and `.gitleaksignore` are used.

## Install

```
brew install gitleaks
modules/prepush-gate/install.sh                          # global: git config --global core.hooksPath
modules/prepush-gate/install.sh --gitconfig ~/.gitconfig-work   # or only in this config file
```

The installer copies the gate to `~/.claude/automation/prepush-gate` and sets `core.hooksPath` to its `hooks` folder. If `core.hooksPath` is already set to something else, the installer refuses and changes nothing.

With `--gitconfig`, the setting goes into that file instead. Use this with a file your `~/.gitconfig` pulls in through `includeIf "gitdir:~/work/"`, so the gate only covers those folders. The installer remembers the scope you chose. Running it again (an update; `scripts/install.sh` does this when `VERSION` changes) re-copies the files and keeps the setting where it is.

Your existing hooks keep working. Every hook name in `hooks/` links to `_chain`, which first runs the repo's own `.git/hooks/<name>` (lefthook, git LFS, ...). For `pre-push` it then runs the gate.

## Uninstall

```
modules/prepush-gate/uninstall.sh            # unsets core.hooksPath (only if it points to this gate)
modules/prepush-gate/uninstall.sh --purge    # also deletes ~/.claude/automation/prepush-gate
```

## Bypass

```
GATE_SKIP=1 git push        # or: git push --no-verify
```

## Behaviour and limits

- Only a gitleaks finding blocks a push. If gitleaks is not installed, the push goes through with a one-line warning. Any other error prints "could not run" and allows the push.
- A repo that sets its own local `core.hooksPath` (husky etc.) overrides the global one, so the gate does not run there.
- The `pre-commit` framework refuses to `install` while `core.hooksPath` is set.
- Run it by hand: `~/.claude/automation/prepush-gate/gate.sh` (scans `HEAD` and the working tree).
- `selftest.sh` checks install, block, bypass, hook chaining and uninstall in a temp HOME. It never touches your git config.
