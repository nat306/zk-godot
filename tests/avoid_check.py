#!/usr/bin/env python3
"""Counterpart for tests/couple_run.py avoid: the "Avoid anti air" state button of the bridge on the real engine.
Plays the client on 127.0.0.1. Own aircraft from tests/zkg_behaviourprobe.lua fly past one enemy anti-air turret
(Razor, range 490, avoidance ring 740) which an own radar tower keeps in sight. Phases: the button in the command
descriptions; lanes (a move order through the turret's ring, button default, off or on); guard (a command whose
only parameter is a unit ID, the guarded unit is on the far side); release (button switched off while a detour is
flown); insert (a move put in front of the queue while a detour is flown, Space in the client). One line per check: RESULT <check>: PASS | FAIL - <measurement>.

--expect says what is loaded, and with it what has to be observed:
  feature  the bridge of this repository (default)
  none     a bridge without the feature (counter run): no button, every aircraft flies into weapon range
  original a bridge without the feature plus the player's widget "Owl Anti-Air Avoidance": only Owls avoid
           (its behaviour with the guard command is printed as an observation, not judged)

  python3 -B tests/avoid_check.py --infolog <engine infolog.txt> [--port 47800] [--expect feature|none|original]"""
import argparse, math, os, re, socket, sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from behaviour_check import FIRE_STATE, MOVE_STATE, Run, point
from e2e_driver import Bridge

AVOID, GUARD = 39815, 25
AA = ("turretaaclose", 3000, 2000)
AA_RANGE = 490
GOAL_X = 5300
OWN = {
    "spotter": ("staticradar", 3000, 2770),
    # West of the turret, its guards start east of it: a unit ID read as x coordinate (the bug of the player's
    # widget) lies far to the east, so a guard which is led there does not arrive.
    "ward": ("shieldraid", 600, 2000),
    "owl_default": ("planescout", 700, 1750), "owl_off": ("planescout", 700, 2200),
    "gun_default": ("gunshipraid", 900, 1900), "gun_on": ("gunshipraid", 900, 2100),
    "fighter_on": ("planefighter", 700, 2000), "con_on": ("planecon", 900, 2350),
    "owl_guard": ("planescout", 5600, 1800), "gun_guard": ("gunshipraid", 5600, 2200),
    "gun_release": ("gunshipraid", 500, 2600), "gun_insert": ("gunshipraid", 500, 1400),
    "athena": ("athena", 600, 3300), "bomber": ("bomberprec", 1200, 3300), "ground": ("shieldraid", 1800, 3500),
}
LANES = ("owl_default", "owl_off", "gun_default", "gun_on", "fighter_on", "con_on")
AIR = tuple(k for k in OWN if k not in ("spotter", "ward", "ground"))
# What each lane has to do, per --expect.
EXPECT = {
    "feature": dict(owl_default="avoid", owl_off="cross", gun_default="cross", gun_on="avoid", fighter_on="avoid",
                    con_on="avoid", owl_guard="avoid", gun_guard="avoid"),
    "none": dict.fromkeys(LANES + ("owl_guard", "gun_guard"), "cross"),
    "original": dict(dict.fromkeys(LANES + ("gun_guard",), "cross"), owl_default="avoid", owl_off="avoid"),
}


def scene_lua():
    def block(units):
        return "".join('    { "%s", %d, %d },\n' % u for u in units)
    return "return {\n  queues = true,\n  own = {\n%s  },\n  targets = {\n%s  },\n  marks = {},\n}\n" % (
        block(OWN.values()), block([AA]))


def segment_distance(p, a, b):
    dx, dz = b[0] - a[0], b[1] - a[1]
    length = dx * dx + dz * dz
    t = max(0, min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dz) / length)) if length else 0
    return math.hypot(a[0] + t * dx - p[0], a[1] + t * dz - p[1])


