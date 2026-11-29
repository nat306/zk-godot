#!/usr/bin/env python3
"""Counterpart for tests/couple_run.py behaviour --scene support (ZKG-161): Teleporter, Target on the move and
Aircraft Command on the real engine, driven with bridge commands like the client's. Units are spawned by
tests/zkg_behaviourprobe.lua (against NullAI), which also reports their command queues, set target, teleport and
ammunition states. One line per behaviour: RESULT <name>: works | no effect | untestable - <measurement>.

Counter run --no-commands: the orders that prepare a situation are sent, the command under test is not. teleport: the
unit is moved to the beacon instead, so it stands where a waiting unit would. teleport_abort: the aborting order is
left out. Every result must then be "no effect": the situation to judge arose and the effect did not. "untestable"
does not count. The run ends with game time still passing, so an engine that died on the way gives no results.

  python3 -B tests/support_check.py --infolog <engine infolog.txt> [--port 47800] [--no-commands]"""
import argparse, math, os, re, socket, sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from behaviour_check import FIRE_STATE, MOVE_STATE
from e2e_driver import Bridge
from units_check import ATTACK, HOLD_FIRE, FIRE_AT_WILL, MOVE, WAIT, Units

SET_TARGET, CANCEL_TARGET, SET_TARGET_CIRCLE = 34923, 34924, 34925
REARM, EXCLUDE_PAD, PLACE_BEACON, WAIT_AT_BEACON = 33410, 33413, 35170, 35171
RADIUS = 200  # elmos around a beacon from which units are teleported

OWN = {
    "djinn": ("amphtele", 1200, 3000), "djinn_move": ("amphtele", 1200, 2300),
    "djinn_place": ("amphtele", 1200, 1700),
    "rider": ("shieldraid", 2750, 3100), "heavy": ("tankheavyassault", 2800, 2800),
    "set": ("cloaksnipe", 3600, 600), "cancel": ("cloaksnipe", 5200, 600), "ground": ("cloaksnipe", 3600, 1900),
    "area": ("cloaksnipe", 5200, 1900), "towards": ("cloakriot", 3600, 3000),
    "eye": ("staticradar", 5000, 3250), "eye_set": ("staticradar", 4450, 400), "eye_area": ("staticradar", 5350, 2550),
    "eye_cancel": ("staticradar", 5600, 950),
    "pad_near": ("staticrearm", 1100, 600), "pad_far": ("staticrearm", 2500, 600),
    "bomber_auto": ("bomberprec", 450, 450), "bomber_order": ("bomberprec", 450, 800),
    "bomber_exclude": ("bomberprec", 750, 350), "eye_bombed": ("staticradar", 500, 1550),
}
TARGETS = {
    "set_near": ("factoryshield", 3600, 900), "set_far": ("factoryshield", 4050, 600),
    "cancel": ("factoryshield", 5200, 950),
    "area_near": ("factoryshield", 4900, 2150), "area_far": ("factoryshield", 4900, 2420),
    "towards": ("energysolar", 5000, 3000),
    "bombed": ("factoryshield", 600, 1300),
}
GROUND = (3950, 1900)  # set target on the ground
# the nearer of the two area targets to the unit is the farther one from the centre, so the two choice rules differ
CIRCLE = (4900, 2300, 250)
SPOTS = {"djinn": (2400, 3000), "move_first": (2000, 2300), "move_second": (2400, 2300), "place": (2007, 1893)}
PLACED = (2000, 1888)  # "place" rounded to the 16 elmo grid
AWAY = (3100, 3500)  # the order that aborts a teleport
RESULTS = ("beacon_place", "beacon_replace", "teleport", "teleport_abort", "target_set", "target_ground",
           "target_area", "target_cancel", "target_towards", "pad_rearm", "pad_exclude")
COUNTERS = {"--no-commands": set(RESULTS)}


def scene_lua():
    def block(units):
        return "".join('    { "%s", %d, %d },\n' % u for u in units)
    marks = [GROUND, CIRCLE[:2], AWAY] + list(SPOTS.values())
    return ("return {\n  queues = true,\n  extra = true,\n  support = true,\n  own = {\n%s  },\n  targets = {\n%s"
            "  },\n  marks = {\n%s  },\n}\n") % (
        block(OWN.values()), block(TARGETS.values()), "".join("    { %d, %d },\n" % m for m in marks))


