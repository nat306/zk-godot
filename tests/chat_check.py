#!/usr/bin/env python3
"""Counterpart for tests/couple_run.py chat: chat on the real engine. Plays the client on 127.0.0.1:47800, sends
`say` lines and compares what comes back as `chat`; the infolog shows the bytes the engine delivered. Lines PASS
and FAIL; exit 0 only without FAIL. Counter run: --bridge <bridge without the joiner> must fail the "//" lines.

  python3 -B tests/chat_check.py --infolog <infolog.txt> [--port 47800]"""
import argparse, json, os, socket, sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from e2e_driver import Bridge, results, verdict

JOIN = "​"
LINES = ["see http://example.com/page now", "a//b", "a///b", "x ////// y //", "https://x.example//y?q=//z",
         "u//" + "x" * 121]
# Leading slashes are dropped, so none of these may act as a command: they arrive as plain chat.
COMMANDS = [("/cheat", "cheat"), ("//cheat", "cheat"), ("/ //cheat //give", "cheat //give")]

def say(b, channel, text):
    b.conn.sendall(json.dumps({"protocol_version": 7, "msg": "say", "channel": channel, "text": text},
                              ensure_ascii=False).encode() + b"\n")

def echo(b, channel, text, want):
    say(b, channel, text)
    got = b.until(lambda m: m["msg"] == "error" or m["msg"] == "chat" and m.get("name") == "Dev", 10)
    verdict("%s %s" % (channel, json.dumps(text)), bool(got) and got.get("text") == want
            and got.get("kind") == channel, json.dumps(got))

def run(port, infolog):
    with socket.socket() as srv:
        srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        srv.bind(("127.0.0.1", port))
        srv.listen(1)
        srv.settimeout(600)
        b = Bridge(srv)
    if not verdict("game running", bool(b.until(lambda m: m["msg"] == "game" and m["phase"] == "running", 120))):
        return
    for text in LINES:
        for channel in ("all", "allies"):
            echo(b, channel, text, text)
    for text, want in COMMANDS:
        echo(b, "all", text, want)
    say(b, "all", "u//" + "x" * 122)
    got = b.until(lambda m: m["msg"] == "error" or m["msg"] == "chat" and m.get("name") == "Dev", 10)
    verdict("too long with the joiner: rejected", bool(got) and got.get("code") == "bad_param", json.dumps(got))
    b.sleep(3)
    with open(infolog, encoding="utf-8", errors="replace") as f:
        log = f.read()
    for line in log.splitlines():
        if "<Dev>" in line:
            print("infolog", ascii(line))
    verdict("engine delivered the whole URL with the joiner",
            "<Dev> see http:/" + JOIN + "/example.com/page now" in log)
    verdict("no cheating switched on", "Cheating" not in log)
    verdict("contract and sight", not b.violations, "; ".join(b.violations))

def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--port", type=int, default=47800)
    p.add_argument("--infolog", required=True)
    a = p.parse_args()
    try:
        run(a.port, a.infolog)
    except (AssertionError, OSError) as e:
        verdict("connection", False, repr(e))
    failed = [n for n, s in results.items() if s == "FAIL"]
    print("%d PASS, %d FAIL" % (sum(s == "PASS" for s in results.values()), len(failed)))
    return 1 if failed or not results else 0

if __name__ == "__main__":
    sys.exit(main())