class Avoid(Run):
    def __init__(self, b, infolog, expect):
        super().__init__(b, infolog, True)
        self.expect, self.checks, self.low_hp = expect, [], {}

    def check(self, name, ok, detail):
        self.checks.append((name, bool(ok)))
        print("RESULT %s: %s - %s" % (name, "PASS" if ok else "FAIL", detail), flush=True)

    def note_hp(self):
        for key, i in self.ids.items():
            u = self.b.units.get(i)
            if u and "hp" in u:
                self.low_hp[key] = min(u["hp"], self.low_hp.get(key, 1))

    def queue(self, key):
        """Newest command queue the probe wrote: list of (command, options, parameters)."""
        mark = " id=%d q=" % self.ids[key]
        with open(self.infolog, errors="replace") as f:
            rows = [line.rstrip("\n").split(mark, 1)[1] for line in f if "ZKGB q " in line and mark in line]
        return [parse(c) for c in rows[-1].split(";") if c] if rows else []

    def queues(self, key, first):
        mark = " id=%d q=" % self.ids[key]
        found = []
        with open(self.infolog, errors="replace") as f:
            for line in f:
                if "ZKGB q " in line and mark in line:
                    frame = int(re.search(r"frame=(\d+)", line).group(1))
                    if frame >= first:
                        found.append([parse(c) for c in line.rstrip("\n").split(mark, 1)[1].split(";") if c])
        return found

    def button(self, units):
        self.b.select([self.ids[k] for k in units])
        return self.b.desc(AVOID)

    def toggle(self, key, value):
        r = self.b.command("cmd", [self.ids[key]], cmd=AVOID, params=[value])
        self.status.append(r.get("text") or r.get("code"))
        print("sent %s avoid=%d -> %s" % (key, value, r), flush=True)

    def order(self, kind, key, setup=False, **fields):
        """setup: preparation which not every unit has a button for; its answer is not judged."""
        r = self.b.command(kind, [self.ids[key]], **fields)
        if not setup:
            self.status.append(r.get("text") or r.get("code"))
        print("sent %s %s %s -> %s" % (key, kind, fields, r), flush=True)

    def flight(self, key, first):
        """Closest horizontal distance to the turret (between two probe samples), lowest hp, path samples."""
        rows = [(int(s["x"]), int(s["z"])) for s in self.history.get(self.ids[key], []) if int(s["frame"]) >= first]
        close = min((segment_distance(AA[1:], a, b) for a, b in zip(rows, rows[1:])), default=float("inf"))
        return close, self.low_hp.get(key, 1), rows

    def judge(self, name, key, goal, first, reach=350):
        close, hp, rows = self.flight(key, first)
        alive = self.unit(key) is not None
        left = min((math.hypot(x - goal[0], z - goal[1]) for x, z in rows), default=float("inf"))
        kept_out = alive and hp >= 1 and close > AA_RANGE
        got = "avoid" if kept_out else "cross" if close < AA_RANGE + 50 or hp < 1 or not alive else "unclear"
        detail = ("closest to the turret %.0f (range %d), lowest hp %.2f, alive %s, closest to the goal %.0f" % (
            close, AA_RANGE, hp, alive, left))
        want = EXPECT[self.expect].get(key)
        if want is None:
            print("OBSERVED %s: %s, %s" % (name, got, detail), flush=True)
            return
        ok = got == want and (want != "avoid" or left < reach)
        self.check(name, ok, "expected %s, got %s; %s" % (want, got, detail))


def detour(r, key, goal):
    """Orders a move through the ring and waits for the move of the bridge; the queue with it, None if there is none."""
    r.order("move", key, target=point(*goal))
    for _ in range(80):
        r.advance(0.25)
        queue = r.queue(key)
        if queue and internal_move(queue[0]):
            return queue


