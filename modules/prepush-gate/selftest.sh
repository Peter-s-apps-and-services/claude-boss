#!/bin/bash
# Self-test for the prepush-gate module. Everything happens in a temp dir with a temp HOME and global
# git config, so your real git config and ~/.claude are never touched. Needs gitleaks on PATH.
#   modules/prepush-gate/selftest.sh
set -uo pipefail
SRC="$(cd "$(dirname "$0")" && pwd)"
command -v gitleaks >/dev/null || { echo "gitleaks not installed (brew install gitleaks)"; exit 2; }
T=$(mktemp -d "${TMPDIR:-/tmp}/pg-selftest.XXXXXX"); trap 'rm -rf "$T"' EXIT
export HOME="$T/home" GIT_CONFIG_GLOBAL="$T/home/.gitconfig" GIT_CONFIG_NOSYSTEM=1
export PG_DIR="$HOME/.claude/automation/prepush-gate"
unset PG_GITCONFIG GATE_SKIP GIT_DIR GIT_WORK_TREE
mkdir -p "$HOME"
git config --global user.name test; git config --global user.email test@example.com
git config --global init.defaultBranch main
HOOKS="$PG_DIR/hooks"
P=0 F=0
ok()  { echo "PASS  $1"; P=$((P+1)); }
bad() { echo "FAIL  $1"; F=$((F+1)); }
check() { local d=$1; shift; if "$@" >"$T/out" 2>&1; then ok "$d"; else bad "$d"; sed 's/^/      /' "$T/out" | tail -15; fi; }
fails() { local d=$1; shift; if "$@" >"$T/out" 2>&1; then bad "$d"; sed 's/^/      /' "$T/out" | tail -15; else ok "$d"; fi; }
has() { if grep -q "$2" "$T/out"; then ok "$1"; else bad "$1"; sed 's/^/      /' "$T/out" | tail -15; fi; }  # $T/out of the previous step
# Fake secrets, built at runtime so this file holds no secret-looking literal.
ghtok() { printf '%s%s' "gh" "p_$(openssl rand -hex 18)"; }
awskey() { printf '%s%s' "AK" "IA$(LC_ALL=C tr -dc 'A-Z2-7' </dev/urandom | head -c 16)"; }

# install: refuses a foreign global hooksPath, then sets it globally
git config --global core.hooksPath /somewhere/else
fails "install refuses a different global core.hooksPath" "$SRC/install.sh" --yes
check "  ...and left it unchanged" test "$(git config --global core.hooksPath)" = /somewhere/else
git config --global --unset core.hooksPath
printf '[core]\n\thooksPath = /included/hooks\n' > "$T/inc.cfg"; git config --global include.path "$T/inc.cfg"
fails "install refuses a hooksPath set in an included file" "$SRC/install.sh" --yes
check "  ...and created nothing" test ! -e "$PG_DIR"
git config --global --unset include.path
check "install (global)" "$SRC/install.sh" --yes
check "  core.hooksPath -> our hooks" test "$(git config --global core.hooksPath)" = "$HOOKS"
check "  pre-push linked to _chain" test "$(readlink "$HOOKS/pre-push")" = _chain
check "  .module-version written" cmp -s "$SRC/VERSION" "$PG_DIR/.module-version"
git config --global --unset core.hooksPath
check "update after a manual unset" "$SRC/install.sh" --yes
check "  ...leaves the gate off" test -z "$(git config --global core.hooksPath)"
rm "$PG_DIR/.module-version"; check "fresh install turns it on again" "$SRC/install.sh" --yes
check "  ...core.hooksPath -> our hooks" test "$(git config --global core.hooksPath)" = "$HOOKS"
check "  ...no push-to-checkout link" test ! -e "$HOOKS/push-to-checkout"

# repo with a bare remote
git init -q --bare "$T/remote.git"
git clone -q "$T/remote.git" "$T/repo" 2>/dev/null
cd "$T/repo"
echo hello > a.txt; git add a.txt; git commit -qm init
check "clean push passes" git push -q origin main

printf 'token = "%s"\n' "$(ghtok)" > cfg.txt; git add cfg.txt; git commit -qm "add secret"
fails "committed secret (GitHub token) blocks" git push -q origin main
has "  ...output says BLOCK" "BLOCK"
check "  ...remote does not have it" test "$(git -C "$T/remote.git" rev-parse main)" != "$(git rev-parse HEAD)"
check "GATE_SKIP=1 passes" env GATE_SKIP=1 git push -q origin main
check "  ...remote has it" test "$(git -C "$T/remote.git" rev-parse main)" = "$(git rev-parse HEAD)"

