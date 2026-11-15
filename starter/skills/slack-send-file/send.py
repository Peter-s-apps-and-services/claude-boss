#!/usr/bin/env python3
"""Send a local file on Slack as the user (user token), to a person's DM or a channel.

  python3 send.py FILE --to "Alex" | U0123 | alex@example.com | C0123 [--comment "text"] [--thread TS] [--yes]
  python3 send.py test        offline self-check

Dry run unless --yes. Stdlib only.
Token: SLACK_USER_TOKEN in ${CLAUDE_CONFIG_DIR:-~/.claude}/automation/slack-send-file/.env (never printed).
Upload flow: files.getUploadURLExternal -> POST bytes -> files.completeUploadExternal.
"""
import json, os, re, sys, urllib.error, urllib.parse, urllib.request
from pathlib import Path

ENV = Path(os.environ.get("CLAUDE_CONFIG_DIR") or Path.home() / ".claude").expanduser() / "automation/slack-send-file/.env"
API = "https://slack.com/api/"

MAX_BYTES = 10 * 1024 * 1024
ALLOWED = {".png", ".jpg", ".jpeg", ".gif", ".webp", ".pdf", ".txt", ".log", ".csv", ".json", ".md", ".html", ".zip"}
SECRET_NAMES = re.compile(r"(^\.env|\.pem$|\.key$|\.p12$|\.pfx$|^id_(rsa|ed25519|ecdsa)|credentials.*\.json$|token.*\.json$|secret)", re.I)
# Token prefixes are case-sensitive ((?-i:...)): base64 image data otherwise matches "aKia..." as an AWS key.
SECRET_TEXT = re.compile(r"(-----BEGIN [A-Z ]*PRIVATE KEY-----|(?-i:AKIA[0-9A-Z]{16}|xox[abp]-[0-9A-Za-z-]{10,}|ghp_[0-9A-Za-z]{36}"
                         r"|sk-[A-Za-z0-9_-]{20,}|AIza[0-9A-Za-z_-]{35})|(api[_-]?key|secret|password|passwd|token)(?:\\*['\"])?\s*[:=]\s*(?:\\*['\"])*[^\s'\"]{8,}|Bearer\s+[A-Za-z0-9._~+/=-]{16,})", re.I)
MAGIC = {".png": [b"\x89PNG\r\n\x1a\n"], ".jpg": [b"\xff\xd8\xff"], ".jpeg": [b"\xff\xd8\xff"], ".gif": [b"GIF8"],
         ".webp": [b"RIFF"], ".pdf": [b"%PDF"], ".zip": [b"PK\x03\x04"]}
TEXTY = {".txt", ".log", ".csv", ".json", ".md", ".html"}


def check(path):
    """Return a refusal reason, or None if the file may be uploaded."""
    p = Path(path)
    if not p.is_file():
        return "not a file"
    if SECRET_NAMES.search(p.name):
        return "file name looks like a secret/credential"
    if p.suffix.lower() not in ALLOWED:
        return f"type {p.suffix or '(none)'} not allowed ({', '.join(sorted(ALLOWED))})"
    n = p.stat().st_size
    if n == 0:
        return "empty file"
    if n > MAX_BYTES:
        return f"{n / 1e6:.1f} MB > {MAX_BYTES // 1024 // 1024} MB limit"
    head = p.read_bytes()[:16]
    if p.suffix.lower() in MAGIC and not any(head.startswith(m) for m in MAGIC[p.suffix.lower()]):
        return f"content is not a real {p.suffix} file (corrupt or renamed)"
    if p.suffix.lower() in TEXTY:
        return secret_in(p.read_text(errors="ignore"))
    if p.suffix.lower() == ".zip":
        import zipfile
        try:
            with zipfile.ZipFile(p) as z:
                for m in z.namelist():
                    if SECRET_NAMES.search(Path(m).name):
                        return f"zip member {m!r} looks like a secret/credential"
                    if Path(m).suffix.lower() in (".zip", ".tar", ".gz", ".tgz", ".7z", ".rar", ".jar"):
                        return f"zip member {m!r} is a nested archive (not scanned)"
                    if Path(m).suffix.lower() in MAGIC:           # binary images/pdf: no text to scan
                        continue
                    with z.open(m) as fh:                         # bounded read: no zip-bomb blowup
                        r = secret_in(fh.read(MAX_BYTES).decode(errors="ignore"))
                    if r:
                        return f"zip member {m!r}: {r}"
        except zipfile.BadZipFile:
            return "corrupt zip"
    return None


