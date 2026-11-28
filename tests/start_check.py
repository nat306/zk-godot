#!/usr/bin/env python3
"""Gegenstelle fuer tests/couple_run.py startpos|pause: Startposition und Pause an der echten Engine.
Spielt den Client auf 127.0.0.1:47800 und prueft die Nachrichten gegen den Vertrag. startpos: die Partie
verlangt eine Startposition (StartPosType=2); pause: sie verlangt keine. Zeilen PASS und FAIL; Exit 0 nur
ohne FAIL.
Both modes also check the start phase (game.start) against the engine's countdown of GameStartDelay=15.

  python3 -B tests/start_check.py --mode startpos|pause [--port 47800]"""
import argparse, json, os, socket, sys, time

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from e2e_driver import Bridge, dist, results, unchecked, verdict
from mock_bridge import inside

WAIT_UNCHOSEN = 45   # s ohne Wahl: laenger als GameStartDelay=15, die Partie muss weiter warten
NEAR = 150           # Elmos zwischen gewaehlter Stelle und aufgestelltem Commander

def send(b, kind, **fields):
    b.conn.sendall(json.dumps({"protocol_version": 6, "msg": kind, **fields}).encode() + b"\n")

def error(b, kind, code, **fields):
    send(b, kind, **fields)
    r = b.until(lambda m: m["msg"] == "error", 8)
    return verdict("%s abgelehnt %s: %s" % (kind, code, json.dumps(fields)), bool(r) and r.get("code") == code,
                   json.dumps(r))

def ally_starts(b):
    """hello.ally_starts against the Zero-K start boxes of the engine (one own and one AI alliance)."""
    starts = b.hello.get("ally_starts")
    print("ally_starts: %s" % json.dumps(starts), flush=True)
    entries = {e["ally_team"]: e for e in starts or []}
    own = entries.get(b.hello["my_ally_team"], {})
    verdict("ally_starts: one entry per alliance", sorted(entries) == [0, 1], json.dumps(starts))
    others = [e for ally, e in entries.items() if ally != b.hello["my_ally_team"]]
    # The origin is a team-private rules param: a player reads the own one, not the opponent's.
    verdict("ally_starts: own recommended start, none of the opponent", "origin" in own and len(others) == 1
            and "origin" not in others[0] and "area" not in others[0], json.dumps(starts))
    area, at = own.get("area"), own.get("origin")
    verdict("ally_starts: own area contains the own start", bool(area and at)
            and area[0] <= at[0] <= area[2] and area[1] <= at[1] <= area[3], json.dumps(own))

def commander(b):
    return next((u for u in b.units.values() if u["visibility"] == "own" and u["defid"].startswith("dyn")), None)

def in_area(boxes, x, z):
    return any(inside([tuple(c) for c in box], x, z) for box in boxes)

def start_phase(games, mode):
    """games: (arrival, message) of every game message until the match started."""
    seen = [(at, m.get("start")) for at, m in games if m["phase"] == "pregame"]
    stages = []
    for _, start in seen:
        if start and (not stages or stages[-1] != start["stage"]):
            stages.append(start["stage"])
    counted = [(at, s["countdown"]) for at, s in seen if s and s["stage"] == "countdown"]
    values = [n for _, n in counted]
    print("start phase: stages %s, countdown %s" % (stages, values), flush=True)
    if mode == "startpos":
        verdict("start: choose, then starting, then countdown", stages == ["choose", "starting", "countdown"], str(stages))
    else:
        # The engine says "Choose start pos" until the own player is ready, also without a choice.
        verdict("start: ends with the countdown, choose at most at the beginning",
                stages[-1:] == ["countdown"] and "choose" not in stages[1:], str(stages))
    verdict("alone: no list of players", all("waiting" not in s for _, s in seen if s), json.dumps(seen[:3]))
    if not verdict("countdown reports every second from 14 or 15 down to 0",
                   bool(values) and values[0] in (14, 15) and values == list(range(values[0], -1, -1)), str(values)):
        return
    steps = [b[0] - a[0] for a, b in zip(counted[1:], counted[2:])]  # the first value lasts only a part
    verdict("countdown steps one second apart", all(0.7 < d < 1.3 for d in steps),
            "%.2f to %.2f s" % (min(steps), max(steps)))
    running = next(at for at, m in games if m["phase"] == "running")
    verdict("match starts when the countdown has run out", 0 <= running - counted[-1][0] < 3,
            "%.2f s after 0, %.1f s after %d" % (running - counted[-1][0], running - counted[0][0], values[0]))
    verdict("no start phase in the running match",
            all("start" not in m for _, m in games if m["phase"] != "pregame"))

