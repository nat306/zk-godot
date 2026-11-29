#!/usr/bin/env python3
"""Counterpart for tests/couple_run.py share: sharing on the real engine with an allied NullAI (team 2). Plays the
client on 127.0.0.1:47800, sends `share` lines and reads the effect from `snapshot` and from the probe widget
zkg_shareprobe.lua in the infolog. Lines PASS and FAIL; exit 0 only without FAIL. Counter run: --bridge <bridge
without Spring.ShareResources> must report "no effect".

  python3 -B tests/share_check.py --infolog <infolog.txt> [--port 47800]"""
import argparse, json, os, re, socket, sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from e2e_driver import Bridge, results, verdict

ALLY = 2

def send(b, action, team, player=-1, **fields):
    b.conn.sendall(json.dumps({"protocol_version": 8, "msg": "share", "action": action, "team": team,
                               "player": player, **fields}).encode() + b"\n")

def probe(infolog, team):
    """Latest probe line of a team: {metal, energy, units}."""
    with open(infolog, encoding="utf-8", errors="replace") as f:
        found = re.findall(r"SHAREPROBE team=%d metal=(\S+) energy=(\S+) units=(\d+)" % team, f.read())
    assert found, "probe silent"
    metal, energy, units = found[-1]
    return {"metal": float(metal), "energy": float(energy), "units": int(units)}

def refused(b, code, name, action, team, **fields):
    send(b, action, team, **fields)
    got = b.until(lambda m: m["msg"] == "error" and "command_id" not in m, 8)
    verdict("rejected: " + name, bool(got) and got["code"] == code, json.dumps(got))

def run(port, infolog):
    with socket.socket() as srv:
        srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        srv.bind(("127.0.0.1", port))
        srv.listen(1)
        srv.settimeout(600)
        b = Bridge(srv)
    rows = {}

    def ready(m):
        if m["msg"] == "players":
            rows.update({r["team"]: r for r in m["players"]})
        return "units" in rows.get(ALLY, {}).get("actions", [])
    if not verdict("players offers the ally", bool(b.until(ready, 180)), json.dumps(rows)):
        return
    verdict("ally row", rows[ALLY]["ai"] and rows[ALLY]["player"] == -1 and rows[ALLY]["ally_team"] == 0
            and rows[ALLY]["actions"] == ["units", "metal", "energy"], json.dumps(rows[ALLY]))
    verdict("enemy offers nothing", rows[1]["actions"] == [], json.dumps(rows[1]))
    own = lambda: [u["id"] for u in b.of("own")]
    verdict("own unit present", b.wait(lambda: own() and b.economy["metal"]["current"] >= 50, 60), str(own()))
    b.sleep(3)
    refused(b, "bad_param", "enemy", "metal", 1, amount=10)
    refused(b, "bad_param", "invite to an AI", "invite", ALLY)
    refused(b, "bad_units", "foreign unit", "units", ALLY, units=[31999])
    for kind in ("metal", "energy"):
        # The same time span without and with the gift: the difference is the gift, not the income.
        start = probe(infolog, ALLY)[kind]
        b.sleep(2)
        theirs = probe(infolog, ALLY)[kind]
        # 40 fits the storage of the receiver; what it cannot store, the engine does not take.
        send(b, kind, ALLY, amount=40)
        b.sleep(2)
        now = probe(infolog, ALLY)[kind]
        gift = (now - theirs) - (theirs - start)
        detail = "ally %.1f -> %.1f -> %.1f, beyond the income %.1f" % (start, theirs, now, gift)
        verdict(kind + " given", 25 <= gift <= 55, detail + ("" if gift >= 25 else " no effect"))
        print("INFO %s %s" % (kind, detail))
    unit = own()[0]
    b.select([unit])
    mine, theirs = probe(infolog, 0)["units"], probe(infolog, ALLY)["units"]
    send(b, "units", ALLY, units=[unit])
    moved = b.wait(lambda: b.units.get(unit, {}).get("team") == ALLY, 10)
    b.sleep(2)
    detail = "unit %d: team %s, own %d -> %d, ally %d -> %d" % (
        unit, b.units.get(unit, {}).get("team"), mine, probe(infolog, 0)["units"], theirs, probe(infolog, ALLY)["units"])
    verdict("unit given", moved and probe(infolog, ALLY)["units"] == theirs + 1, detail + ("" if moved else " no effect"))
    if moved:
        verdict("given unit is an ally unit", b.units[unit]["visibility"] == "ally", b.units[unit]["visibility"])
        refused(b, "bad_units", "no longer own", "units", ALLY, units=[unit])
    with open(infolog, encoding="utf-8", errors="replace") as f:
        log = f.read()
    for line in log.splitlines():
        if "I gave" in line:
            print("infolog", ascii(line))
    verdict("note in the allies chat", "I gave 1 unit to " in log and "I gave 40 metal to " in log)
    verdict("no cheating switched on", "Cheating" not in log)
    verdict("contract and sight", not b.violations, "; ".join(b.violations))

def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--port", type=int, default=47800)
    p.add_argument("--infolog", required=True)
    a = p.parse_args()
    try:
        run(a.port, a.infolog)
    except (AssertionError, OSError, KeyError) as e:
        verdict("connection", False, repr(e))
    failed = [n for n, s in results.items() if s == "FAIL"]
    print("%d PASS, %d FAIL" % (sum(s == "PASS" for s in results.values()), len(failed)))
    return 1 if failed or not results else 0

if __name__ == "__main__":
    sys.exit(main())
