#!/usr/bin/env bash
# prepush-gate: gitleaks secret scan before a push. Run by hooks/_chain, or by hand in any repo:
#   gate.sh [sha...]        default HEAD
# Scans (a) the given commits minus everything any remote already has, and (b) uncommitted and
# untracked files (never .gitignored ones). A repo's .gitleaks.toml and .gitleaksignore are honoured.
# Exit: 0 clean (or gitleaks not installed: warns), 1 a finding (blocks), anything else = could not run.
set -uo pipefail
[ "${GATE_SKIP:-}" = 1 ] && { echo "prepush-gate: skipped (GATE_SKIP=1)"; exit 0; }
if ! command -v gitleaks >/dev/null 2>&1; then
  echo "prepush-gate: gitleaks not installed, push NOT scanned for secrets (brew install gitleaks)" >&2; exit 0
fi
ROOT=$(git rev-parse --show-toplevel) || exit 2
cd "$ROOT" || exit 2
(( $# )) || set -- HEAD
TMP=$(mktemp -d "${TMPDIR:-/tmp}/prepush-gate.XXXXXX") || exit 2
trap 'rm -rf "$TMP"' EXIT
FOUND=0 FAILED=0
LEAK=42   # gitleaks' exit code for findings; any other non-zero exit is an error, not a finding

# (a) commits no remote has yet: every finding is new.
gitleaks git --no-banner --redact -v --exit-code "$LEAK" --log-opts="$* --not --remotes" "$ROOT" >"$TMP/git.log" 2>&1
case $? in
  0) echo "prepush-gate: PASS commits" ;;
  "$LEAK") echo "prepush-gate: FAIL secret in the commits being pushed"; sed 's/^/    /' "$TMP/git.log" | head -40; FOUND=1 ;;
  *) echo "prepush-gate: could not scan commits"; sed 's/^/    /' "$TMP/git.log" | tail -5; FAILED=1 ;;
esac

# (b) working tree: files changed vs HEAD plus untracked, non-ignored ones, copied to a temp dir.
mkdir -p "$TMP/wt"; N=0
while IFS= read -r -d '' f; do
  [ -f "$f" ] && [ ! -L "$f" ] && [ ! -e "$TMP/wt/$f" ] || continue
  mkdir -p "$TMP/wt/$(dirname "$f")" && cp -- "$f" "$TMP/wt/$f" && N=$((N+1))
done < <(git diff --name-only -z HEAD 2>/dev/null; git ls-files -z -o --exclude-standard)
if (( N > 0 )); then
  ARGS=(); [ -f "$ROOT/.gitleaks.toml" ] && ARGS+=(-c "$ROOT/.gitleaks.toml")
  [ -f "$ROOT/.gitleaksignore" ] && ARGS+=(--gitleaks-ignore-path "$ROOT")
  (cd "$TMP/wt" && gitleaks dir --no-banner --redact -v --exit-code "$LEAK" --max-target-megabytes 5 ${ARGS[@]+"${ARGS[@]}"} .) >"$TMP/wt.log" 2>&1
  case $? in
    0) echo "prepush-gate: PASS working tree ($N file(s))" ;;
    "$LEAK") echo "prepush-gate: FAIL secret in an uncommitted or untracked file"; sed 's/^/    /' "$TMP/wt.log" | head -40; FOUND=1 ;;
    *) echo "prepush-gate: could not scan the working tree"; sed 's/^/    /' "$TMP/wt.log" | tail -5; FAILED=1 ;;
  esac
fi

(( FOUND )) && { echo "BLOCK: secret found. Remove it (and rewrite the commit), or bypass once: GATE_SKIP=1 git push"; exit 1; }
(( FAILED )) && exit 2
exit 0
