#!/usr/bin/env python3
"""Gegenstelle fuer tests/couple_run.py commander|nocommander: Commanderwahl an der echten Engine.
Spielt den Client auf 127.0.0.1:47800 und prueft die Nachrichten gegen den Vertrag. Mit --choose waehlt er
diesen Commander vor Spielbeginn, ohne --choose waehlt er nichts (Vorgabe). Zeilen PASS und FAIL; Exit 0 nur
ohne FAIL.

  python3 -B tests/commander_check.py [--choose dyntrainer_recon] [--port 47800]"""
import argparse, json, os, socket, sys, time

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from e2e_driver import Bridge, results, verdict

DEFAULT = "dyntrainer_strike"

def ask(b, commander):
    b.conn.sendall(json.dumps({"protocol_version": 8, "msg": "commander", "commander": commander}).encode() + b"\n")

def error(b, commander, code):
    ask(b, commander)
    r = b.until(lambda m: m["msg"] == "error", 5)
    return verdict("abgelehnt %s: %s" % (code, json.dumps(commander)), bool(r) and r.get("code") == code, json.dumps(r))

def run(port, choose):
    with socket.socket() as srv:
        srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        srv.bind(("127.0.0.1", port))
        srv.listen(1)
        srv.settimeout(600)
        b = Bridge(srv)
    seen = []  # alle commanders-Nachrichten mit Spielphase und Empfangszeit
    read = b.read

    def reading(timeout=30):
        m = read(timeout)
        if m["msg"] == "commanders":
            seen.append((time.monotonic(), m))
            print("commanders", json.dumps(m), flush=True)
        return m

    b.read = reading
    start = time.monotonic()
    offer = b.until(lambda m: m["msg"] == "commanders" and m["open"], 120)
    if not verdict("Wahl offen vor Spielbeginn", bool(offer) and (not b.game or b.game["phase"] == "pregame"),
                   json.dumps(b.game)):
        return
    ids = [o["id"] for o in offer["options"]]
    verdict("vier Trainer angeboten", {"dyntrainer_assault", "dyntrainer_recon", DEFAULT,
                                       "dyntrainer_support"} <= set(ids), str(ids))
    verdict("Vorgabe und keine Wahl", offer.get("default") == DEFAULT and "chosen" not in offer, json.dumps(offer))
    opened = time.monotonic()
    error(b, "dyntrainer_nichts", "bad_commander")
    error(b, 7, "bad_commander")
    if choose:
        ask(b, choose)
        got = b.until(lambda m: m["msg"] == "commanders" and m.get("chosen") == choose, 10)
        verdict("Spielregeln bestaetigen die Wahl", bool(got) and got["open"], json.dumps(got))
    running = b.until(lambda m: m["msg"] == "game" and m["phase"] == "running", 90)
    if not verdict("Spielbeginn", bool(running), "%.1f s nach dem Angebot, %.1f s nach Verbindung" % (
            time.monotonic() - opened, time.monotonic() - start)):
        return
    b.sleep(8)
    verdict("Wahl geschlossen", seen and seen[-1][1] == {"protocol_version": 8, "msg": "commanders",
                                                          "open": False, "options": []}, json.dumps(seen[-1][1]))
    if not choose:
        verdict("ohne Wahl nie chosen", all("chosen" not in m for _, m in seen))
    want = (choose or DEFAULT) + "_base"
    own = sorted(u["defid"] for u in b.units.values() if u["visibility"] == "own")
    comms = [d for d in own if d.startswith("dyn")]
    verdict("eigener Commander " + want, comms == [want], str(own))
    count = len(seen)
    error(b, "dyntrainer_assault", "no_choice")
    b.sleep(5)
    verdict("nach Spielbeginn bleibt der Commander", sorted(
        u["defid"] for u in b.units.values() if u["visibility"] == "own" and u["defid"].startswith("dyn")) == [want]
        and len(seen) == count)
    verdict("Vertrag und Sicht", not b.violations, "; ".join(b.violations))

def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--port", type=int, default=47800)
    p.add_argument("--choose")
    a = p.parse_args()
    try:
        run(a.port, a.choose)
    except (AssertionError, OSError) as e:
        verdict("Verbindung", False, repr(e))
    failed = [n for n, s in results.items() if s == "FAIL"]
    print("%d PASS, %d FAIL" % (sum(s == "PASS" for s in results.values()), len(failed)))
    return 1 if failed or not results else 0

if __name__ == "__main__":
    sys.exit(main())
