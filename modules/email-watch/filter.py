"""Model output lines -> new, sanitized queue items (JSON per line).
Usage: filter.py seen.txt <gmail address> [queue.jsonl [real thread ids...]] < model_output
       filter.py --parse < claude stream-json  ->  line 1 cost, line 2 Gmail ids seen in tool results, rest = result text
       filter.py --labels < claude stream-json  ->  "<threadId> inbox|archived" per get_thread result (no INBOX label on any message = archived)"""
import difflib, json, re, sys, time
from datetime import datetime, timedelta


def clean(v):
    # fields come from email text: untrusted. Strip shell-special/control chars, cap length.
    return re.sub(r"[\x00-\x1f\x7f'\"`$\\]", "", str(v))[:100]

def parse_stream(lines):
    """claude stream-json -> (cost, ids that Gmail tool results actually contained, final result text)."""
    cost, ids, result = "?", set(), ""
    for line in lines:
        try:
            d = json.loads(line)
        except ValueError:
            continue
        if not isinstance(d, dict):
            continue
        if d.get("type") == "result":
            cost, result = d.get("total_cost_usd", "?"), d.get("result", "")
        elif d.get("type") == "user":  # tool results come back as user-role tool_result blocks, never model text
            for c in (d.get("message") or {}).get("content") or []:
                if isinstance(c, dict) and c.get("type") == "tool_result":
                    ids.update(re.findall(r"(?<![0-9a-f])[0-9a-f]{16}(?![0-9a-f])", json.dumps(c.get("content"))))
    return cost, ids, result

def thread_labels(lines):
    """claude stream-json of get_thread (METADATA_ONLY) calls -> {threadId: "inbox" | "archived"}.
    Read from get_thread tool results only (matched to their call by tool_use_id, and the call's threadId must be the
    result's id), never model text; an error, a partial thread (messageCount != messages) or an odd shape is skipped (pin stays)."""
    out, calls = {}, {}
    for line in lines:
        try:
            d = json.loads(line)
        except ValueError:
            continue
        if not isinstance(d, dict) or d.get("type") not in ("user", "assistant"):
            continue
        for c in (d.get("message") or {}).get("content") or []:
            if isinstance(c, dict) and c.get("type") == "tool_use" and str(c.get("name", "")).endswith("__get_thread"):
                calls[c.get("id")] = (c.get("input") or {}).get("threadId")
                continue
            if not isinstance(c, dict) or c.get("type") != "tool_result" or c.get("is_error") or d.get("type") != "user":
                continue
            asked = calls.get(c.get("tool_use_id"))
            parts = c.get("content")
            texts = [parts] if isinstance(parts, str) else [p.get("text", "") for p in parts or [] if isinstance(p, dict)]
            for t in texts:
                try:
                    th = json.loads(t)
                except (ValueError, TypeError):
                    continue
                msgs = th.get("messages") if isinstance(th, dict) else None
                tid = th.get("id") if isinstance(th, dict) else None
                if not isinstance(tid, str) or not re.fullmatch(r"[0-9a-f]{10,24}", tid) or tid != asked or not isinstance(msgs, list) or not msgs:
                    continue
                if th.get("messageCount") is not None and th.get("messageCount") != len(msgs):
                    continue
                if not all(isinstance(m, dict) and isinstance(m.get("labelIds"), list) for m in msgs):
                    continue
                out[tid] = "inbox" if any("INBOX" in m["labelIds"] for m in msgs) else "archived"
    return out

def recent_keys(queue_lines, days=2):
    """(from, subject) of items queued in the last `days` days: a backstop when the id is new but the email isn't."""
    cut, keys = datetime.now().astimezone() - timedelta(days=days), set()
    for line in queue_lines:
        try:
            d = json.loads(line)
            if datetime.strptime(d["ts"], "%Y-%m-%dT%H:%M:%S%z") >= cut:
                keys.add((d["from"].strip().lower(), d["subject"].strip().lower()))
        except (ValueError, KeyError, TypeError, AttributeError):
            continue
    return keys