def start_position(b, boxes_seen):
    """Wahl vor Spielbeginn; gibt die zuletzt bestaetigte Stelle zurueck."""
    offer = b.until(lambda m: m["msg"] == "startbox" and m["open"], 120)
    if not verdict("startbox offen vor Spielbeginn", bool(offer) and (not b.game or b.game["phase"] == "pregame"),
                   json.dumps(b.game)):
        return None
    boxes, points = offer["boxes"], offer["points"]
    verdict("Flaeche und empfohlene Punkte, noch keine Wahl", bool(boxes) and bool(points) and "chosen" not in offer,
            "%d Vielecke, Punkte %s" % (len(boxes), json.dumps(points)))
    error(b, "pause", "not_running", paused=True)
    b.sleep(WAIT_UNCHOSEN)
    verdict("ohne Wahl kein Spielbeginn nach %d s" % WAIT_UNCHOSEN,
            b.game["phase"] == "pregame" and "chosen" not in boxes_seen[-1], json.dumps(b.game))
    width, height = b.hello["map_size"]
    error(b, "startpos", "bad_target", target=[-1, 0, 100])
    error(b, "startpos", "bad_target", target=[width + 1, 0, 100])
    error(b, "startpos", "bad_target", target="x")
    own = [p for p in points if in_area(boxes, p[0], p[1])] or [[boxes[0][0][0], boxes[0][0][1]]]
    near = [(own[0][0] + dx, own[0][1] + dz) for dx in range(-320, 321, 160) for dz in range(-320, 321, 160)
            if (dx or dz) and in_area(boxes, own[0][0] + dx, own[0][1] + dz)]
    outside = [(x, z) for x in range(64, int(width), 256) for z in range(64, int(height), 256)
               if not any(in_area(boxes, x + dx, z + dz) for dx in (-64, 0, 64) for dz in (-64, 0, 64))]
    if outside:
        count = len(boxes_seen)
        send(b, "startpos", target=[outside[-1][0], 0, outside[-1][1]])
        b.sleep(5)
        verdict("ausserhalb der Flaeche: keine Wahl, kein Spielbeginn",
                b.game["phase"] == "pregame" and len(boxes_seen) == count,
                "%s, %s" % (outside[-1], json.dumps(boxes_seen[count:])))
    else:
        unchecked("ausserhalb der Flaeche", "die Flaeche deckt die ganze Karte")
    if not verdict("zwei Stellen in der Flaeche", len(near) >= 2, str(near[:4])):
        return None
    want = None
    asked = time.monotonic()
    for x, z in (near[0], near[-1]):
        send(b, "startpos", target=[x, 0, z])
        got = b.until(lambda m: m["msg"] == "startbox" and "chosen" in m
                      and abs(m["chosen"][0] - x) < 1 and abs(m["chosen"][2] - z) < 1, 8)
        if not verdict("Spielregeln bestaetigen (%d, %d)" % (x, z), bool(got) and got["open"],
                       json.dumps(boxes_seen[-1].get("chosen"))):
            return None
        want = got["chosen"]
        count = len(boxes_seen)
        send(b, "startpos", target=[x, 0, z])
        b.sleep(0.3)
        verdict("Wiederholung (%d, %d) ohne neue Meldung" % (x, z), len(boxes_seen) == count, json.dumps(boxes_seen[count:]))
    print("beide Wahlen nach %.1f s bestaetigt" % (time.monotonic() - asked), flush=True)
    return want, time.monotonic()

