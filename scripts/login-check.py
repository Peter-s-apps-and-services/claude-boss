#!/usr/bin/env python3
"""START DAY login health check: one status line per login; changes no login, never prints a token.

    python3 -I login-check.py              # gcloud, application-default credentials, MCP connectors
    python3 -I login-check.py --selftest   # parser self-check

Each line: "<name>: OK | EXPIRED (...) | NEEDS LOGIN (...) | FAILED (...) | NOT INSTALLED | NOT CONFIGURED | TIMEOUT | ERROR (...)".
The last line is "LOGIN: <one command for every expired gcloud login>" or "LOGIN: none";
a connector that needs login adds "RECONNECT: <names> ..." (no shell command can do that).
"""
import calendar, os, re, shutil, sqlite3, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor

CONNECTORS = ["Gmail", "Slack", "Atlassian", "Calendar"]
GCLOUD_DIR = os.path.expanduser(os.environ.get("CLOUDSDK_CONFIG", "~/.config/gcloud"))
# Only phrases that mean "log in again"; a network error stays ERROR so no needless login popup.
EXPIRED_HINTS = ("reauthentication", "invalid_grant", "invalid_rapt", "no credentialed accounts", "gcloud auth login",
                 "gcloud auth application-default login")


def ago(ts):
    s = max(0, int(time.time() - ts))
    return f"{s // 60}m ago" if s < 3600 else f"{s // 3600}h ago" if s < 172800 else f"{s // 86400}d ago"


def run(cmd, timeout):
    """(exit code, stderr) with stdout dropped: it holds the token. None = timed out."""
    try:
        r = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, timeout=timeout,
                           stdin=subprocess.DEVNULL)
        return r.returncode, r.stderr
    except subprocess.TimeoutExpired:
        return None, ""


def gcloud_token_end():
    """When the active account's last cached access token ran out (expiry column only, read-only)."""
    try:
        acct = subprocess.run(["gcloud", "config", "get", "account"], capture_output=True, text=True, timeout=15).stdout.strip()
        db = sqlite3.connect(f"file:{GCLOUD_DIR}/access_tokens.db?mode=ro", uri=True)
        row = db.execute("select token_expiry from access_tokens where account_id = ?", (acct,)).fetchone()
        db.close()
        if row and row[0]:
            return calendar.timegm(time.strptime(row[0][:19], "%Y-%m-%d %H:%M:%S"))  # stored in UTC
    except Exception:
        pass
    return None


def classify(code, err):
    if code is None:
        return "TIMEOUT"
    if code == 0:
        return "OK"
    first = next((l.strip() for l in err.splitlines() if l.strip()), "no output")
    first = re.sub(r"ya29\.[\w.-]+|[A-Za-z0-9_-]{40,}", "***", first)[:120]
    return "EXPIRED" if any(h in err.lower() for h in EXPIRED_HINTS) else f"ERROR ({first})"


def check_gcloud():
    if not shutil.which("gcloud"):
        return "gcloud: NOT INSTALLED", "gcloud", None
    state = classify(*run(["gcloud", "auth", "print-access-token"], 20))
    if state == "EXPIRED":
        end = gcloud_token_end()
        state = f"EXPIRED (last token ran out {ago(end)})" if end else "EXPIRED"
    return f"gcloud: {state}", "gcloud", "gcloud auth login" if state.startswith("EXPIRED") else None


def check_adc():
    if not shutil.which("gcloud"):
        return "adc: NOT INSTALLED", "adc", None
    f = f"{GCLOUD_DIR}/application_default_credentials.json"
    if not os.path.exists(f) and not os.environ.get("GOOGLE_APPLICATION_CREDENTIALS"):
        return "adc: NOT CONFIGURED", "adc", None
    state = classify(*run(["gcloud", "auth", "application-default", "print-access-token"], 20))
    if state == "EXPIRED" and os.path.exists(f):
        state = f"EXPIRED (logged in {ago(os.path.getmtime(f))})"
    return f"adc: {state}", "adc", "gcloud auth application-default login" if state.startswith("EXPIRED") else None


def parse_mcp(text):
    """`claude mcp list` output -> {connector: OK | NEEDS LOGIN (...) | NOT CONFIGURED}."""
    out = {}
    for name in CONNECTORS:
        line = next((l for l in text.splitlines() if re.match(rf"^claude\.ai [^:]*{name}[^:]*:", l)), None)
        if line is None:
            out[name] = "NOT CONFIGURED"
        elif "Connected" in line and "✗" not in line:
            out[name] = "OK"
        else:  # only an auth state needs the user; "Failed to connect" is a network or server problem
            status = line.rsplit(" - ", 1)[-1].strip() if " - " in line else "unknown"
            out[name] = f"NEEDS LOGIN ({status})" if "auth" in status.lower() else f"FAILED ({status})"
    return out


def check_mcp():
    if not shutil.which("claude"):
        return {n: "NOT CHECKED (claude not found)" for n in CONNECTORS}
    try:
        r = subprocess.run(["claude", "mcp", "list"], capture_output=True, text=True, timeout=90, stdin=subprocess.DEVNULL)
    except subprocess.TimeoutExpired:
        return {n: "TIMEOUT" for n in CONNECTORS}
    return parse_mcp(r.stdout)


def selftest():
    sample = ("claude.ai Slack: https://mcp.slack.com/mcp - ✔ Connected\n"
              "claude.ai Gmail: https://gmailmcp.googleapis.com/mcp/v1 - ! Needs authentication\n"
              "claude.ai Atlassian Rovo: https://mcp.atlassian.com/v1/mcp - ✗ Failed to connect\n")
    assert parse_mcp(sample) == {"Gmail": "NEEDS LOGIN (! Needs authentication)", "Slack": "OK",
                                 "Atlassian": "FAILED (✗ Failed to connect)", "Calendar": "NOT CONFIGURED"}
    assert classify(None, "") == "TIMEOUT" and classify(0, "") == "OK"
    assert classify(1, "ERROR: Reauthentication failed. cannot prompt") == "EXPIRED"
    assert classify(1, "boom ya29.abcDEF") == "ERROR (boom ***)"
    assert classify(1, "There was a problem refreshing your current auth tokens: Connection reset").startswith("ERROR")
    print("selftest ok")


def main():
    if "--selftest" in sys.argv:
        return selftest()
    with ThreadPoolExecutor(3) as pool:
        g, a, m = pool.submit(check_gcloud), pool.submit(check_adc), pool.submit(check_mcp)
        rows = [g.result(), a.result()]
        mcp = m.result()
    for line, _, _ in rows:
        print(line)
    for name, state in mcp.items():
        print(f"{name}: {state}")
    fixes = [fix for _, _, fix in rows if fix]
    print("LOGIN: " + ("; ".join(fixes) if fixes else "none"))
    stale = [n for n, s in mcp.items() if s.startswith("NEEDS LOGIN")]
    if stale:
        print(f"RECONNECT: {', '.join(stale)} (claude.ai > Settings > Connectors, or /mcp in a Claude session)")


if __name__ == "__main__":
    main()