def insert(r):
    """A front insert while a detour is flown: the move of the bridge must not stay behind the player's order."""
    goal, front = [float(GOAL_X), 2000.0], [900.0, 600.0]
    before = detour(r, "gun_insert", (GOAL_X, 2000))
    if not before:
        r.check("insert", False, "no detour appeared, queue %s" % r.queue("gun_insert"))
        return
    first = r.b.frame
    r.order("cmd", "gun_insert", cmd=10, params=[front[0], 0, front[1]], meta=True)
    r.advance(1.5)
    after = r.queue("gun_insert")
    r.advance(6)
    later = r.queues("gun_insert", first + 45)
    # A move of the bridge may lead the unit (first entry); behind any other order it is left over.
    left = [q for q in later if any(internal_move(c) for c in q[1:])]
    moves = [c[2][0::2] for c in after if not internal_move(c)]
    r.check("insert_orders", not left and moves == [front, goal],
            "queue before %s, 1.5 s after the front insert %s; %d of %d later samples with a move of the bridge behind "
            "another order" % (before, after, len(left), len(later)))
    off = r.b.frame
    r.toggle("gun_insert", 0)
    r.advance(3)
    rows = r.queues("gun_insert", off + 45)
    stale = [q for q in rows if any(internal_move(c) for c in q)]
    r.check("insert_release", rows and not stale, "after switching off %d of %d samples with a move of the bridge%s" % (
        len(stale), len(rows), ", e.g. %s" % stale[0] if stale else ""))


def parse(text):
    cmd, opts, params = text.split(":")
    return int(cmd), int(opts), [float(p) for p in params.split(",") if p]


def internal_move(command):
    return command[0] == 10 and command[1] & 8 != 0


def bridge_move(command):
    """An internal move which is not the engine's own: a guarding unit gets one to the ward (it does not move)."""
    return internal_move(command) and math.dist(command[2][0::2], OWN["ward"][1:]) > 200