def new_items(lines, seen, email="", real=None, recent=None, log=lambda m: None):
    # real: thread ids Gmail returned this run (None = unknown, skip the check). The model retypes ids and
    # mistypes them (2026-11-09: 2b2c17002eaf0247 -> 2b2c1700002eaf0247): drop unknown ids, or snap to the one close match.
    link = "https://mail.google.com/mail/?authuser=" + re.sub(r"[^\w.+@-]", "", email) + "#all/"
    recent = set() if recent is None else recent
    for line in lines:
        try:
            d = json.loads(line)
        except ValueError:
            continue
        tid = re.sub(r"[^0-9a-fA-F]", "", str(d.get("id", "")))[:32] if isinstance(d, dict) else ""
        frm, subj = clean(d.get("from", "")).strip() if tid else "", clean(d.get("subject", "")).strip() if tid else ""
        if not tid or not frm or not subj:
            if tid: log(f"dropped {tid}: empty from/subject")
            continue
        if real is not None and tid not in real:
            # ponytail: difflib ratio >= 0.9 and exactly one hit; Gmail ids are time-ordered so near neighbours share prefixes
            near = difflib.get_close_matches(tid, real, n=2, cutoff=0.9)
            log(f"id {tid} not returned by Gmail: " + (f"snapped to {near[0]}" if len(near) == 1 else "dropped"))
            if len(near) != 1:
                continue
            tid = near[0]
        key = (frm.lower(), subj.lower())
        if tid in seen:
            continue
        if key in recent:
            log(f"dropped {tid}: same from+subject queued in the last 2 days")
            continue
        seen.add(tid); recent.add(key)
        # invite if Haiku said so or the subject says so (Gmail localizes: el "Πρόσκληση:" / "Ενημερωμένη πρόσκληση:"); no kind = normal email
        kind = {"kind": "invite"} if d.get("kind") == "invite" or re.match(r"\s*(invitation|updated invitation|Πρόσκληση|Ενημερωμένη πρόσκληση)\s*:", subj, re.I) else {}
        yield {**kind, "ts": time.strftime("%Y-%m-%dT%H:%M:%S%z"), "id": tid, "from": frm,
               "subject": subj, "ask": clean(d.get("ask", "")), "link": link + tid}

