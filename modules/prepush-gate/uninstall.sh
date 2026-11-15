#!/bin/bash
# Removes the prepush-gate: unsets core.hooksPath only where it points to our hooks dir (the scope
# install.sh used, and the global config). Keeps ~/.claude/automation/prepush-gate unless --purge.
# Test hooks as in install.sh.
set -euo pipefail
DIR="${PG_DIR:-$HOME/.claude/automation/prepush-gate}"
HOOKS="$DIR/hooks"
CFG="${PG_GITCONFIG:-}"; PURGE=0
while (( $# )); do
  case "$1" in
    --purge) PURGE=1 ;;
    --yes) ;;
    --gitconfig) CFG="${2:?--gitconfig needs a file}"; shift ;;
    *) echo "usage: $0 [--purge] [--gitconfig <file>]" >&2; exit 2 ;;
  esac
  shift
done
# A folder with files but no .gitconfig-target was not made by this module (e.g. a hand-made gate): leave it alone.
if [[ -n "$(ls -A "$DIR" 2>/dev/null)" && ! -f "$DIR/.gitconfig-target" ]]; then
  echo "$DIR exists but was not installed by this module; not touching it. Move it away or set PG_DIR." >&2; exit 1
fi
if [[ -z "$CFG" && -f "$DIR/.gitconfig-target" ]]; then CFG=$(cat "$DIR/.gitconfig-target"); [[ "$CFG" == global ]] && CFG=""; fi

unset_if_ours() { # git config args...
  local cur; cur=$("$@" --get core.hooksPath 2>/dev/null || true)
  if [[ "$cur" == "$HOOKS" ]]; then "$@" --unset core.hooksPath; echo "Unset core.hooksPath (${*:3})"; fi
}
[[ -n "$CFG" && -f "$CFG" ]] && unset_if_ours git config --file "$CFG"
unset_if_ours git config --global

if (( PURGE )); then rm -rf "$DIR"; echo "Removed $DIR"
else rm -f "$DIR/.module-version"; echo "prepush-gate off; files kept in $DIR (--purge deletes them)"; fi
