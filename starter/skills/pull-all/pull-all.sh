#!/usr/bin/env bash
# Fast-forward every git repo under a folder. Never merges, rebases, stashes,
# or touches a dirty working tree — anything that isn't a clean fast-forward
# is reported and skipped so the user decides.
#
# Usage: pull-all.sh [folder] [maxdepth]   (defaults: current dir, 3)
set -u

root="${1:-.}"
depth="${2:-3}"
if [ ! -d "$root" ]; then
  echo "error: not a directory: $root" >&2
  exit 2
fi

# Pull logic for one repo; `return` = done with this repo.
sync_repo() {
  local repo="$1" name="$2"

  if ! git -C "$repo" fetch --quiet --prune 2>/dev/null; then
    echo "FAIL     $name  (fetch failed: auth/network/no remote)"
    return
  fi

  branch="$(git -C "$repo" symbolic-ref --short -q HEAD)"
  if [ -z "$branch" ]; then
    echo "SKIP     $name  (detached HEAD)"
    return
  fi

  # Also fast-forward the default branch when it isn't checked out, so
  # switching back to it later is already current. `fetch origin main:main`
  # refuses anything but a fast-forward, so it can't lose local commits.
  default="$(git -C "$repo" symbolic-ref --short -q refs/remotes/origin/HEAD | sed 's#^origin/##')"
  extra=""
  if [ -n "$default" ] && [ "$default" != "$branch" ]; then
    if git -C "$repo" show-ref --verify -q "refs/heads/$default"; then
      if git -C "$repo" fetch --quiet origin "$default:$default" 2>/dev/null; then
        extra="; $default fast-forwarded"
      else
        extra="; $default diverged, not updated"
      fi
    fi
  fi

  if ! git -C "$repo" rev-parse -q --verify '@{u}' >/dev/null 2>&1; then
    echo "SKIP     $name  ($branch has no upstream$extra)"
    return
  fi

  read -r behind ahead < <(git -C "$repo" rev-list --left-right --count '@{u}...HEAD')
  if [ "$behind" -eq 0 ]; then
    if [ "$ahead" -eq 0 ]; then
      echo "OK       $name  ($branch up to date$extra)"
    else
      echo "OK       $name  ($branch up to date, $ahead unpushed$extra)"
    fi
    return
  fi

  if [ "$ahead" -gt 0 ]; then
    echo "DIVERGED $name  ($branch: $behind behind, $ahead ahead — needs manual merge/rebase$extra)"
    return
  fi

  if [ -n "$(git -C "$repo" status --porcelain --untracked-files=no)" ]; then
    echo "DIRTY    $name  ($branch: $behind behind, uncommitted changes — not pulled$extra)"
    return
  fi

  if git -C "$repo" merge --ff-only --quiet '@{u}' 2>/dev/null; then
    echo "PULLED   $name  ($branch: +$behind commits$extra)"
  else
    echo "FAIL     $name  ($branch: fast-forward failed$extra)"
  fi
}

# Prune node_modules: vendored packages sometimes ship a .git and would
# show up as bogus repos.
find "$root" -maxdepth "$depth" -name node_modules -prune -o -name .git -print 2>/dev/null |
  sort | while read -r gitpath; do
  repo="$(dirname "$gitpath")"
  name="${repo#"$root"/}"
  sync_repo "$repo" "$name"
done