if __name__ == "__main__":
    if sys.argv[1:] == ["--test"]:
        out = list(new_items(['{"id":"ab1","from":"x","subject":"$(rm -rf ~)\'`","ask":"a","kind":"invite"}', "junk",
                              '{"id":"ab1"}', '{"id":"0ff"}', '{"id":"zz"}'], {"0ff"}, "a@b.co'$x"))
        assert [o["id"] for o in out] == ["ab1"], out
        assert out[0]["kind"] == "invite", out
        sub = list(new_items(['{"id":"c1","from":"f","subject":"Updated invitation: x"}', '{"id":"c2","from":"f","subject":"Πρόσκληση: x"}', '{"id":"c3","from":"f","subject":"Re: Invitation to lunch"}'], set()))
        assert [o.get("kind") for o in sub] == ["invite", "invite", None], sub
        assert out[0]["subject"] == "(rm -rf ~)", out
        assert out[0]["link"].endswith("authuser=a@b.cox#all/ab1"), out
        # blank lines (a newsletter, 2026-11-07): never queue an item missing from or subject
        blank = list(new_items(['{"id":"d1","from":"","subject":"s","ask":"a"}', '{"id":"d2","from":"News","subject":" ","ask":"a"}',
                                '{"id":"d3","from":"$`","subject":"s"}', '{"id":"d4","subject":"s"}'], set()))
        assert blank == [], blank
        # mistyped id (2026-11-09): snap to the one real id it resembles, drop ids Gmail never returned
        real = {"2b2c17002eaf0247", "2b2c04c658f1a3f9", "2b2ba1766a027a60"}
        typo = list(new_items(['{"id":"2b2c1700002eaf0247","from":"Slack","subject":"Slack Connect"}', '{"id":"deadbeefdeadbeef","from":"x","subject":"y"}'], set(), real=real))
        assert [o["id"] for o in typo] == ["2b2c17002eaf0247"], typo
        assert list(new_items(['{"id":"2b2c1700002eaf0247","from":"Slack","subject":"Slack Connect"}'], {"2b2c17002eaf0247"}, real=real)) == []
        assert list(new_items(['{"id":"2b2c04c658f1a3f0","from":"a","subject":"b"}'], set(), real={"2b2c04c658f1a3f9", "2b2c04c658f1a3f8"})) == []  # 2 close: ambiguous, drop
        # (from, subject) backstop against items queued in the last 2 days, case/space-insensitive; older ones don't count
        now, old = time.strftime("%Y-%m-%dT%H:%M:%S%z"), (datetime.now().astimezone() - timedelta(days=3)).strftime("%Y-%m-%dT%H:%M:%S%z")
        rk = recent_keys([json.dumps({"ts": now, "from": "Slack", "subject": "Hi there"}), json.dumps({"ts": old, "from": "Old", "subject": "Gone"}), "junk", "{}"])
        assert rk == {("slack", "hi there")}, rk
        dup = list(new_items(['{"id":"e1","from":"slack ","subject":"Hi There"}', '{"id":"e2","from":"Old","subject":"Gone"}', '{"id":"e3","from":"Old","subject":"Gone"}'], set(), recent=rk))
        assert [o["id"] for o in dup] == ["e2"], dup
        # ids come from tool results only, never from the model's own text
        stream = [json.dumps({"type": "assistant", "message": {"content": [{"type": "text", "text": "aaaaaaaaaaaaaaaa"}]}}),
                  json.dumps({"type": "user", "message": {"content": [{"type": "tool_result", "content": [{"type": "text", "text": '{"threads":[{"id":"2b2c17002eaf0247"},{"id":"2b2c1700002eaf0247ff"}]}'}]}]}}),
                  json.dumps({"type": "user", "message": {"content": [{"type": "tool_result", "content": "id 2b2c04c658f1a3f9."}]}}),
                  json.dumps({"type": "result", "result": "DONE 2", "total_cost_usd": 0.01}), "not json", "[1]", "3"]
        assert parse_stream(stream) == (0.01, {"2b2c17002eaf0247", "2b2c04c658f1a3f9"}, "DONE 2"), parse_stream(stream)
        # labels: from get_thread tool results only; any message in INBOX = inbox; errors and odd shapes skipped
        call = lambda tid, cid=None: json.dumps({"type": "assistant", "message": {"content": [{"type": "tool_use", "id": cid or "c" + tid, "name": "mcp__claude_ai_Gmail__get_thread", "input": {"threadId": tid, "messageFormat": "METADATA_ONLY"}}]}})
        tr = lambda obj, err=False, cid=None: json.dumps({"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": cid or "c" + str(obj.get("id")), "is_error": err, "content": [{"type": "text", "text": json.dumps(obj)}]}]}})
        lab = thread_labels([call(t) for t in ["2b34ce5b2aa6f980", "2b34ce5b2aa6f981", "2b34ce5b2aa6f982", "2b34ce5b2aa6f983", "2b34ce5b2aa6f984", "NOT-AN-ID", "2b34ce5b2aa6f986"]] + [
            call("2b34ce5b2aa6f987", "grep1"),
            tr({"id": "2b34ce5b2aa6f980", "messages": [{"labelIds": ["IMPORTANT"]}, {"labelIds": ["CATEGORY_PERSONAL"]}]}),
            tr({"id": "2b34ce5b2aa6f981", "messages": [{"labelIds": ["IMPORTANT"]}, {"labelIds": ["INBOX", "UNREAD"]}]}),
            tr({"id": "2b34ce5b2aa6f982", "messages": []}),
            tr({"id": "2b34ce5b2aa6f983", "messages": [{"labelIds": []}, {"sender": "x"}]}),
            tr({"id": "2b34ce5b2aa6f984", "messages": [{"labelIds": []}]}, err=True),
            tr({"id": "NOT-AN-ID", "messages": [{"labelIds": []}]}),
            tr({"id": "2b34ce5b2aa6f986", "messageCount": 3, "messages": [{"labelIds": []}]}),   # partial thread
            tr({"id": "2b34ce5b2aa6f988", "messages": [{"labelIds": []}]}, cid="grep1"),          # result id != the call's threadId
            tr({"id": "2b34ce5b2aa6f989", "messages": [{"labelIds": []}]}, cid="nocall"),         # no get_thread call (e.g. Grep output)
            json.dumps({"type": "assistant", "message": {"content": [{"type": "text", "text": '{"id":"2b34ce5b2aa6f985","messages":[{"labelIds":[]}]}'}]}}),
            "junk"])
        assert lab == {"2b34ce5b2aa6f980": "archived", "2b34ce5b2aa6f981": "inbox"}, lab
        print("filter ok"); sys.exit()
    if sys.argv[1:] == ["--labels"]:
        for tid, state in sorted(thread_labels(sys.stdin).items()):
            print(tid, state)
        sys.exit()
    if sys.argv[1:] == ["--parse"]:
        cost, ids, result = parse_stream(sys.stdin)
        print(cost); print(" ".join(sorted(ids))); print(result); sys.exit()
    seen = set(open(sys.argv[1]).read().split())
    recent = recent_keys(open(sys.argv[3])) if len(sys.argv) > 3 else set()
    real = set(sys.argv[4:]) or None
    if real is None and len(sys.argv) > 3:
        print(f"{time.strftime('%FT%TZ', time.gmtime())} filter: no Gmail ids in tool results, id check skipped", file=sys.stderr)
    log = lambda m: print(f"{time.strftime('%FT%TZ', time.gmtime())} filter: {m}", file=sys.stderr)
    for item in new_items(sys.stdin, seen, sys.argv[2] if len(sys.argv) > 2 else "", real, recent, log):
        print(json.dumps(item))