def secret_in(text):
    """Name the kind of secret found, never echo any of it."""
    m = SECRET_TEXT.search(text or "")
    if not m:
        return None
    s = m.group(0)
    kind = ("private key" if "PRIVATE KEY" in s else "AWS key" if s.startswith("AKIA") else "Slack token" if s.startswith("xox")
            else "GitHub token" if s.startswith("ghp_") else "API key (sk-)" if s.startswith("sk-")
            else "Google API key" if s.startswith("AIza") else "credential assignment")
    return f"content looks like a secret ({kind})"


def size(n):
    return f"{n} B" if n < 1024 else f"{n / 1024:.0f} KB" if n < 1024 * 1024 else f"{n / 1024 / 1024:.1f} MB"


def token():
    if not ENV.is_file():
        return None
    for line in ENV.read_text().splitlines():
        k, _, v = line.partition("=")
        if k.strip() == "SLACK_USER_TOKEN":
            return v.strip().strip("'\"") or None
    return None


def call(tok, method, **params):
    req = urllib.request.Request(API + method, data=urllib.parse.urlencode(params).encode(),
                                 headers={"Authorization": f"Bearer {tok}"})
    with urllib.request.urlopen(req, timeout=30) as r:
        res = json.load(r)
    if not res.get("ok"):
        raise SystemExit(f"FAILED {method}: {res.get('error')}" + (f" (needs {res['needed']})" if res.get("needed") else ""))
    return res


def kind(to):
    """Classify a --to value without the network."""
    if re.fullmatch(r"[UW](?=[A-Z]*\d)[A-Z0-9]{8,}", to):
        return "user_id"
    if re.fullmatch(r"[CGD](?=[A-Z]*\d)[A-Z0-9]{8,}", to):
        return "channel_id"
    if re.fullmatch(r"[^@\s]+@[^@\s]+\.\w+", to):
        return "email"
    return "name"


def find_user(tok, to):
    """Return (user_id, label). Refuses on zero or several matches."""
    k = kind(to)
    if k == "user_id":
        u = call(tok, "users.info", user=to)["user"]
        return u["id"], u.get("real_name") or u["name"]
    if k == "email":
        u = call(tok, "users.lookupByEmail", email=to)["user"]
        return u["id"], u.get("real_name") or u["name"]
    want, hits, cursor = to.lower().lstrip("@"), [], ""
    while True:
        res = call(tok, "users.list", limit=200, cursor=cursor)
        for u in res["members"]:
            if u.get("deleted") or u.get("is_bot") or u["id"] == "USLACKBOT":
                continue
            names = {u["name"].lower(), (u.get("real_name") or "").lower(), (u["profile"].get("display_name") or "").lower()}
            if want in names or any(n.split()[:1] == [want] for n in names if n):
                hits.append(u)
        cursor = res.get("response_metadata", {}).get("next_cursor")
        if not cursor:
            break
    if len(hits) != 1:
        found = ", ".join(f"{u.get('real_name') or u['name']} ({u['id']})" for u in hits) or "nobody"
        raise SystemExit(f"REFUSE --to {to!r}: matched {found}. Use a user id or email.")
    return hits[0]["id"], hits[0].get("real_name") or hits[0]["name"]


