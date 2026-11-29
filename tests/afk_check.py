#!/usr/bin/env python3
"""Gegenstelle fuer tests/couple_run.py afk: Lebenszeichen am Lag-Monitor der echten Engine (Modoption
enablelagmonitor=on). Ohne afk gilt der Spieler als abwesend, mit afk nicht; danach wieder. Liest den Stand
aus den Zeilen von zkg_afkprobe.lua und die empfangenen Meldungen aus der Debug-Ausgabe von
game_lagmonitor.lua. Zeilen PASS und FAIL; Exit 0 nur ohne FAIL.

  python3 -B tests/afk_check.py --infolog <infolog.txt> [--port 47800]"""
import argparse, os, re, socket, sys, time

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from e2e_driver import Bridge, results, verdict

BEAT = b'{"protocol_version":8,"msg":"afk"}'
STATE = re.compile(r"ZKGP afk (\d+) ([01])\s*$", re.M)
RECEIVED = re.compile(r"Lagmonitor activity playerID,? \d+,? .*?(\d+(?:\.\d+)?)\s*$", re.M)

def run(port, infolog):
    with socket.socket() as srv:
        srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        srv.bind(("127.0.0.1", port))
        srv.listen(1)
        srv.settimeout(600)
        b = Bridge(srv)
    errors = []
    read = b.read

    def reading(timeout=30):
        m = read(timeout)
        if m["msg"] == "error":
            errors.append(m)
        return m

    b.read = reading

    def log():
        if not os.path.exists(infolog):
            return ""
        with open(infolog, errors="replace") as f:
            return f.read()

    def states():
        return [(int(s), int(v)) for s, v in STATE.findall(log())]

    def now():
        return states()[-1][0] if states() else -1

    def received():
        return [float(v) for v in RECEIVED.findall(log())]

    def beat():
        b.conn.sendall(BEAT + b"\n")

    def until(cond, seconds):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            if cond():
                return True
            b.sleep(0.5)
        return False

    if not verdict("Spielbeginn", bool(b.until(lambda m: m["msg"] == "game" and m["phase"] == "running", 120))):
        return
    # Gegenprobe zuerst: Ohne Eingabe stellt der Lag-Monitor den Spieler auf abwesend.
    if not verdict("ohne afk abwesend", until(lambda: states() and states()[-1][1] == 1, 90), str(states()[-3:])):
        return
    first = next(s for s, v in states() if v == 1)
    verdict("abwesend nicht vor 38 s", first >= 38, "erste Sekunde %d" % first)
    own = len(received())
    start = now()
    beat()
    verdict("afk hebt die Abwesenheit auf", until(lambda: states()[-1][1] == 0 and now() > start, 10),
            "gesendet bei %d, Stand %s" % (start, states()[-3:]))
    verdict("Spielregeln empfangen die Meldung", len(received()) == own + 1
            and abs(received()[-1] - start) <= 3, str(received()[own:]))
    # Alle 8 s ueber die Schwelle von 38 s hinaus: nie abwesend.
    held = now()
    while now() < held + 56:
        beat()
        last = now()
        until(lambda: now() >= last + 8, 20)
    during = [(s, v) for s, v in states() if s > held]
    verdict("mit afk 56 s lang anwesend", len(during) >= 50 and not any(v for _, v in during),
            "%d Messungen, abwesend bei %s" % (len(during), [s for s, v in during if v]))
    # Dichte Zeilen ueber mehrere Spielsekunden: je Spielsekunde hoechstens eine Meldung an die Spielregeln.
    own = len(received())
    start = now()
    sent = 0
    end = time.monotonic() + 20
    while now() < start + 3 and time.monotonic() < end:
        beat()
        sent += 1
        b.sleep(0.1)
    until(lambda: now() >= start + 5, 20)
    burst = received()[own:]
    verdict("dichte Zeilen, hoechstens eine Meldung je Spielsekunde",
            sent >= 15 and 2 <= len(burst) <= 5 and len({int(v) for v in burst}) == len(burst),
            "%d Zeilen, empfangen %s" % (sent, burst))
    # Ohne weitere Zeilen wieder abwesend: nichts taktet selbst.
    final = burst[-1] if burst else start
    own = len(received())
    gone = until(lambda: states()[-1][1] == 1, 60)
    back = next((s for s, v in states() if v == 1 and s > final), -1)
    verdict("ohne afk wieder abwesend", gone and final + 37 <= back <= final + 42,
            "letzte Meldung %.1f, abwesend ab %d" % (final, back))
    verdict("keine Meldung ohne Zeile", len(received()) == own, str(received()[own:]))
    verdict("keine Fehlerantwort auf afk", not errors, str(errors))
    r = b.raw(BEAT.replace(b":7,", b":6,"))
    verdict("afk mit Version 6 abgelehnt", r.get("code") == "bad_version", str(r))
    verdict("Vertrag und Sicht", not b.violations, "; ".join(b.violations))

def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--port", type=int, default=47800)
    p.add_argument("--infolog", required=True)
    a = p.parse_args()
    try:
        run(a.port, a.infolog)
    except (AssertionError, OSError) as e:
        verdict("Verbindung", False, repr(e))
    failed = [n for n, s in results.items() if s == "FAIL"]
    print("%d PASS, %d FAIL" % (sum(s == "PASS" for s in results.values()), len(failed)))
    return 1 if failed or not results else 0

if __name__ == "__main__":
    sys.exit(main())
