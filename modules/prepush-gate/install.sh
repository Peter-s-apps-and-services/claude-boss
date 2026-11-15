#!/bin/bash
# Installs the optional prepush-gate module: copies gate.sh + hooks/_chain to
# ~/.claude/automation/prepush-gate, links every git hook name to _chain and points core.hooksPath
# at that hooks dir. Default scope: your global git config. --gitconfig <file> writes it into that
# file instead (e.g. one your ~/.gitconfig includes only for some folders). Never overrides an
# existing core.hooksPath that isn't ours. The scope is remembered, so a re-run (update) re-copies the
# files and keeps it. scripts/install.sh re-runs this with --yes when VERSION changes.
# Needs: git; gitleaks (brew install gitleaks) for the scan itself, else pushes are allowed with a warning.
# Test hooks: PG_DIR (install dir), PG_GITCONFIG (same as --gitconfig).
set -euo pipefail
SRC="$(cd "$(dirname "$0")" && pwd)"
DIR="${PG_DIR:-$HOME/.claude/automation/prepush-gate}"
HOOKS="$DIR/hooks"
CFG="${PG_GITCONFIG:-}"
while (( $# )); do
  case "$1" in
    --yes) ;;   # no questions; accepted for scripts/install.sh
    --gitconfig) CFG="${2:?--gitconfig needs a file}"; shift ;;
    *) echo "usage: $0 [--yes] [--gitconfig <file>]" >&2; exit 2 ;;
  esac
  shift
done

# A folder with files but no .gitconfig-target was not made by this module (e.g. a hand-made gate): leave it alone.
if [[ -n "$(ls -A "$DIR" 2>/dev/null)" && ! -f "$DIR/.gitconfig-target" ]]; then
  echo "$DIR exists but was not installed by this module; not touching it. Move it away or set PG_DIR." >&2; exit 1
fi
# Scope: explicit choice, else the one remembered from the first install, else global.
SCOPE_FILE="$DIR/.gitconfig-target"
if [[ -z "$CFG" && -f "$SCOPE_FILE" ]]; then CFG=$(cat "$SCOPE_FILE"); [[ "$CFG" == global ]] && CFG=""; fi
if [[ -n "$CFG" ]]; then
  CFG="${CFG/#\~/$HOME}"
  [[ "$CFG" == /* ]] || CFG="$PWD/$CFG"
  GIT_CFG=(git config --file "$CFG"); WHERE="$CFG"
else
  GIT_CFG=(git config --global); WHERE="global git config"
fi

# Refuse before changing anything if someone else's hooksPath is set.
CUR=$("${GIT_CFG[@]}" --get core.hooksPath 2>/dev/null || true)
if [[ -n "$CUR" && "$CUR" != "$HOOKS" ]]; then
  echo "core.hooksPath is already '$CUR' in $WHERE; not overriding it. Unset it first, or use --gitconfig <file>." >&2; exit 1
fi
# --global reads only ~/.gitconfig: also check ~/.config/git/config, included files and /etc/gitconfig.
while IFS= read -r G; do
  if [[ -n "$G" && "$G" != "$HOOKS" ]]; then echo "core.hooksPath is already '$G' (git config --show-origin --get-all core.hooksPath); not overriding it." >&2; exit 1; fi
done < <(cd / && git config --includes --get-all core.hooksPath 2>/dev/null || true)
[[ -z "$CFG" || -d "$(dirname "$CFG")" ]] || { echo "folder of $CFG does not exist" >&2; exit 1; }

mkdir -p "$HOOKS"
echo "${CFG:-global}" > "$SCOPE_FILE"   # first: marks the folder as ours even if a later step fails
# temp + mv: a new inode, so a bash already reading the old file is never handed new code
cp "$SRC/gate.sh" "$DIR/.gate.sh.new"; chmod +x "$DIR/.gate.sh.new"; mv -f "$DIR/.gate.sh.new" "$DIR/gate.sh"
cp "$SRC/hooks/_chain" "$HOOKS/._chain.new"; chmod +x "$HOOKS/._chain.new"; mv -f "$HOOKS/._chain.new" "$HOOKS/_chain"
# Client hooks only. Receive-side ones (push-to-checkout, proc-receive...) change git's behaviour just by
# existing, and reference-transaction / post-index-change would start bash on every ref or index write.
for h in applypatch-msg commit-msg post-applypatch post-checkout post-commit post-merge post-rewrite \
  pre-applypatch pre-auto-gc pre-commit pre-merge-commit pre-push pre-rebase prepare-commit-msg sendemail-validate; do
  ln -sfn _chain "$HOOKS/$h"
done

if [[ "$CUR" == "$HOOKS" ]]; then echo "Keeping core.hooksPath in $WHERE"
elif [[ -f "$DIR/.module-version" ]]; then echo "core.hooksPath was unset by hand; leaving the gate off (run install.sh without .module-version, or uninstall.sh)"
else "${GIT_CFG[@]}" core.hooksPath "$HOOKS"; echo "Set core.hooksPath=$HOOKS in $WHERE"; fi
if ! command -v gitleaks >/dev/null 2>&1; then echo "warning: gitleaks not installed; pushes are allowed unscanned until you run: brew install gitleaks" >&2
elif ! gitleaks dir --help >/dev/null 2>&1; then echo "warning: gitleaks is too old (needs 8.19+ for 'gitleaks dir'); pushes are allowed unscanned until you run: brew upgrade gitleaks" >&2; fi
cp "$SRC/VERSION" "$DIR/.module-version"
echo "prepush-gate $(cat "$SRC/VERSION") installed. Bypass one push: GATE_SKIP=1 git push (or --no-verify)."
echo "A repo with its own local core.hooksPath (husky etc.) is not covered."