def scenario(r):
    b = r.b
    feature = r.expect == "feature"
    if not b.until(lambda m: m["msg"] == "game" and m["phase"] == "running", 90):
        raise AssertionError("game did not start")

    def all_own():
        r.ids = {k: i for k, i in ((k, r.find(s, "own", 250)) for k, s in OWN.items()) if i is not None}
        return len(set(r.ids.values())) == len(OWN)

    if not b.wait(all_own, 40):
        raise AssertionError("missing own units: %s" % sorted(set(OWN) - set(r.ids)))
    r.advance(2)
    # Nothing but the tested orders moves or shoots.
    for key in AIR:
        r.order("cmd", key, setup=True, cmd=FIRE_STATE, params=[0])
        r.order("cmd", key, setup=True, cmd=MOVE_STATE, params=[0])
    r.advance(1)

    # The button.
    shown = {k: r.button([k]) for k in AIR}
    for key in ("owl_default", "gun_on", "fighter_on", "con_on", "athena", "bomber"):
        states = [c["action"] for c in b.desc_all() if "states" in c] if r.button([key]) is not None else []
        print("states of %s (%d): %s" % (key, len(states), " ".join(states)), flush=True)
    ground = r.button(["ground"])
    both = r.button(["ground", "gun_default"])
    mixed = r.button(["owl_default", "gun_default"])
    if feature:
        wrong = {k: d for k, d in shown.items() if d.get("states") != ["Off", "On"]
                 or d.get("value") != (1 if OWN[k][0] == "planescout" else 0) or d.get("mixed")}
        r.check("button_every_aircraft", not wrong,
                "%d aircraft of %d types have the button, default on for planescout only; wrong: %s" % (
                    len(shown) - len(wrong), len({OWN[k][0] for k in AIR}), wrong))
        r.check("button_ground", not ground and both.get("value") == 0 and not both.get("mixed"),
                "ground unit alone: %s; ground unit with a gunship: %s" % (ground, both))
        r.check("button_mixed", mixed.get("mixed") is True, "Owl with gunship: %s" % mixed)
    else:
        r.check("button_absent", not any(shown.values()), "command descriptions: %s" % shown)

    with open(os.path.join(os.path.dirname(r.infolog), "zkg_targets.flag"), "w"):
        pass

    def turret():
        found = r.find(AA, "enemy", 90)
        if found is not None:
            r.targets["aa"] = found
        return found is not None

    if not b.wait(turret, 15):
        raise AssertionError("turret not seen")

    if feature:
        r.toggle("owl_off", 0)
        for key in ("gun_on", "fighter_on", "con_on", "gun_guard", "gun_release", "gun_insert"):
            r.toggle(key, 1)
        r.advance(1)
        values = {k: r.button([k]).get("value") for k in ("owl_default", "owl_off", "gun_default", "gun_on")}
        r.check("button_per_unit", values == dict(owl_default=1, owl_off=0, gun_default=0, gun_on=1),
                "values after the clicks: %s" % values)
        r.button(["gun_default", "gun_on"])
        r.check("button_mixed_after_click", b.desc(AVOID).get("mixed") is True, "%s" % b.desc(AVOID))
    r.advance(1)

    # Lanes: one move order through the ring.
    first = b.frame
    for key in LANES:
        r.order("move", key, target=point(GOAL_X, OWN[key][2]))
    r.advance(34)
    for key in LANES:
        r.judge("lane_" + key, key, (GOAL_X, OWN[key][2]), first)
    if feature:
        for key in ("owl_default", "gun_on"):
            goal = [float(GOAL_X), float(OWN[key][2])]
            seen = r.queues(key, first)
            detours = [q for q in seen if q and internal_move(q[0])]
            kept = [q for q in detours if any(c[0] == 10 and not c[1] & 8 and c[2][0::2] == goal for c in q[1:])]
            r.check("queue_" + key, detours and len(kept) == len(detours),
                    "%d samples with a detour move in front, the player's move behind it in %d of them" % (
                        len(detours), len(kept)))

    # Guard: the only parameter is the ID of the unit on the far side.
    first = b.frame
    for key in ("owl_guard", "gun_guard"):
        r.order("cmd", key, cmd=GUARD, params=[r.ids["ward"]])
    r.advance(1)
    print("guard queues: %s %s (ward id %d)" % (r.queue("owl_guard"), r.queue("gun_guard"), r.ids["ward"]), flush=True)
    r.advance(33)
    for key in ("owl_guard", "gun_guard"):
        r.judge("guard_" + key, key, OWN["ward"][1:], first, 600)

    # Release: switch off while a detour is being flown.
    if not feature:
        return
    goal = [float(GOAL_X), 2000.0]
    before = detour(r, "gun_release", (GOAL_X, 2000))
    if not before:
        r.check("release", False, "no detour appeared, queue %s" % r.queue("gun_release"))
        return
    off = b.frame
    r.toggle("gun_release", 0)
    r.advance(1.5)
    after = r.queue("gun_release")
    r.advance(25)
    later = r.queues("gun_release", off + 45)
    close, hp, _ = r.flight("gun_release", off)
    clean = (after and not any(internal_move(c) for c in after) and after[0][2][0::2] == goal
             and not any(internal_move(c) for q in later for c in q))
    r.check("release_orders", clean, "queue before %s, 1.5 s after switching off %s" % (before, after))
    r.check("release_flies_on", close < AA_RANGE + 50 or hp < 1 or r.unit("gun_release") is None,
            "after switching off: closest to the turret %.0f, lowest hp %.2f, alive %s" % (
                close, hp, r.unit("gun_release") is not None))
    insert(r)
    samples = [q for key in AIR for q in r.queues(key, 0)]
    double = [q for q in samples if sum(bridge_move(c) for c in q) > 1]
    r.check("one_move", samples and not double, "%d of %d queue samples with two or more moves of the bridge%s" % (
        len(double), len(samples), ", e.g. %s" % double[0] if double else ""))


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--port", type=int, default=47800)
    p.add_argument("--infolog", required=True)
    p.add_argument("--expect", choices=sorted(EXPECT), default="feature")
    a = p.parse_args()
    broken, r = [], None
    try:
        with socket.socket() as srv:
            srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            srv.bind(("127.0.0.1", a.port))
            srv.listen(1)
            srv.settimeout(90)
            b = Bridge(srv)
        r = Avoid(b, a.infolog, a.expect)
        scenario(r)
        broken = list(b.violations)
        if any(s != "accepted" for s in r.status):
            broken.append("command not accepted: %s" % r.status)
    except (AssertionError, OSError) as e:
        broken.append(repr(e))
    checks = r.checks if r else []
    failed = [n for n, ok in checks if not ok]
    print("SUMMARY expect=%s checks=%d failed=%d %s" % (a.expect, len(checks), len(failed), " ".join(failed)))
    for text in broken:
        print("BROKEN", text)
    return 0 if checks and not failed and not broken else 1


if __name__ == "__main__":
    sys.exit(main())