git checkout -qb aws
printf 'aws_access_key_id = %s\n' "$(awskey)" > aws.txt; git add aws.txt; git commit -qm aws
fails "committed secret (AWS key) on a new branch blocks" git push -q origin aws
check "  ...--no-verify passes" git push -q --no-verify origin aws
git checkout -q main

echo more >> a.txt; git commit -qam clean
printf 'token = "%s"\n' "$(ghtok)" > notes.txt
fails "untracked file with a secret blocks" git push -q origin main
has "  ...output names the working tree" "uncommitted or untracked"
echo notes.txt > .gitignore; git add .gitignore; git commit -qm ignore
check "gitignored file with a secret does not block" git push -q origin main

# A repo's own .git/hooks/pre-push still runs, and its failure still blocks.
printf '#!/bin/sh\necho ran >> "%s/own-hook.log"\nexit "${OWN_RC:-0}"\n' "$T" > .git/hooks/pre-push; chmod +x .git/hooks/pre-push
echo x >> a.txt; git commit -qam x
check "existing .git/hooks/pre-push: push passes" git push -q origin main
check "  ...and the repo's own hook ran" grep -q ran "$T/own-hook.log"
echo y >> a.txt; git commit -qam y
fails "  ...its failure still blocks" env OWN_RC=1 git push -q origin main
rm .git/hooks/pre-push
printf '#!/bin/sh\necho ran > "%s/own-commit.log"\n' "$T" > .git/hooks/post-commit; chmod +x .git/hooks/post-commit
echo z >> a.txt; git commit -qam z
check "existing .git/hooks/post-commit still runs" grep -q ran "$T/own-commit.log"

# gitleaks missing: warn and allow
printf 'token = "%s"\n' "$(ghtok)" > notes2.txt
check "gitleaks missing: push allowed" env PATH=/usr/bin:/bin git push -q origin main
has "  ...with a warning" "brew install gitleaks"
rm notes2.txt

# internal error: could not run, push allowed
echo w >> a.txt; git commit -qam w
printf '#!/bin/sh\nexit 7\n' > "$T/gitleaks"; chmod +x "$T/gitleaks"
check "gitleaks error: push allowed" env PATH="$T:$PATH" git push -q origin main
has "  ...says could not run" "could not run"

# update: re-run keeps the setting
check "re-run (update)" "$SRC/install.sh" --yes
has "  ...kept core.hooksPath" "Keeping core.hooksPath"

# uninstall restores
check "uninstall" "$SRC/uninstall.sh"
check "  ...core.hooksPath unset" test -z "$(git config --global core.hooksPath)"
check "  ...files kept, .module-version gone" test -f "$PG_DIR/gate.sh" -a ! -f "$PG_DIR/.module-version"
check "  ...push no longer gated" git push -q origin aws
git config --global core.hooksPath /somewhere/else
check "uninstall leaves a foreign hooksPath alone" "$SRC/uninstall.sh" --purge
check "  ...still /somewhere/else" test "$(git config --global core.hooksPath)" = /somewhere/else
check "  ...--purge removed the folder" test ! -e "$PG_DIR"
git config --global --unset core.hooksPath

# --gitconfig scope: written to that file only, remembered on update
INC="$HOME/.gitconfig-work"
check "install --gitconfig <file>" "$SRC/install.sh" --yes --gitconfig "$INC"
check "  ...set in that file" test "$(git config --file "$INC" core.hooksPath)" = "$HOOKS"
check "  ...global untouched" test -z "$(git config --global core.hooksPath)"
check "  ...update keeps that scope" "$SRC/install.sh" --yes
check "  ...global still untouched" test -z "$(git config --global core.hooksPath)"
check "  ...uninstall unsets it there" "$SRC/uninstall.sh" --purge
check "  ...file no longer sets it" test -z "$(git config --file "$INC" core.hooksPath)"

# a hand-made gate in the same folder (no .gitconfig-target) is never overwritten or purged
FOREIGN="$T/foreign-gate"; mkdir -p "$FOREIGN"; echo mine > "$FOREIGN/gate.sh"
fails "install refuses a folder it did not make" env PG_DIR="$FOREIGN" "$SRC/install.sh" --yes
fails "uninstall --purge refuses it too" env PG_DIR="$FOREIGN" "$SRC/uninstall.sh" --purge
check "  ...its gate.sh is untouched" test "$(cat "$FOREIGN/gate.sh")" = mine

echo; echo "$P passed, $F failed"
(( F == 0 ))