def pause(b, games):
    com = commander(b)
    if not verdict("eigener Commander da", bool(com), str(len(b.units))):
        return
    send(b, "pause", paused=True)
    got = b.until(lambda m: m["msg"] == "game" and m["paused"], 10)
    if not verdict("game meldet die Pause", bool(got), json.dumps(b.game)):
        return
    b.sleep(1)
    frame, snapshots, at = b.frame, b.count["snapshot"], commander(b)["pos"]
    width = b.hello["map_size"][0]
    goal = [at[0] + (500 if at[0] < width / 2 else -500), 0, at[2]]
    r = b.command("move", [com["id"]], target=goal)
    verdict("Befehl in der Pause angenommen", r.get("text") == "accepted", json.dumps(r))
    b.sleep(6)
    verdict("Spiel steht: kein neuer Frame, Commander unbewegt",
            b.frame == frame and dist(commander(b)["pos"], at) < 1, "Frame %d -> %d" % (frame, b.frame))
    verdict("Meldungen laufen in der Pause weiter", b.count["snapshot"] > snapshots + 5,
            "%d Snapshots in 6 s" % (b.count["snapshot"] - snapshots))
    count = len(games)
    send(b, "pause", paused=True)
    b.sleep(3)
    verdict("zweites pause true aendert nichts", len(games) == count and b.game["paused"] and b.frame == frame,
            json.dumps(games[count:]))
    error(b, "pause", "bad_param", paused=1)
    verdict("nach bad_param weiter angehalten", b.game["paused"] and b.frame == frame)
    send(b, "pause", paused=False)
    got = b.until(lambda m: m["msg"] == "game" and not m["paused"], 10)
    verdict("game meldet das Weiterlaufen", bool(got), json.dumps(b.game))
    b.sleep(8)
    verdict("Spiel laeuft: neue Frames, Befehl aus der Pause wirkt",
            b.frame > frame + 60 and dist(commander(b)["pos"], at) > 40,
            "Frame %d -> %d, %.0f Elmos" % (frame, b.frame, dist(commander(b)["pos"], at)))
    count = len(games)
    send(b, "pause", paused=False)
    b.sleep(3)
    verdict("zweites pause false aendert nichts", len(games) == count and not b.game["paused"], json.dumps(games[count:]))

def run(port, mode):
    with socket.socket() as srv:
        srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        srv.bind(("127.0.0.1", port))
        srv.listen(1)
        srv.settimeout(600)
        b = Bridge(srv)
    boxes, games = [], []  # alle startbox- und game-Nachrichten
    timed = []             # (arrival, game message)
    read = b.read

    def reading(timeout=30):
        m = read(timeout)
        if m["msg"] in ("startbox", "game"):
            (boxes if m["msg"] == "startbox" else games).append(m)
            if m["msg"] == "game":
                timed.append((time.monotonic(), m))
            print(m["msg"], json.dumps(m)[:400], flush=True)
        return m

    b.read = reading
    want = chosen_at = None
    if verdict("hello", bool(b.hello or b.until(lambda m: m["msg"] == "hello", 120)), "no hello"):
        ally_starts(b)
    if mode == "startpos":
        got = start_position(b, boxes)
        if got is None:
            return
        want, chosen_at = got
    running = b.until(lambda m: m["msg"] == "game" and m["phase"] == "running", 120)
    if not verdict("Spielbeginn", bool(running), json.dumps(b.game)):
        return
    if chosen_at:
        print("Spielbeginn %.1f s nach der letzten Wahl" % (time.monotonic() - chosen_at), flush=True)
    b.sleep(8)
    start_phase(timed, mode)
    if mode == "startpos":
        closed = {"protocol_version": 6, "msg": "startbox", "open": False, "boxes": [], "points": []}
        verdict("Wahl geschlossen", boxes[-1] == closed and sum(not m["open"] for m in boxes) == 1,
                json.dumps(boxes[-1])[:200])
        com = commander(b)
        verdict("Commander an der gewaehlten Stelle", bool(com) and dist(com["pos"], want) < NEAR,
                "gewaehlt %s, Commander %s" % (want, com and com["pos"]))
    else:
        verdict("nie eine startbox: die Partie verlangt keine", not boxes, json.dumps(boxes)[:200])
    error(b, "startpos", "no_choice", target=[100, 0, 100])
    pause(b, games)
    verdict("Vertrag und Sicht", not b.violations, "; ".join(b.violations))

def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--port", type=int, default=47800)
    p.add_argument("--mode", choices=("startpos", "pause"), required=True)
    a = p.parse_args()
    try:
        run(a.port, a.mode)
    except (AssertionError, OSError) as e:
        verdict("Verbindung", False, repr(e))
    failed = [n for n, s in results.items() if s == "FAIL"]
    print("%d PASS, %d FAIL" % (sum(s == "PASS" for s in results.values()), len(failed)))
    return 1 if failed or not results else 0

if __name__ == "__main__":
    sys.exit(main())
