"""Model output lines -> new, sanitized queue items (JSON per line). Usage: filter.py seen.txt <gmail address> < model_output"""
import json, re, sys, time


def clean(v):
    # fields come from email text: untrusted. Strip shell-special/control chars, cap length.
    return re.sub(r"[\x00-\x1f\x7f'\"`$\\]", "", str(v))[:100]

def new_items(lines, seen, email=""):
    link = "https://mail.google.com/mail/?authuser=" + re.sub(r"[^\w.+@-]", "", email) + "#all/"
    for line in lines:
        try:
            d = json.loads(line)
        except ValueError:
            continue
        tid = re.sub(r"[^0-9a-fA-F]", "", str(d.get("id", "")))[:32] if isinstance(d, dict) else ""
        if not tid or tid in seen:
            continue
        seen.add(tid)
        # invite if Haiku said so or the subject says so (Gmail localizes: he "הזמנה:" / "הזמנה מעודכנת:"); no kind = normal email
        kind = {"kind": "invite"} if d.get("kind") == "invite" or re.match(r"\s*(invitation|updated invitation|הזמנה|הזמנה מעודכנת)\s*:", str(d.get("subject", "")), re.I) else {}
        yield {**kind, "ts": time.strftime("%Y-%m-%dT%H:%M:%S%z"), "id": tid, "from": clean(d.get("from", "")),
               "subject": clean(d.get("subject", "")), "ask": clean(d.get("ask", "")), "link": link + tid}

if __name__ == "__main__":
    if sys.argv[1:] == ["--test"]:
        out = list(new_items(['{"id":"ab1","from":"x","subject":"$(rm -rf ~)\'`","ask":"a","kind":"invite"}', "junk",
                              '{"id":"ab1"}', '{"id":"0ff"}', '{"id":"zz"}'], {"0ff"}, "a@b.co'$x"))
        assert [o["id"] for o in out] == ["ab1"], out
        assert out[0]["kind"] == "invite", out
        sub = list(new_items(['{"id":"c1","subject":"Updated invitation: x"}', '{"id":"c2","subject":"הזמנה: x"}', '{"id":"c3","subject":"Re: Invitation to lunch"}'], set()))
        assert [o.get("kind") for o in sub] == ["invite", "invite", None], sub
        assert out[0]["subject"] == "(rm -rf ~)", out
        assert out[0]["link"].endswith("authuser=a@b.cox#all/ab1"), out
        print("filter ok"); sys.exit()
    seen = set(open(sys.argv[1]).read().split())
    for item in new_items(sys.stdin, seen, sys.argv[2] if len(sys.argv) > 2 else ""):
        print(json.dumps(item))
