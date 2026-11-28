#!/usr/bin/env python3
"""Counterpart for tests/couple_run.py behaviour --scene gadgets (ZKG-157): unit behaviour that Zero-K gadgets add,
on the real engine, driven with bridge commands like the client's. Units are spawned by
tests/zkg_behaviourprobe.lua (against NullAI), which also reports their command queues and states.
One line per behaviour: RESULT <name>: works | no effect | untestable - <measurement>.

Order of a run: the scene is spawned, state buttons are set, then the tested orders follow.
Counter run --without-gadgets: the same run, but between the state buttons and the tested orders the probe
removes the Zero-K gadgets in GADGETS ("/luarules disablegadget", allowed with cheats). Jumpjets stays, nobody
could jump without it: there the second jump is ordered after the 5 s in which the gadget spreads landing points.
Every result must then be "no effect": the situation to judge arose and the effect did not. "untestable" does not
count.

  python3 -B tests/gadgets_check.py --infolog <engine infolog.txt> [--port 47800] [--without-gadgets]"""
import argparse, math, os, re, socket, sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from behaviour_check import FIRE_STATE, JUMP, MOVE_STATE, point
from e2e_driver import Bridge, dist
from units_check import ATTACK, GUARD, HOLD_FIRE, FIRE_AT_WILL, MOVE, RAW_MOVE, Units, fmt

FACTORY_GUARD, SET_TARGET, WANT_ONOFF = 13921, 34923, 35667
RAW_BUILD, REARM, AP_FLY_STATE, PREVENT_BAIT, DONT_FIRE_AT_RADAR = 31110, 33410, 34569, 38293, 38372

OWN = {
    "raw_ground": ("shieldraid", 2000, 400), "raw_air": ("gunshipraid", 2000, 750),
    "con": ("cloakcon", 4500, 400),
    "factory": ("factoryshield", 3800, 2900),
    "plant_land": ("factorygunship", 2900, 3400), "plant_fly": ("factorygunship", 4700, 3400),
    # cheap targets: the solar collector is ignored from bait level 1 on, the radar (cost 55) from level 2 on
    "bait0": ("cloakskirm", 600, 1500), "bait1": ("cloakskirm", 600, 1900),
    "bait1r": ("cloakskirm", 600, 2300), "bait2": ("cloakskirm", 600, 2700),
    "radar": ("staticradar", 5900, 1900),
    # eyes on targets that are ordered before any unit gets near them
    "eye_factory": ("staticradar", 3800, 1800), "eye_bombed": ("staticradar", 4000, 900),
    "sniper_dots": ("cloaksnipe", 5400, 1200), "sniper_sight": ("cloaksnipe", 5400, 2600),
    "jumper": ("jumpraid", 2200, 1150), "follower": ("jumpraid", 2200, 1450),
    "capturer": ("vehcapture", 2700, 2500),
    "jammer": ("cloakjammer", 1300, 3600), "covered": ("shieldraid", 1460, 3600),
    "jammer_off": ("cloakjammer", 2100, 3600), "uncovered": ("shieldraid", 2260, 3600),
    "bomber": ("bomberprec", 3100, 350), "airpad": ("staticrearm", 3100, 900),
}
TARGETS = {
    "factory_enemy": ("factoryshield", 3800, 2350),
    "solar0": ("energysolar", 900, 1500), "solar1": ("energysolar", 900, 1900), "radar1r": ("staticradar", 900, 2300),
    "radar2": ("staticradar", 900, 2700),
    # unarmed mobile contacts without a jammer: beyond the snipers' sight (400), well inside their range (700, the
    # radar position is off) and the radar tower's radar
    "dot": ("vehcon", 4900, 1200), "dot_sight": ("vehcon", 4820, 2600),
    "prize": ("energysolar", 3050, 2500),
    "bombed": ("energypylon", 4000, 350),
}
RADAR_ONLY = ("dot", "dot_sight")
IMMOBILE = {"factoryshield", "energysolar", "staticradar", "energypylon"}  # the other targets are mobile
MEX_NEAR = (2800, 1700)  # the probe takes the metal spot nearest to this point
MEX_OFFSET = 32  # elmos beside the spot; the gadget snaps up to 50
BUILD_SPOT = (3600, 650)  # away from the enemy commander: building must not bring it into sight
RAW_GOALS = {"raw_ground": (2650, 400), "raw_air": (2650, 750)}
LANDING, AWAY = (2500, 1150), (2500, 750)
GADGETS = ("Command Raw Move", "Constructor Auto Assist", "Target on the move", "Bait Prevention",
           "Dont fire at radar", "Mex Placement", "Capture", "UnitCloakShield", "AirPlantParents",
           "Aircraft Command")  # one file each