def main(argv):
    if argv[:1] == ["test"]:
        return test()
    args = {"comment": "", "thread": None, "to": None}
    files, yes, i = [], False, 0
    while i < len(argv):
        a = argv[i]
        if a in ("--to", "--comment", "--thread"):
            if i + 1 >= len(argv):
                raise SystemExit(f"{a} needs a value")
            args[a[2:]] = argv[i + 1]
            i += 2
            continue
        if a == "--yes":
            yes = True
        elif a.startswith("--"):
            raise SystemExit(f"unknown option {a}")
        else:
            files.append(a)
        i += 1
    if len(files) != 1 or not args["to"]:
        raise SystemExit(__doc__)
    f = Path(files[0]).expanduser()
    if (r := check(f)) or (r := secret_in(args["comment"])):
        raise SystemExit(f"REFUSE {f}: {r}")
    print(f"FILE {f} ({size(f.stat().st_size)})")

    tok = token()
    if not tok:
        raise SystemExit(f"NO TOKEN: put SLACK_USER_TOKEN=xoxp-... in {ENV} (see SETUP.md)")
    if not tok.startswith("xoxp-"):
        raise SystemExit("REFUSE: token is not a user token (xoxp-); files must be posted as the user, not a bot")
    me = call(tok, "auth.test")
    print(f"AS   {me['user']} ({me['user_id']}) in {me['team']}")

    if kind(args["to"]) == "channel_id":
        channel, label = args["to"], args["to"]
    else:
        uid, label = find_user(tok, args["to"])
        label = f"{label} ({uid}) DM"
        channel = None if not yes else call(tok, "conversations.open", users=uid)["channel"]["id"]
    print(f"TO   {label}" + (f", thread {args['thread']}" if args["thread"] else ""))
    if args["comment"]:
        print(f"TEXT {args['comment']}")
    if not yes:
        print("DRY RUN: nothing sent. Re-run with --yes to send.")
        return 0

    data = f.read_bytes()
    up = call(tok, "files.getUploadURLExternal", filename=f.name, length=len(data))
    req = urllib.request.Request(up["upload_url"], data=data, headers={"Content-Type": "application/octet-stream"})
    with urllib.request.urlopen(req, timeout=120) as r:
        if r.status != 200:
            raise SystemExit(f"FAILED upload: HTTP {r.status}")
    params = {"files": json.dumps([{"id": up["file_id"], "title": f.name}]), "channel_id": channel}
    if args["comment"]:
        params["initial_comment"] = args["comment"]
    if args["thread"]:
        params["thread_ts"] = args["thread"]
    done = call(tok, "files.completeUploadExternal", **params)["files"][0]
    link = done.get("permalink") or call(tok, "files.info", file=up["file_id"])["file"]["permalink"]
    print(f"SENT {link}")
    return 0


def test():
    import tempfile, zipfile
    assert kind("U09M841GUA1") == "user_id" and kind("D0123ABCD") == "channel_id" and kind("C0123ABCD") == "channel_id"
    assert kind("DANIELLE") == "name" and kind("WILLIAM") == "name" and kind("GABRIELLE") == "name"
    assert kind("alex@example.com") == "email" and kind("Alex") == "name" and kind("@alex") == "name"
    assert secret_in("here is xox" + "p-1234567890-abcdef") and secret_in("see the report") is None
    assert secret_in(r'{"password": "\"hunter2hunter2"}') and secret_in(r'{\"token\": \"abcdefghijklmnop99\"}')  # escaped quotes
    assert secret_in("password=short") is None and secret_in("x" + "aKiab1EWrRwVkRabcdefgh" + "y") is None
    r = secret_in("AKIAABCDEFGHIJKLMNOP")  # gitleaks:allow
    assert r == "content looks like a secret (AWS key)" and "AKIA" not in r                  # never echo the secret
    d = Path(tempfile.mkdtemp())
    (d / "shot.png").write_bytes(b"\x89PNG\r\n\x1a\n....")
    (d / "fake.png").write_bytes(b"not a png")
    (d / ".env").write_text("A=1")
    (d / "server.key").write_text("x")
    (d / "run.log").write_text("ok line\napi_key = 'abcdefghijklmnop1234'\n")  # gitleaks:allow
    (d / "clean.log").write_text("all good\n")
    (d / "empty.txt").write_text("")
    (d / "tool.exe").write_bytes(b"MZ")
    (d / "big.txt").write_bytes(b"a" * (MAX_BYTES + 1))
    with zipfile.ZipFile(d / "bundle.zip", "w") as z:
        z.writestr("app/.env", "X=1")
    with zipfile.ZipFile(d / "ok.zip", "w") as z:
        z.writestr("run.log", "fine")
    assert check(d / "shot.png") is None and check(d / "clean.log") is None and check(d / "ok.zip") is None
    for f in (".env", "server.key", "run.log", "empty.txt", "tool.exe", "missing.png", "fake.png", "big.txt", "bundle.zip"):
        assert check(d / f), f
    assert size(500) == "500 B" and size(2048) == "2 KB"
    assert ENV.name == ".env" and ENV.parent.name == "slack-send-file"
    print("test OK")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except urllib.error.URLError as e:
        sys.exit(f"FAILED network: {e}")