def placed_beacon(r):
    """Own beacon exactly on the grid point: the ordered point itself is less than a grid step away."""
    return r.find(("tele_beacon",) + PLACED, "own", 1)


def circle_separates(unit, near, far):
    """Both targets (x, z) inside the circle; near is nearer to the unit, far is nearer to the circle's centre."""
    centre = CIRCLE[:2]
    return (all(math.dist(centre, t) < CIRCLE[2] for t in (near, far))
            and math.dist(unit, near) < math.dist(unit, far) and math.dist(centre, far) < math.dist(centre, near))


def scenario(r):
    b = r.b
    if not b.until(lambda m: m["msg"] == "game" and m["phase"] == "running", 90):
        raise AssertionError("game did not start")

    def all_own():
        r.ids = {k: i for k, i in ((k, r.find(s, "own", 100)) for k, s in OWN.items()) if i is not None}
        return len(r.ids) == len(OWN)

    if not b.wait(all_own, 60):
        raise AssertionError("missing own units: %s" % sorted(set(OWN) - set(r.ids)))
    print("own units: %s" % r.ids, flush=True)
    r.advance(4)  # Zero-K applies its default unit states
    ids = r.ids

    def ground(spot):
        return [spot[0], r.ground.get(spot, 100), spot[1]]

    snipers = ("set", "cancel", "ground", "area", "towards")
    bombers = ("bomber_auto", "bomber_order", "bomber_exclude")
    for key in snipers + bombers:
        r.order(key, FIRE_STATE, [HOLD_FIRE], setup=True)
        if key in snipers:
            r.order(key, MOVE_STATE, [0], setup=True)
    with open(os.path.join(os.path.dirname(r.infolog), "zkg_targets.flag"), "w"):
        pass
    if not b.wait(lambda: all(r.find(s, "enemy", 120) is not None for s in TARGETS.values()), 20):
        raise AssertionError("targets not seen: %s" % [k for k, s in TARGETS.items() if r.find(s, "enemy", 120) is None])
    r.targets = {k: r.find(s, "enemy", 120) for k, s in TARGETS.items()}
    print("targets: %s" % r.targets, flush=True)

    def latest(key):
        r.probe()
        rows = r.history.get(ids[key], [])
        return rows[-1] if rows else {}

    def alive(key):
        return ids[key] in b.units

    def beacon(spot):
        return r.find(("tele_beacon",) + spot, "own", 16)

    # --- cancel target, judged first: in some runs the engine's factory at this spot loses hit points from its spawn on
    # (cause unknown) and is gone about 28 s later
    def target(key):
        return latest(key).get("target"), latest(key).get("ttype")

    foe = r.targets["cancel"]
    r.order("cancel", SET_TARGET, [foe], setup=True)
    r.advance(2)
    had = target("cancel")
    r.order("cancel", CANCEL_TARGET, [])
    r.advance(3)
    r.judge("target_cancel", alive("cancel") and had == (str(foe), "2") and foe in b.units,
            target("cancel")[1] == "0",
            "target before %s, after cancel %s" % (had, target("cancel")))

    # --- teleport beacons: one set up for the riders, one to be replaced, one to be placed
    r.order("djinn", PLACE_BEACON, ground(SPOTS["djinn"]), setup=True)
    r.order("djinn_move", PLACE_BEACON, ground(SPOTS["move_first"]), setup=True)
    r.order("djinn_place", PLACE_BEACON, ground(SPOTS["place"]))
    b.wait(lambda: beacon(SPOTS["djinn"]) and beacon(SPOTS["move_first"]) and latest("djinn").get("deploy") == "1", 40)
    r.advance(3)
    lamp, first = beacon(SPOTS["djinn"]), beacon(SPOTS["move_first"])
    placed = placed_beacon(r)
    queue = r.ids_in_queue("djinn_place")
    r.judge("beacon_place", alive("djinn_place") and latest("djinn_place").get("alt") == "0" and lamp is not None,
            placed is not None and PLACE_BEACON not in queue,
            "order at %s: own beacon exactly at %s %s, Djinn queue %s (another Djinn placed its beacon: %s)" % (
                SPOTS["place"], PLACED, placed, queue, lamp))
    r.order("djinn_move", PLACE_BEACON, ground(SPOTS["move_second"]))
    b.wait(lambda: beacon(SPOTS["move_second"]) is not None, 20)
    r.advance(2)
    second = beacon(SPOTS["move_second"])
    r.judge("beacon_replace", first is not None and alive("djinn_move"),
            second is not None and first not in b.units,
            "first beacon %s still there %s, beacon at the second spot %s" % (first, first in b.units, second))

    # --- teleport of a waiting unit
    def near(key, other):
        return r.away(key, r.xz(other)) if r.xz(other) else float("inf")

    deployed = latest("djinn").get("deploy") == "1" and lamp is not None
    start = near("rider", "djinn")
    if r.send and lamp is not None:
        r.order("rider", WAIT_AT_BEACON, [lamp])
    else:
        r.order("rider", MOVE, ground(SPOTS["djinn"]), setup=True)
    closest = []

    def arrived():
        closest.append(r.away("rider", SPOTS["djinn"]))
        return near("rider", "djinn") < RADIUS

    b.wait(arrived, 30)
    r.advance(1)
    gap, queue = near("rider", "djinn"), r.ids_in_queue("rider")
    r.judge("teleport", deployed and alive("rider") and start > 1000 and min(closest) < RADIUS,
            gap < RADIUS and WAIT_AT_BEACON not in queue,
            "Djinn deployed %s, rider %.0f from it before, within %.0f of the beacon; afterwards %.0f from the Djinn, "
            "queue %s" % (deployed, start, min(closest), gap, queue))

    # --- a new order during the teleport of a heavy unit
    if lamp is not None:
        r.order("heavy", WAIT_AT_BEACON, [lamp], setup=True)
    mine = str(ids["heavy"])
    started = bool(b.wait(lambda: latest("djinn").get("teleportiee") == mine, 30))
    at = b.frame
    r.order("heavy", MOVE, ground(AWAY))
    r.advance(15)
    gap = near("heavy", "djinn")
    taken = [s["teleportiee"] for s in r.history[ids["djinn"]] if int(s["frame"]) > at + 30]
    r.judge("teleport_abort", started and alive("heavy") and alive("djinn"),
            gap > 800 and bool(taken) and mine not in taken,
            "teleport of the heavy unit started %s; move ordered then: 15 s later %.0f from the Djinn, still being "
            "teleported %s" % (started, gap, mine in taken))

    # --- set target
    # the bridge takes a unit as a target only while it is in sight or on radar
    wanted = [r.targets[k] for k in ("set_far", "area_near", "area_far", "towards")]

    def seen():
        return all(i in b.units for i in wanted)

    if not b.wait(seen, 20):
        raise AssertionError("targets out of sight before the set target orders: %s" % [
            k for k, i in r.targets.items() if i not in b.units])
    print("frame %s: all set target targets seen: %s" % (b.frame, {i: b.units[i]["visibility"] for i in wanted}),
          flush=True)
    for key in ("set", "ground", "area"):
        r.order(key, FIRE_STATE, [FIRE_AT_WILL], setup=True)
    r.order("set", WAIT, [], setup=True)
    r.advance(2)
    before = {k: target(k) for k in snipers}
    far = str(r.targets["set_far"])
    r.order("set", SET_TARGET, [r.targets["set_far"]], queue=True)
    r.order("ground", SET_TARGET, ground(GROUND))
    r.order("area", SET_TARGET_CIRCLE, ground(CIRCLE[:2]) + [CIRCLE[2]])
    r.advance(8)
    queue = r.ids_in_queue("set")
    aims = {s["aim"] for s in r.history[ids["set"]][-8:]}
    r.judge("target_set", alive("set") and r.targets["set_far"] in b.units and queue[:1] == [WAIT],
            target("set") == (far, "2") and far in aims and queue == [WAIT],
            "set target on the farther enemy %s, queued behind a wait: target %s (before %s), weapon aimed at %s, "
            "queue %s" % (far, target("set"), before["set"], sorted(aims), queue))
    spot = (latest("ground").get("tx"), latest("ground").get("tz"))
    r.judge("target_ground", alive("ground") and before["ground"][1] != "1",
            target("ground")[1] == "1" and spot == (str(GROUND[0]), str(GROUND[1])),
            "set target on the ground at %s: target type %s at %s" % (GROUND, target("ground")[1], spot))
    wanted = str(r.targets["area_near"])
    spots = [r.xz(i) for i in ("area", r.targets["area_near"], r.targets["area_far"])]
    r.judge("target_area", alive("area") and None not in spots and circle_separates(*spots),
            target("area") == (wanted, "2"),
            "set target circle over two enemies %s and %s: target %s, the nearer to the unit (farther from the centre) "
            "is %s; unit, near, far at %s" % (
                r.targets["area_near"], r.targets["area_far"], target("area"), wanted, spots))

    # --- fire towards: hold fire, enemy far outside the range
    def shots():
        return {s["weapon"] for s in r.history[ids["towards"]] if int(s["frame"]) >= since}

    since = b.frame
    away = r.away("towards", TARGETS["towards"][1:])
    r.order("towards", SET_TARGET, [r.targets["towards"]], ctrl=True)
    r.advance(20)
    s = latest("towards")
    r.judge("target_towards", alive("towards") and s.get("firestate") == "0" and away > 1200
            and r.targets["towards"] in b.units,
            s.get("target") == str(r.targets["towards"]) and float(s.get("towards", "0")) > 0 and len(shots()) > 1,
            "hold fire, enemy %.0f away, set target with Ctrl: target %s, fire towards %s, weapon reload frames %s" % (
                away, s.get("target"), s.get("towards"), sorted(shots())))

    # --- aircraft: attack until empty, then rearm
    def visited(key):
        """Name of the pad at which the bomber was reloading, None without such a sample near a pad."""
        for s in r.history.get(ids[key], []):
            if s["noammo"] == "2":
                at = (float(s["x"]), float(s["z"]))
                for pad in ("pad_near", "pad_far"):
                    if math.dist(at, OWN[pad][1:]) < 200:
                        return pad

    def ammo(key):
        return latest(key).get("noammo")

    def sortie(keys, on_empty=None):
        for key in keys:
            r.order(key, ATTACK, [r.targets["bombed"]], setup=True)
        empty, handled = set(), set()

        def done():
            for key in keys:
                if ammo(key) == "1":
                    empty.add(key)
                if key in empty and key not in handled:
                    handled.add(key)
                    if on_empty:
                        on_empty(key)
            return all(k in empty and ammo(k) == "0" for k in keys)

        b.wait(done, 90)
        return empty

    def order_far(key):
        if key == "bomber_order":
            r.order(key, REARM, [ids["pad_far"]])

    empty = sortie(("bomber_auto", "bomber_order"), order_far)
    auto, ordered = visited("bomber_auto"), visited("bomber_order")
    r.judge("pad_rearm", {"bomber_auto", "bomber_order"} <= empty and auto == "pad_near" and ordered is not None,
            ordered == "pad_far" and ammo("bomber_order") == "0",
            "both bombers emptied; without an order one reloaded at %s, the one ordered to rearm at the far pad at %s "
            "(ammunition state at the end %s)" % (auto, ordered, ammo("bomber_order")))
    r.order("bomber_exclude", EXCLUDE_PAD, [ids["pad_near"]])
    r.advance(2)
    flag = latest("pad_near").get("excluded")
    empty = sortie(("bomber_exclude",))
    used = visited("bomber_exclude")
    r.judge("pad_exclude", "bomber_exclude" in empty and used is not None and alive("pad_near"),
            flag == "1" and used == "pad_far",
            "exclude order on the near pad: excluded flag %s; the bomber emptied afterwards reloaded at %s" % (
                flag, used))
    r.advance(2)  # the engine lived through everything judged above


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("--infolog", required=True)
    a.add_argument("--port", type=int, default=47800)
    a.add_argument("--no-commands", action="store_true")
    a = a.parse_args()
    broken, r = [], None
    try:
        with socket.socket() as srv:
            srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            srv.bind(("127.0.0.1", a.port))
            srv.listen(1)
            srv.settimeout(90)
            b = Bridge(srv)
        r = Units(b, a.infolog, send=not a.no_commands)
        scenario(r)
        broken = list(b.violations)
        refused = [s for s in r.status if s != "accepted"]
        if refused:
            broken.append("command not accepted: %s" % refused)
    except (AssertionError, OSError) as e:
        broken.append(repr(e))
    results = r.results if r else {}
    print("SUMMARY %s (counter run: %s, commands sent: %d)" % (results, a.no_commands, len(r.status) if r else 0))
    for text in broken:
        print("BROKEN", text)
    expected = "no effect" if a.no_commands else "works"
    bad = sorted(k for k in RESULTS if results.get(k) != expected)
    ok = not bad and set(results) == set(RESULTS) and not broken
    print("SUPPORT %s: expected %r for all of %d results, not so: %s" % (
        "OK" if ok else "FAIL", expected, len(RESULTS), bad))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