RESULTS = ("raw_move", "raw_build", "factory_guard_ground", "factory_guard_air", "factory_guard_scope",
           "factory_target", "bait", "dont_fire_radar", "jump_spread", "air_parents", "mex_snap", "capture",
           "cloak_shield", "bomber_rearm")
COUNTERS = {"--without-gadgets": set(RESULTS)}


def scene_lua():
    def block(units):
        return "".join('    { "%s", %d, %d },\n' % u for u in units)
    return ("return {\n  queues = true,\n  extra = true,\n  gadgets = { %s},\n  own = {\n%s  },\n  targets = {\n%s"
            "  },\n  mex = { x = %d, z = %d, offset = %d },\n  marks = {\n%s  },\n}\n") % (
        "".join('"%s", ' % g for g in GADGETS), block(OWN.values()), block(TARGETS.values()), *MEX_NEAR, MEX_OFFSET,
        "".join("    { %d, %d },\n" % m for m in (LANDING, AWAY)))


def infolog(path):
    with open(path, errors="replace") as f:
        return f.read()


class Gadgets(Units):
    """Units, also keeping which enemies the snapshots show on radar and which mobile ones in line of sight."""

    def __init__(self, b, infolog, send):
        super().__init__(b, infolog, send)
        self.on_radar = set()  # unit ids seen as radar contacts
        self.in_sight = {}  # unit id of a mobile enemy -> positions it was seen at in line of sight

    def note_hp(self):
        super().note_hp()
        self.on_radar.update(u["id"] for u in self.b.of("radar"))
        for u in self.b.of("enemy"):
            if u["defid"] not in IMMOBILE:
                self.in_sight.setdefault(u["id"], set()).add((round(u["pos"][0]), round(u["pos"][2])))


