#!/bin/sh
# Starts an isolated test instance of a bundled build: copies the bundle into <scratch>/test.app under
# its own bundle id (UserDefaults and quits then never reach the real app), then launches it with a
# scratch home and vault and a haiku manager.
# Usage: scripts/test-instance.sh [--no-pretrust] [--seed | --seed-skills] <scratch dir> [app bundle]
#        scripts/test-instance.sh --stop <scratch dir>
# --seed also writes a synthetic vault (Tasks.md, Rules.md, one log) and config.json (skips SETUP).
# --seed-skills also seeds the test account ~/.claude-boss-test (shared: one instance at a time, lock file there) with
# synthetic skills bt-<tag>-* in every SKILLS-sheet state, a disabled plugin and skillOverrides (also anthropic-skills:pptx off), plus hiddenSkills in config.json.
# --no-pretrust skips pre-trusting <scratch dir>, so tiles meet Claude Code's folder-trust dialog.
# --stop quits that instance, restores settings.json and installed_plugins.json there, removes the bt-<tag>-* skills, then deletes the scratch dir: only a dir this script created (marker file).
# It runs in the background (BOSS_BACKGROUND=1): it never takes focus. Drive it with scripts/test-drive.swift and
# /api/peek + /api/action type, never System Events (see README, Developing). Prints the app's PID; stop it with --stop.
# The manager is mgr-test-<BOSS_TEST_ID> (default: a checksum of the scratch path; ids keep [a-z0-9-], 24 chars),
# tiles are test-<tag>-<team> (tag: 4 chars from the id; team names then fit in 14 chars) and the preview port
# is the first free one from 47559 + a hash of the id, so parallel instances share none of them.
# Names and preview URL go to stderr; stdout stays the PID.
set -eu
MARK=.boss-test-scratch
usage() { echo "usage: $0 [--no-pretrust] [--seed | --seed-skills] <scratch dir> [app bundle] | --stop <scratch dir>" >&2; exit 64; }
SEED=; SKILLS=; STOP=; NOPRE=
TA=$HOME/.claude-boss-test
[ "${1:-}" = --no-pretrust ] && { NOPRE=1; shift; }
case ${1:-} in --seed) SEED=1; shift ;; --seed-skills) SEED=1 SKILLS=1; shift ;; --stop) STOP=1; shift ;; esac
[ "${1:-}" = --no-pretrust ] && { NOPRE=1; shift; }   # also after --seed
[ $# -ge 1 ] && [ -n "$1" ] || usage

if [ -n "$STOP" ]; then
  [ -d "$1" ] || { echo "no scratch dir at $1" >&2; exit 1; }
  S=$(cd "$1" && pwd -P)
  # ENVIRON, not awk -v: -v would turn a backslash in the path into an escape.
  pids() { ps -axo pid=,command= | APP="$S/test.app/Contents/MacOS/ClaudeBoss" awk '{ c = $0; sub(/^ *[0-9]+ /, "", c); if (index(c, ENVIRON["APP"]) == 1) print $1 }'; }
  P=$(pids)
  [ -z "$P" ] || kill $P
  n=0; while [ -n "$(pids)" ] && [ $n -lt 20 ]; do sleep 0.5; n=$((n + 1)); done
  [ -z "$(pids)" ] || { echo "instance still running (pid $(pids)); not deleting $S" >&2; exit 1; }
  if [ "$S" = / ] || [ "$S" = "$(cd ~ && pwd -P)" ] || [ ! -f "$S/$MARK" ]; then
    echo "stopped the instance; not deleting $S: not a scratch dir made by $0 (no $MARK)" >&2; exit 1
  fi
  # Sessions orphaned by a crashed app still run in $S: name them instead of deleting under them.
  LEFT=$(lsof -a -d cwd -Fpn 2>/dev/null | S="$S" awk '/^p/ { p = substr($0, 2) } /^n/ { d = substr($0, 2); if (d == ENVIRON["S"] || index(d, ENVIRON["S"] "/") == 1) print p }' | tr '\n' ' ')
  [ -z "$LEFT" ] || { echo "processes still running in $S (pid $LEFT); kill them, then --stop again" >&2; exit 1; }
  if [ -d "$S/skills-backup" ]; then python3 -I - "$S" "$TA" <<'PY' || { echo "could not restore $TA; not deleting $S (backup in $S/skills-backup)" >&2; exit 1; }
import os, shutil, sys
s, t = sys.argv[1], sys.argv[2]
b, lock = s + "/skills-backup", t + "/.boss-seed-skills.lock"
# Only the instance that took the lock (or a lock removed by hand) restores: another one's backup would clobber its files.
if os.path.exists(lock) and open(lock).read() != s:
    sys.exit("%s is seeded by %s now; restore %s by hand" % (t, open(lock).read(), b))
for f in ("settings.json", "plugins/installed_plugins.json"):
    src = b + "/" + os.path.basename(f)
    if os.path.exists(src): shutil.copy2(src, t + "/" + f)
    elif os.path.exists(t + "/" + f): os.remove(t + "/" + f)
for d in open(b + "/created").read().split("\n"):
    if d: shutil.rmtree(d, ignore_errors=True)
for d in ("/skills",):  # only if seeding made it (left empty)
    try: os.rmdir(t + d)
    except OSError: pass
if os.path.exists(lock): os.remove(lock)
PY
  fi
  rm -rf "${S:?}"
  echo "stopped and deleted $S" >&2
  exit 0
fi

# The marker goes only into a dir this script creates (or finds empty): --seed and --stop act on nothing else.
if [ ! -e "$1" ] || [ -z "$(ls -A "$1")" ]; then mkdir -p "$1" && : > "$1/$MARK"; fi
S=$(cd "$1" && pwd -P)
SRC=${2:-"$(cd "$(dirname "$0")/.." && pwd)/build/Claude Boss.app"}
[ -d "$SRC" ] || { echo "no bundle at $SRC (run scripts/bundle.sh)" >&2; exit 1; }

# Same cleanup as the app (Setup.swift), so the printed names are the real ones.
ID=$(printf %s "${BOSS_TEST_ID:-}" | tr A-Z a-z | tr -cd a-z0-9- | cut -c1-24)
[ -n "$ID" ] || ID=$(printf %s "$S" | cksum | cut -d" " -f1)
# ponytail: a 4-char hash can collide (1 in 1.7M per pair); the port is checked free, the tag is not.
set -- $(python3 -I -c '
import socket, sys, zlib
c = zlib.crc32(sys.argv[1].encode())
tag = "".join("0123456789abcdefghijklmnopqrstuvwxyz"[c // 36 ** i % 36] for i in range(4))
def free(n):
    with socket.socket() as s:
        try: s.bind(("127.0.0.1", n)); return True
        except OSError: return False
print(tag, next(p for p in (47559 + (c + i) % 400 for i in range(400)) if free(p)))' "$ID")
TAG=$1 PORT=$2
# The Home edition's test instance has its own names and support dir (Edition.swift).
if [ "$(plutil -extract BossEdition raw "$SRC/Contents/Info.plist" 2>/dev/null || true)" = home ]; then
  ED=home- MGR=homemgr-test SUP=ClaudeBoss-home-test
else
  ED= MGR=mgr-test SUP=ClaudeBoss-test
fi
PRE="${ED}test-$TAG-"

if [ -n "$SEED" ]; then
  [ -f "$S/$MARK" ] || { echo "refusing to seed $S: not a scratch dir made by $0 (no $MARK)" >&2; exit 1; }
  # Synthetic content only: test sessions run with the real $HOME, so a copied rule or task acts on real things.
  V="$S/vault/AI/Claude Boss"; CFG="$S/home/Library/Application Support/$SUP"
  mkdir -p "$V/Logs" "$S/projects/demo" "$CFG"
  printf '# Tasks\n- [ ] Write hello.txt in the scratch project | demo | %s/projects/demo ^t0001\n- [ ] Count the words in hello.txt ^t0002\n' "$S" > "$V/Tasks.md"
  printf '# Rules\n- Test instance. Only touch files under %s/projects.\n' "$S" > "$V/Rules.md"
  printf '# demo\n\n## Plan\n- [x] 1. Create file\n- [ ] 2. Check it\n' > "$V/Logs/${PRE}demo.md"
  python3 -I -c 'import json, sys; s = sys.argv[1]
json.dump({"name": "Test", "workspace": s + "/vault", "projectsDir": s + "/projects", "autoTrust": False, "gcloud": False}, open(sys.argv[2], "w"))' "$S" "$CFG/config.json"
fi

if [ -n "$SKILLS" ]; then
  # Home test instances read the real personal account (Edition.swift): never seed that.
  [ -z "$ED" ] || { echo "--seed-skills: work bundle only (a Home instance reads ~/.claude-personal)" >&2; exit 1; }
  # Synthetic only, in the test account (never ~/.claude): one skill per SKILLS-sheet state.
  python3 -I - "$S" "$TAG" "$TA" "$HOME/.claude" "$CFG/config.json" <<'PY' || exit 1
import json, os, shutil, sys
s, tag, t, real, cfg = sys.argv[1:6]
if os.path.realpath(t) == os.path.realpath(real): sys.exit("refusing to seed skills: %s is the real ~/.claude" % t)
os.makedirs(t + "/plugins", exist_ok=True)
def load(f, d):
    try: return json.load(open(f))
    except (OSError, ValueError): return d
for f in ("settings.json", "plugins/installed_plugins.json"):
    if os.path.exists(t + "/" + f) and not isinstance(load(t + "/" + f, None), dict):
        sys.exit("refusing to seed skills: %s/%s is not a JSON object" % (t, f))
b, p = s + "/skills-backup", "bt-" + tag
created = [t + "/skills/" + p + n for n in ("-on", "-off", "-nameonly", "-slashonly", "-hidden")]
if any(os.path.exists(d) for d in created): sys.exit("refusing to seed skills: %s/skills/%s-* already exist" % (t, p))
# Backup first, lock last: --stop restores whenever skills-backup exists, so a failure before the lock leaves none.
os.makedirs(b)
for f in ("settings.json", "plugins/installed_plugins.json"):
    if os.path.exists(t + "/" + f): shutil.copy2(t + "/" + f, b + "/" + os.path.basename(f))
open(b + "/created", "w").write("\n".join(created) + "\n")
lock = t + "/.boss-seed-skills.lock"
try: fd = os.open(lock, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
except FileExistsError:
    shutil.rmtree(b)
    sys.exit("refusing to seed skills: %s already seeded by %s (--stop that one; delete the lock only if that dir is gone)" % (t, open(lock).read()))
os.write(fd, s.encode()); os.close(fd)
def skill(d):
    os.makedirs(d)
    n = os.path.basename(d)
    open(d + "/SKILL.md", "w").write("---\nname: %s\ndescription: Synthetic test skill, does nothing.\n---\nSynthetic test skill.\n" % n)
for d in created: skill(d)
skill(s + "/plugin/" + p + "-plug/skills/" + p + "-plugskill")
st = load(t + "/settings.json", {})
st.setdefault("skillOverrides", {}).update({p + "-off": "off", p + "-nameonly": "name-only",
    p + "-slashonly": "user-invocable-only",
    # Claude Code deletes unknown folders under skills/synced at session start, so the synced case
    # turns off a real synced skill of the test account (restored on --stop).
    "anthropic-skills:pptx": "off"})
st.setdefault("enabledPlugins", {})[p + "-plug@bt"] = False
json.dump(st, open(t + "/settings.json", "w"), indent=2)
ip = load(t + "/plugins/installed_plugins.json", {"version": 2, "plugins": {}})
ip.setdefault("plugins", {})[p + "-plug@bt"] = [{"scope": "user", "installPath": s + "/plugin/" + p + "-plug"}]
json.dump(ip, open(t + "/plugins/installed_plugins.json", "w"), indent=2)
c = json.load(open(cfg)); c["hiddenSkills"] = [p + "-hidden"]; json.dump(c, open(cfg, "w"))
PY
fi

rm -rf "${S:?}/test.app"
cp -R "$SRC" "$S/test.app"
plutil -replace CFBundleIdentifier -string com.peterv.claudeboss.test "$S/test.app/Contents/Info.plist"
codesign --force --sign - "$S/test.app" 2>/dev/null
mkdir -p "$S/home" "$S/vault/AI/Claude Boss"
# Pre-trust the scratch folder in the test account (sessions run with CLAUDE_CONFIG_DIR=~/.claude-boss-test),
# so the manager and teams under it skip Claude Code's folder-trust prompt. No account file yet: log in there first.
# A test session still running from another instance may rewrite the file at the same moment (prompt comes back).
[ -n "$NOPRE" ] || python3 -I - "$S" "$HOME/.claude-boss-test/.claude.json" <<'PY' || echo "warning: could not pre-trust $S" >&2
import json, os, shutil, sys
s, f = sys.argv[1], sys.argv[2]
if os.path.exists(f):
    d = json.load(open(f))
    d.setdefault("projects", {}).setdefault(s, {})["hasTrustDialogAccepted"] = True
    json.dump(d, open(f + ".boss-tmp", "w"), indent=2)
    shutil.copymode(f, f + ".boss-tmp"); os.replace(f + ".boss-tmp", f)
PY
echo "manager: $MGR-$ID" >&2
echo "tiles: $PRE<team> (team names up to $((24 - ${#PRE})) chars)" >&2
echo "preview: http://127.0.0.1:$PORT/<team>/" >&2
env -u BOSS_PORT -u BOSS_API_TOKEN -u BOSS_TOKEN -u BOSS_BIN -u BOSS_CURLRC -u BOSS_SESSION -u CLAUDECODE -u CLAUDE_CONFIG_DIR \
  BOSS_TEST_ID="$ID" BOSS_TEST_TAG="$TAG" BOSS_PREVIEW_PORT="$PORT" \
  CFFIXED_USER_HOME="$S/home" BOSS_VAULT="$S/vault" BOSS_MANAGER_MODEL="${BOSS_MANAGER_MODEL:-haiku}" BOSS_BACKGROUND="${BOSS_BACKGROUND:-1}" \
  "$S/test.app/Contents/MacOS/ClaudeBoss" > "$S/app.log" 2>&1 &
echo $!