def scenario(r, counter):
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
    folder = os.path.dirname(r.infolog)

    def ground(x, z):
        return [x, r.ground.get((x, z), 100), z]

    # --- state buttons, before any target exists
    shooters = ("bait0", "bait1", "bait1r", "bait2", "sniper_dots", "sniper_sight", "capturer")
    for key in shooters + ("bomber",):
        r.order(key, FIRE_STATE, [HOLD_FIRE])
        if key != "bomber":
            r.order(key, MOVE_STATE, [0])  # hold position: nobody walks towards its target
    # the capture unit would ignore its cheap target by default
    for key, level in (("bait0", 0), ("bait1", 1), ("bait1r", 1), ("bait2", 2), ("capturer", 0)):
        r.order(key, PREVENT_BAIT, [level])
    r.order("sniper_dots", DONT_FIRE_AT_RADAR, [1])
    r.order("sniper_sight", DONT_FIRE_AT_RADAR, [0])
    r.order("factory", FACTORY_GUARD, [1])
    r.order("plant_land", FACTORY_GUARD, [1])
    r.order("plant_land", AP_FLY_STATE, [1])
    r.order("plant_fly", AP_FLY_STATE, [0])
    r.order("jammer_off", WANT_ONOFF, [0])
    with open(os.path.join(folder, "zkg_targets.flag"), "w"):
        pass

    def seen(key):
        if key in RADAR_ONLY:  # a radar contact has no type and a position error
            return r.find(("",) + TARGETS[key][1:], "radar", 300)
        return r.find(TARGETS[key], "enemy", 120)

    if not b.wait(lambda: all(seen(k) is not None for k in TARGETS), 15):
        raise AssertionError("targets not seen: %s, enemies %s" % (
            [k for k in TARGETS if seen(k) is None],
            [(u["defid"], u["visibility"], [round(v) for v in u["pos"]]) for u in b.of("enemy") + b.of("radar")]))
    r.targets = {k: seen(k) for k in TARGETS}
    print("targets: %s" % r.targets, flush=True)
    r.order("factory", SET_TARGET, [r.targets["factory_enemy"]])
    r.advance(8)  # the cloak shields grow
    shield_before = r.state("covered", "cloaked"), r.state("uncovered", "cloaked")

    # --- counter run: the gadgets go
    if counter:
        with open(os.path.join(folder, "zkg_disable.flag"), "w"):
            pass

        def gone():
            r.advance(0.5)
            # the synced and the unsynced part may each report their file
            return len(set(re.findall(r"Removed: +(LuaRules/Gadgets/\S+\.lua)", infolog(r.infolog)))) >= len(GADGETS)

        if not b.wait(gone, 15):
            raise AssertionError("gadgets not removed: %s" % re.findall(r"Removed: .*", infolog(r.infolog)))
        print("removed %d gadgets" % len(GADGETS), flush=True)

    # --- tested orders
    with open(os.path.join(folder, "zkg_late.flag"), "w"):
        pass
    for key in shooters:
        r.order(key, FIRE_STATE, [FIRE_AT_WILL])
    for key, goal in RAW_GOALS.items():
        r.order(key, MOVE, ground(*goal))
    r.command("build", "con", target=point(*BUILD_SPOT), **{"def": "energysolar"})
    r.order("bomber", ATTACK, [r.targets["bombed"]])
    before = {u["id"] for u in b.of("own")}
    for name in ("shieldraid", "shieldcon", "shieldcon"):
        r.command("factory", "factory", count=1, **{"def": name})
    r.command("factory", "plant_land", count=1, **{"def": "gunshipcon"})
    r.command("factory", "plant_fly", count=1, **{"def": "gunshipraid"})
    r.order("jumper", JUMP, ground(*LANDING))
    first_jump = b.frame
    r.advance(1.5)
    raw = {k: r.queue(k) for k in RAW_GOALS}
    build_queue = r.queue("con")
    r.advance(0.5)
    r.order("jumper", MOVE, ground(*AWAY))
    r.advance(5 if counter else 1.6)
    jump_frame = b.frame
    jumper_gap = r.away("jumper", LANDING)
    r.order("follower", JUMP, ground(*LANDING))

    # --- the factories build
    made = {}  # role -> unit id
    cons = []  # the factory's constructors in the order they appeared

    def newcomers(name):
        return sorted(u["id"] for u in b.of("own") if u["id"] not in before and u["defid"] == name)

    def watch():
        r.advance(1)
        cons.extend(i for i in newcomers("shieldcon") if i not in cons)
        for role, found in (("raider", newcomers("shieldraid")), ("builder", cons[:1]), ("ordered", cons[1:2]),
                            ("lander", newcomers("gunshipcon")), ("flier", newcomers("gunshipraid"))):
            if found:
                made[role] = found[0]
        i = made.get("ordered")
        if i and "ordered_at" not in made and "build" in b.units.get(i, {}):
            made["ordered_at"] = b.frame
            r.ids["ordered"] = i
            r.command("move", "ordered", target=point(3300, 3050))
        done = [made.get(k) for k in ("raider", "builder", "ordered", "lander", "flier")]
        return all(i and "build" not in b.units.get(i, {"build": 0}) for i in done)

    if not b.wait(watch, 150):
        print("factories not done: %s" % made, flush=True)
    r.advance(8)
    print("built: %s" % made, flush=True)

    # --- manual attack on the bait that is ignored
    def damaged(key):  # all four are buildings in sight of their shooter: gone means destroyed
        return r.hp.get(key, 1) < 1 or r.targets[key] not in b.units

    auto = {k: damaged(k) for k in ("solar0", "solar1", "radar1r", "radar2")}
    if r.targets["radar2"] in b.units:  # destroyed already if nothing held the level 2 unit back
        r.order("bait2", ATTACK, [r.targets["radar2"]])
        r.advance(12)
    manual = damaged("radar2")

    # --- verdicts
    q, a = [c[0] for c in raw["raw_ground"]], [c[0] for c in raw["raw_air"]]
    r.judge("raw_move", bool(q) and bool(a), q[:1] == [RAW_MOVE] and a[:1] == [MOVE],
            "engine move: queue 1.5 s later of the raider %s, of the gunship %s" % (q, a))
    q = [c[0] for c in build_queue]
    builds = [c for c in q if c < 0]
    r.judge("raw_build", bool(builds), q[:1] == [RAW_BUILD] and q[1:2] == builds[:1],
            "build order %.0f elmos away: constructor queue 1.5 s later %s" % (
                dist(point(*OWN["con"][1:]), point(*BUILD_SPOT)), fmt(build_queue)))

    def records(role):
        return [q for _, q in r.queues.get(made.get(role), []) if q]

    def guards(role, factory):
        return any(c[0] == GUARD and c[2][:1] == [ids[factory]] for q in records(role) for c in q)

    def seen_queues(role):
        out = []
        for q in records(role):
            if fmt(q) not in out:
                out.append(fmt(q))
        return out[:4]

    def finished(role):
        u = b.units.get(made.get(role))
        return bool(u) and "build" not in u

    first = records("builder")[:1]
    drive = [c[2] for c in first[0][:1] if c[0] == RAW_MOVE] if first else []
    # beside a factory that faces south: east or west of it, level with its centre
    beside = bool(drive) and abs(drive[0][0] - OWN["factory"][1]) > 60 and abs(drive[0][2] - OWN["factory"][2]) < 40
    r.judge("factory_guard_ground", finished("builder"),
            beside and [c[0] for c in first[0][:2]] == [RAW_MOVE, GUARD] and guards("builder", "factory"),
            "constructor from a factory with auto assist: first drive beside the factory %s, queues %s (factory %d at "
            "%s)" % (beside, seen_queues("builder"), ids["factory"], OWN["factory"][1:]))
    first = records("lander")[:1]
    r.judge("factory_guard_air", finished("lander"),
            bool(first) and first[0][0][0] == GUARD and guards("lander", "plant_land")
            and not any(c[0] == RAW_MOVE for q in records("lander") for c in q),
            "air constructor from a plant with auto assist: queues %s (plant %d)" % (
                seen_queues("lander"), ids["plant_land"]))
    ordered_moves = any(c[0] in (MOVE, RAW_MOVE) and abs(c[2][0] - 3300) < 50
                        for q in records("ordered") for c in q if c[2])
    r.judge("factory_guard_scope", finished("raider") and finished("ordered") and "ordered_at" in made
            and ordered_moves,
            guards("builder", "factory") and not guards("raider", "factory") and not guards("ordered", "factory"),
            "same factory: constructor guards it %s, raider (no assist ability) %s, constructor with a player order "
            "given while it was built %s; their queues %s / %s" % (
                guards("builder", "factory"), guards("raider", "factory"), guards("ordered", "factory"),
                seen_queues("raider"), seen_queues("ordered")))
    aims = {s["target"] for s in r.history.get(made.get("raider"), [])}
    r.judge("factory_target", finished("raider"), str(r.targets["factory_enemy"]) in aims,
            "factory has set target %d: set targets seen on the new raider %s" % (
                r.targets["factory_enemy"], sorted(aims)))
    r.judge("bait", auto["solar0"] and auto["radar1r"], not auto["solar1"] and not auto["radar2"] and manual,
            "cheap targets in range under automatic fire, damaged: solar collector at level 0 %s, at level 1 %s; radar "
            "at level 1 %s, at level 2 %s; radar after an attack order of the level 2 unit %s" % (
                auto["solar0"], auto["solar1"], auto["radar1r"], auto["radar2"], manual))

    def shots(key):
        return sorted({s["weapon"] for s in r.history.get(ids[key], [])}, key=float)

    # a mobile enemy in line of sight within the holding sniper's range (700) would be a fair target
    sniper = point(*OWN["sniper_dots"][1:])
    near = sorted(i for i, spots in r.in_sight.items() if any(dist(point(*at), sniper) < 800 for at in spots))
    aims = {k: {int(s["aim"]) for s in r.history.get(ids[k], [])} - {0} for k in ("sniper_sight", "sniper_dots")}
    fired, held = shots("sniper_sight"), shots("sniper_dots")
    r.judge("dont_fire_radar", not near and r.targets["dot"] in r.on_radar and len(fired) > 1
            and r.targets["dot_sight"] in aims["sniper_sight"],
            len(held) == 1 and not aims["sniper_dots"],
            "mobile radar contacts %d and %d in range, mobile enemies seen near the holding sniper %s: the sniper that "
            "fires at radar aims at %s, weapon reload frames %s; the one that does not aims at %s, reload frames %s" % (
                r.targets["dot_sight"], r.targets["dot"], near, sorted(aims["sniper_sight"]), fired[:6],
                sorted(aims["sniper_dots"]), held[:6]))
    follower = r.history.get(ids["follower"], [])
    flew = [s for s in follower if s["jumping"] != "0"]
    land = r.away("follower", LANDING)
    # without a spread the unit lands on the point itself
    r.judge("jump_spread", bool(flew) and jumper_gap > 60, 0.5 < land < 60,
            "second unit jumps to the same point %.1f s after the first one (which left, %.0f away): lands %.1f elmos "
            "from the point; samples in the air %d" % ((jump_frame - first_jump) / 30, jumper_gap, land, len(flew)))
    states = {role: {s["autoland"] for s in r.history.get(made.get(role), [])[-5:]} for role in ("lander", "flier")}
    r.judge("air_parents", finished("lander") and finished("flier"),
            states["lander"] == {"true"} and states["flier"] == {"false"},
            "land when idle of new aircraft: from the plant set to land %s, from the plant set to fly %s" % (
                sorted(states["lander"]), sorted(states["flier"])))
    spot = re.search(r"ZKGB mexspot x=(\d+) z=(\d+)", infolog(r.infolog))
    mex = [rows for i, rows in r.history.items() if r.defs.get(i) == "staticmex"]
    if spot and mex:
        at = float(mex[0][-1]["x"]), float(mex[0][-1]["z"])
        off = math.hypot(at[0] - int(spot.group(1)), at[1] - int(spot.group(2)))
        r.judge("mex_snap", True, off < 4 and mex[0][-1]["income"] not in ("nil", "0"),
                "extractor created %d elmos beside the metal spot %s: stands %.0f from it, published income %s" % (
                    MEX_OFFSET, spot.groups(), off, mex[0][-1]["income"]))
    else:
        r.result("mex_snap", "untestable", "spot %s, extractor seen %d" % (spot and spot.groups(), len(mex)))
    prize = b.units.get(r.targets["prize"], {})
    capturer_shots = shots("capturer")
    r.judge("capture", len(capturer_shots) > 1, prize.get("visibility") == "own",
            "enemy building in range of the capture unit (weapon fired %s): now %s, team %s, hp %s" % (
                len(capturer_shots) > 1, prize.get("visibility"), prize.get("team"), prize.get("hp")))
    on, off = r.state("covered", "cloaked"), r.state("uncovered", "cloaked")
    r.judge("cloak_shield", r.unit("covered") is not None and r.unit("uncovered") is not None
            and r.state("jammer_off", "active") == "false", on == "true" and off == "false",
            "unit 160 elmos from an active area cloaker cloaked %s, from a switched off one %s (before the tested "
            "orders %s)" % (on, off, shield_before))
    queued = [fmt(q) for _, q in r.queues.get(ids["bomber"], []) if any(c[0] == REARM for c in q)]
    rows = r.history.get(ids["bomber"], [])
    ammo = [s["noammo"] for s in rows]
    pad = OWN["airpad"][1:]
    # closest to the airpad while out of ammo or rearming
    closest = min((math.hypot(float(s["x"]) - pad[0], float(s["z"]) - pad[1]) for s in rows if s["noammo"] != "0"),
               default=None)
    dropped = r.hp.get("bombed")
    r.judge("bomber_rearm", dropped is not None and dropped < 1,
            bool(queued) and closest is not None and closest < 100 and ammo[-1] == "0",
            "after its attack (target hp %s): rearm order in the queue %s, ammo states seen %s, closest to the airpad "
            "while not armed %s" % (dropped, queued[:1],
                                    [v for i, v in enumerate(ammo) if i == 0 or v != ammo[i - 1]],
                                    closest and round(closest)))


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--port", type=int, default=47800)
    p.add_argument("--infolog", required=True)
    p.add_argument("--without-gadgets", action="store_true")
    a = p.parse_args()
    broken, r = [], None
    try:
        with socket.socket() as srv:
            srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            srv.bind(("127.0.0.1", a.port))
            srv.listen(1)
            srv.settimeout(90)
            b = Bridge(srv)
        r = Gadgets(b, a.infolog, True)
        scenario(r, a.without_gadgets)
        broken = list(b.violations)
        refused = [s for s in r.status if s != "accepted"]
        if refused:
            broken.append("command not accepted: %s" % refused)
    except (AssertionError, OSError) as e:
        broken.append(repr(e))
    results = r.results if r else {}
    counts = {v: sum(x == v for x in results.values()) for v in ("works", "no effect", "untestable")}
    print("SUMMARY functions=%d works=%d no_effect=%d untestable=%d commands_sent=%d" % (
        len(results), counts["works"], counts["no effect"], counts["untestable"], len(r.status) if r else 0))
    for text in broken:
        print("BROKEN", text)
    complete = set(results) == set(RESULTS) and not broken
    if a.without_gadgets:
        return 0 if complete and all(results[k] == "no effect" for k in COUNTERS["--without-gadgets"]) else 1
    return 0 if complete and counts["works"] == len(RESULTS) else 1


if __name__ == "__main__":
    sys.exit(main())
