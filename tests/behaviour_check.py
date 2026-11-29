#!/usr/bin/env python3
"""Counterpart for tests/couple_run.py behaviour: do commands sent over the bridge change what Zero-K does?
Plays the client on 127.0.0.1, sends commands through bridge protocol v8 and judges the effect on units
spawned by tests/zkg_behaviourprobe.lua. Most functions compare two units (or two moments) that differ only in
the command; move_state_roam and fire_state_return check the engine state read back plus the behaviour.
One line per function: RESULT <function>: works | no effect | untestable - <measurement>.
Two scenes, one per run (--scene): "basic" has the ten state and movement functions, "orders" has stop (running
move, running attack), patrol, the gunship strafe switch and jump (in range, out of range, while reloading).
"basic" only: afterwards every state button of some own units is set to every value, forwards and backwards, and read back
from the engine (one line each: STATES <unit> <action>: ... ok | WRONG).
Exit 0 only if every function works, every state value arrives and no message violates the protocol.

--no-commands: negative control. The tested commands are not sent. In "orders" the surrounding orders (the moves
and attacks that stop breaks off, the attacks of the gunships, the moves of the comparison units, the first jump of
the reload test and the jump of its comparison unit) are still sent, only the tested command (stop, patrol, strafe
switch, jump, second jump) is left out; exit 0 only if every function is judged "no effect" ("untestable" does not
count). In "basic" exit 0 only if no function is judged "works" and every function in CONTROLLED is "no effect".

  python3 -B tests/behaviour_check.py --infolog <engine infolog.txt> [--scene basic|orders] [--port 47800]
      [--no-commands]"""
import argparse, json, os, re, socket, sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from e2e_driver import Bridge, dist

FPS = 30
FIRE_STATE, MOVE_STATE, REPEAT, IDLEMODE = 45, 50, 115, 145
JUMP, AIR_STRAFE = 38521, 39381  # Zero-K custom commands
WANT_ONOFF, WANT_CLOAK = 35667, 37382  # Zero-K replacements for CMD.ONOFF and CMD.CLOAK
CYCLE_UNITS = ("fire_free", "cloak_control", "air_control", "radar")

# key: (unit type, x, z). Red Comet, 6144 x 4096; cells are far enough apart that they do not influence
# each other. Own units exist first; targets appear after the state commands were sent.
OWN = {
    "move": ("shieldraid", 3700, 900), "move_control": ("shieldraid", 3700, 500),
    "path_move": ("shieldraid", 4300, 1700), "path_fight": ("shieldraid", 4300, 2800),
    "fire_hold": ("shieldraid", 2000, 1800), "fire_free": ("shieldraid", 2000, 2600),
    "fire_return": ("shieldraid", 1200, 1500),
    "stay": ("shieldraid", 3100, 1700), "maneuver": ("shieldraid", 3100, 2350), "roam": ("shieldraid", 3100, 3000),
    "repeat_on": ("shieldraid", 1700, 3500), "repeat_off": ("shieldraid", 2600, 3500),
    "cloak_toggle": ("cloakcon", 4300, 3600), "cloak_control": ("cloakcon", 4700, 3600),
    "air_toggle": ("gunshipraid", 5300, 3400), "air_control": ("gunshipraid", 5700, 3400),
    "radar": ("staticradar", 600, 500),
}
TARGETS = {
    "path_move": ("factoryshield", 4750, 1890), "path_fight": ("factoryshield", 4750, 2990),
    "fire_hold": ("energypylon", 2180, 1800), "fire_free": ("energypylon", 1820, 2600),
    "fire_return": ("energypylon", 1380, 1500),
    # 340: outside weapon range, inside what "maneuver" engages; 450: only "roam" engages
    "stay": ("factoryshield", 3440, 1700), "maneuver": ("factoryshield", 3440, 2350),
    "roam": ("factoryshield", 3550, 3000),
    # inside the radar tower's radar (2100), outside its sight (800) and everybody else's sight
    "contact": ("shieldraid", 2100, 500),
}
GOALS = {"move": (4300, 900), "path_move": (5300, 1700), "path_fight": (5300, 2800)}
LOOPS = {"repeat_on": ((2000, 3500), (2000, 3800)), "repeat_off": ((2900, 3500), (2900, 3800))}

# Scene "orders", a run of its own, so nothing of the scene above is nearby.
ORDERS_OWN = {
    "stop_move": ("shieldraid", 3000, 700), "stop_move_control": ("shieldraid", 3000, 1100),
    "stop_attack": ("shieldraid", 1500, 1900), "stop_attack_control": ("shieldraid", 1500, 2700),
    "patrol": ("shieldraid", 2600, 1900), "patrol_control": ("shieldraid", 2600, 2700),
    "strafe_a": ("gunshipraid", 1200, 3600), "strafe_b": ("gunshipraid", 2900, 3650),
    "jump": ("jumpraid", 3500, 2000), "jump_walk": ("jumpraid", 3500, 2400),
    "jump_far": ("jumpraid", 3500, 2900), "jump_far_walk": ("jumpraid", 3500, 3300),
    "jump_fresh": ("jumpraid", 4200, 2100), "jump_twice": ("jumpraid", 4200, 2500),
}
ORDERS_TARGETS = {
    "stop_attack": ("factoryshield", 1750, 1900), "stop_attack_control": ("factoryshield", 1750, 2700),
    "strafe_a": ("factoryshield", 1450, 3600), "strafe_b": ("factoryshield", 3150, 3650),
}
ORDERS_GOALS = {"stop_move": (4300, 700), "stop_move_control": (4300, 1100)}
PATROLS = {"patrol": ((2600, 1900), (3100, 1900)), "patrol_control": ((2600, 2700), (3100, 2700))}
# Jump targets (unit definition jumpraid: jump_range 400, jump_reload 10 s); "jump_again" is the second order of
# "jump_twice" (a repeat of the previous point would be dropped by the gadget).
JUMPS = {"jump": (3800, 2000), "jump_walk": (3800, 2400), "jump_far": (4500, 2900), "jump_far_walk": (4500, 3300),
         "jump_fresh": (4500, 2100), "jump_twice": (4500, 2500), "jump_again": (4250, 2450)}
JUMP_RANGE, JUMP_RELOAD = 400, 10 * FPS
STRAFE_OFF_MAX, STRAFE_ON_MIN = 25, 60  # elmos flown per second while attacking
SCENES = {"basic": (OWN, TARGETS, {}), "orders": (ORDERS_OWN, ORDERS_TARGETS, JUMPS)}
FUNCTIONS = {"basic": 10, "orders": 7}
# Functions of "basic" that tests/test_engine_behaviour.py counts as proven.
CONTROLLED = {"repeat", "fire_state_hold", "fire_state_return", "move_state_hold", "move_state_roam"}

# Scene "targets" (tests/couple_run.py targets, client/targets_couple_test.gd): the commands with a target.
TARGETS_OWN = (
    ("gunshiptrans", 1900, 900), ("shieldraid", 2100, 900), ("shieldraid", 2100, 1000),
    ("striderdante", 900, 1800), ("striderdante", 900, 2400),
    ("bomberassault", 900, 3200), ("bomberassault", 900, 3500),
    ("cloakcon", 4500, 800), ("athena", 4500, 1400), ("cloakcon", 4500, 3000),
)
# Units the probe destroys at once: their wrecks are what reclaim and resurrect areas work on.
TARGETS_WRECKS = (("shieldraid", 4750, 780), ("shieldraid", 4800, 850), ("shieldraid", 4730, 880),
                  ("shieldraid", 4750, 1380), ("shieldraid", 4810, 1460))
TARGETS_ENEMY = (("energypylon", 1350, 2400), ("energypylon", 1500, 3500))
TARGETS_JUMPERS = ("jumpraid", 10, 3000, 2000)  # unit, count, wanted area; the probe picks the spot

# Constructors of client/gestures_couple_test.gd (couple_run.py gestures), positions as in its MARKS.
GESTURES_OWN = [("cloakcon", 4300, 2300), ("cloakcon", 4500, 2500), ("cloakcon", 2400, 1950),
                ("cloakcon", 3300, 1300), ("cloakcon", 3300, 1650), ("cloakcon", 1500, 3000)]

FERRY_OWN = [("gunshiptrans", 3000, 2200), ("turretimpulse", 3400, 2700)]

def scene_lua(name="basic"):
    def block(units):
        return "".join('    { "%s", %d, %d },\n' % u for u in units)
    if name == "targets":
        return ('return {\n  report = true,\n  own = {\n%s  },\n  targets = {\n%s  },\n  marks = {},\n'
                '  wrecks = {\n%s  },\n  group = { def = "%s", count = %d, x = %d, z = %d },\n}\n') % (
            (block(TARGETS_OWN), block(TARGETS_ENEMY), block(TARGETS_WRECKS)) + TARGETS_JUMPERS)
    if name == "gestures":
        # queue_limit: the whole queue of a dragged patrol path
        return "return {\n  queues = true,\n  queue_limit = 64,\n  own = {\n%s  },\n  targets = {},\n  marks = {},\n}\n" % (
            block(GESTURES_OWN))
    if name == "ferry":  # positions as UNITS in client/ferry_couple_test.gd
        return "return {\n  queues = true,\n  own = {\n%s  },\n  targets = {},\n  marks = {},\n}\n" % (
            block(FERRY_OWN))
    own, targets, marks = SCENES[name]
    spots = "".join("    { %d, %d },\n" % m for m in marks.values())
    return "return {\n  own = {\n%s  },\n  targets = {\n%s  },\n  marks = {\n%s  },\n}\n" % (
        block(own.values()), block(targets.values()), spots)

def point(x, z):
    return [x, 0, z]

class Run:
    def __init__(self, b, infolog, send, loops=LOOPS, reach=60):
        self.b, self.infolog, self.send = b, infolog, send
        self.loops, self.reach = loops, reach  # waypoint pairs watched, and how close counts as reached
        self.history = {}  # unit id -> every ZKGB state line of the probe, oldest first
        self.ground = {}  # (x, z) -> ground height of a mark of the scene
        self.ids, self.targets, self.results, self.status = {}, {}, {}, []
        self.states = {}  # unit id -> last ZKGB state line of the probe
        self.offset = 0
        self.moved_to = {}  # key -> list of waypoint indices reached, in order
        self.hp = {}  # target key -> lowest hp a snapshot showed (radar contacts carry none)
        self.starts = {}  # key -> position before the first movement
        self.moved_max, self.approach_max = {}, {}  # key -> farthest from start / closest approach to its target
        self.wrong = []  # state buttons of which a value did not arrive

    def result(self, name, verdict, detail):
        self.results[name] = verdict
        print("RESULT %s: %s - %s" % (name, verdict, detail), flush=True)

    def probe(self):
        with open(self.infolog, "rb") as f:
            f.seek(self.offset)
            chunk = f.read()
        end = chunk.rfind(b"\n") + 1
        self.offset += end
        for line in chunk[:end].decode(errors="replace").splitlines():
            if "ZKGB s " in line:
                s = dict(re.findall(r"(\w+)=(\S+)", line.split("ZKGB s ", 1)[1]))
                self.states[int(s["id"])] = s
                self.history.setdefault(int(s["id"]), []).append(s)
            elif "ZKGB ground " in line:
                s = dict(re.findall(r"(\w+)=(\S+)", line.split("ZKGB ground ", 1)[1]))
                self.ground[int(s["x"]), int(s["z"])] = int(s["y"])
            elif "ZKGB spawn" in line:
                print(line[line.index("ZKGB"):], flush=True)

    def state(self, key, field):
        return self.states.get(self.ids.get(key), {}).get(field)

    def unit(self, key):
        return self.b.units.get(self.ids.get(key))

    def advance(self, seconds):
        """Lets the game run for so many game seconds and records which loop waypoints were reached."""
        goal = self.b.frame + int(seconds * FPS)

        def step(m):
            if m["msg"] != "snapshot":
                return False
            self.note_hp()
            self.note_movement()
            for key, points in self.loops.items():
                u = self.unit(key)
                if u:
                    seen = self.moved_to.setdefault(key, [])
                    for i, (x, z) in enumerate(points):
                        if dist(u["pos"], point(x, z)) < self.reach and (not seen or seen[-1] != i):
                            seen.append(i)
            return m["frame"] >= goal

        if not self.b.until(step, seconds * 3 + 15):
            raise AssertionError("game stalled before frame %d" % goal)
        self.probe()

    def note_hp(self):
        for key, i in self.targets.items():
            u = self.b.units.get(i)
            if u and "hp" in u:
                self.hp[key] = min(u["hp"], self.hp.get(key, 1))

    def note_movement(self):
        for key, start in self.starts.items():
            u = self.unit(key)
            if not u:
                continue
            self.moved_max[key] = max(self.moved_max.get(key, 0), dist(u["pos"], start))
            if key in TARGETS:
                goal = point(*TARGETS[key][1:])
                gain = dist(start, goal) - dist(u["pos"], goal)
                self.approach_max[key] = max(self.approach_max.get(key, 0), gain)

    def find(self, spec, visibility, radius):
        near = [(dist(u["pos"], point(spec[1], spec[2])), u["id"]) for u in self.b.of(visibility)
                if u["defid"] in (spec[0], "")]
        return min(near)[1] if near and min(near)[0] < radius else None

    def command(self, kind, key, setup=False, **fields):
        """Sends a command; with --no-commands only the setup orders around the tested commands are sent."""
        if not (self.send or setup) or key not in self.ids:
            return
        r = self.b.command(kind, [self.ids[key]], **fields)
        self.status.append(r.get("text") or r.get("code"))
        print("sent %s %s %s -> %s" % (key, kind, json.dumps(fields), json.dumps(r)), flush=True)

    def set_state(self, key, cid, value):
        self.command("cmd", key, cmd=cid, params=[value])

    def option(self, key, cid, label):
        """Value of a state button by its label, as the engine describes it for this unit."""
        if key not in self.ids:
            return None
        self.b.select([self.ids[key]])
        d = self.b.desc(cid)
        print("command_descs %s %d: %s" % (key, cid, json.dumps(d)), flush=True)
        return next((i for i, s in enumerate(d.get("states", [])) if label in s.strip().lower()), None)

    def missing(self, own=(), targets=()):
        lost = ["own " + k for k in own if not self.unit(k)] + ["target " + k for k in targets if k not in self.hp]
        return ", ".join(lost)

def scenario(r):
    b = r.b
    if not b.until(lambda m: m["msg"] == "game" and m["phase"] == "running", 90):
        raise AssertionError("game did not start")

    def all_own():
        r.ids = {k: i for k, i in ((k, r.find(s, "own", 90)) for k, s in OWN.items()) if i is not None}
        return len(r.ids) == len(OWN)

    if not b.wait(all_own, 40):
        print("missing own units: %s" % sorted(set(OWN) - set(r.ids)), flush=True)
    r.advance(4)  # Zero-K applies its default unit states on creation
    print("own units: %s" % json.dumps(r.ids), flush=True)

    # State commands first, targets afterwards: no unit sees a target with its default state.
    hold = r.option("fire_hold", FIRE_STATE, "hold")
    free = r.option("fire_free", FIRE_STATE, "at will")
    back = r.option("fire_return", FIRE_STATE, "return")
    stay = r.option("stay", MOVE_STATE, "hold")
    roam = r.option("roam", MOVE_STATE, "roam")
    on = r.option("repeat_on", REPEAT, "on")
    off = r.option("repeat_off", REPEAT, "off")
    land = r.option("air_toggle", IDLEMODE, "land")
    fly = r.option("air_toggle", IDLEMODE, "fly")
    uncloak = r.option("cloak_toggle", WANT_CLOAK, "decloaked")
    radar_off = r.option("radar", WANT_ONOFF, "off")
    values = dict(hold=hold, free=free, back=back, stay=stay, roam=roam, on=on, off=off, land=land, fly=fly,
                  uncloak=uncloak, radar_off=radar_off)
    print("state values from command_descs: %s" % json.dumps(values), flush=True)
    if None in values.values():
        raise AssertionError("state button or label missing")
    cloak, radar_on = 1 - uncloak, 1 - radar_off
    r.set_state("fire_hold", FIRE_STATE, hold)
    r.set_state("fire_free", FIRE_STATE, free)
    r.set_state("fire_return", FIRE_STATE, back)
    r.set_state("stay", MOVE_STATE, stay)
    r.set_state("roam", MOVE_STATE, roam)
    r.set_state("repeat_on", REPEAT, on)
    r.set_state("repeat_off", REPEAT, off)
    r.advance(1)
    initial_cloak = (r.state("cloak_toggle", "cloaked"), r.state("cloak_control", "cloaked"))
    starts = r.starts = {k: r.unit(k)["pos"] for k in r.ids if r.unit(k)}

    with open(os.path.join(os.path.dirname(r.infolog), "zkg_targets.flag"), "w"):
        pass

    def all_targets():
        for k, s in TARGETS.items():
            if k not in r.targets:
                found = r.find(s, "radar", 300) if k == "contact" else r.find(s, "enemy", 90)
                if found is not None:
                    r.targets[k] = found
        return len(r.targets) == len(TARGETS)

    if not b.wait(all_targets, 10):
        print("targets not seen: %s" % sorted(set(TARGETS) - set(r.targets)), flush=True)
    print("targets: %s" % json.dumps(r.targets), flush=True)

    for key in ("move", "path_move"):
        r.command("move", key, target=point(*GOALS[key]))
    r.command("fight", "path_fight", target=point(*GOALS["path_fight"]))
    for key, (first, second) in LOOPS.items():
        r.command("move", key, setup=True, target=point(*first))
        r.command("move", key, setup=True, target=point(*second), queue=True)
    r.advance(3)

    contact = r.targets.get("contact")
    seen_on = contact in b.units
    active_on = r.state("radar", "active")
    r.set_state("cloak_toggle", WANT_CLOAK, uncloak)
    r.set_state("air_toggle", IDLEMODE, land)
    r.set_state("air_control", IDLEMODE, fly)
    r.set_state("radar", WANT_ONOFF, radar_off)
    r.advance(10)
    off_cloak = (r.state("cloak_toggle", "cloaked"), r.state("cloak_control", "cloaked"))
    landed = (r.state("air_toggle", "alt"), r.state("air_control", "alt"))
    seen_off = contact in b.units
    active_off = r.state("radar", "active")
    r.advance(2)  # path units have had time to arrive (1000 elmos at speed 93)

    moved = {k: dist(r.unit(k)["pos"], starts[k]) for k in starts if r.unit(k)}
    lost = r.missing(("move", "move_control"))
    if lost:
        r.result("move", "untestable", "missing " + lost)
    else:
        left = dist(r.unit("move")["pos"], point(*GOALS["move"]))
        still = moved["move_control"]
        detail = "move ordered: %.0f elmos from goal after moving %.0f; control without order moved %.0f" % (
            left, moved["move"], still)
        if still > 30:
            r.result("move", "untestable", "control unit moved on its own; " + detail)
        else:
            r.result("move", "works" if left < 80 else "no effect", detail)

    lost = r.missing(("path_move", "path_fight"), ("path_move", "path_fight"))
    if lost:
        r.result("fight", "untestable", "missing " + lost)
    else:
        passed = dist(r.unit("path_move")["pos"], point(*GOALS["path_move"]))
        fought = dist(r.unit("path_fight")["pos"], point(*GOALS["path_fight"]))
        hp = r.hp["path_fight"]
        detail = ("same path past an enemy factory: move ends %.0f elmos from goal, fight ends %.0f from goal; "
                  "enemy hp next to fight unit %.2f, next to move unit %.2f" % (
                      passed, fought, hp, r.hp["path_move"]))
        if passed >= 100:
            r.result("fight", "untestable", "plain move did not arrive; " + detail)
        else:
            r.result("fight", "works" if fought > 300 and hp < 1 else "no effect", detail)

    lost = r.missing(("stay", "maneuver"), ("stay", "maneuver"))
    if lost:
        r.result("move_state_hold", "untestable", "missing " + lost)
    else:
        held, engaged = r.moved_max.get("stay", 0), r.approach_max.get("maneuver", 0)
        detail = ("idle raider, enemy factory 340 elmos away: ordered to hold position it moved at most %.0f, the "
                  "untouched control (maneuver) got %.0f towards the enemy; engine movestate %s / %s" % (
                      held, engaged, r.state("stay", "movestate"), r.state("maneuver", "movestate")))
        if engaged <= 30:
            r.result("move_state_hold", "untestable", "control did not engage; " + detail)
        else:
            r.result("move_state_hold", "works" if held < 20 else "no effect", detail)

    lost = r.missing(("roam",), ("roam",))
    if lost:
        r.result("move_state_roam", "untestable", "missing " + lost)
    else:
        got = r.state("roam", "movestate")
        gain = r.approach_max.get("roam", 0)
        detail = ("idle raider ordered to roam (%d), enemy factory 450 elmos away: got %.0f towards the enemy; "
                  "engine movestate %s" % (roam, gain, got))
        r.result("move_state_roam", "works" if got == str(roam) and gain > 100 else "no effect", detail)

    lost = r.missing(("fire_hold", "fire_free"), ("fire_hold", "fire_free"))
    if lost:
        r.result("fire_state_hold", "untestable", "missing " + lost)
    else:
        held, shot = r.hp["fire_hold"], r.hp["fire_free"]
        shots = {k: sum(e.get("unit") == r.ids[k] and e["k"] == "muzzle" for _, e in b.events)
                 for k in ("fire_hold", "fire_free")}
        detail = ("enemy pylon 180 elmos away (lowest hp seen): hold fire -> hp %.2f, %d muzzle events; fire at will -> hp %.2f, "
                  "%d muzzle events" % (held, shots["fire_hold"], shot, shots["fire_free"]))
        if shot >= 1:
            r.result("fire_state_hold", "untestable", "fire-at-will unit did not damage its target; " + detail)
        else:
            r.result("fire_state_hold", "works" if held >= 1 and not shots["fire_hold"] else "no effect", detail)

    lost = r.missing(("fire_return",), ("fire_return",))
    if lost:
        r.result("fire_state_return", "untestable", "missing " + lost)
    else:
        got, hp = r.state("fire_return", "firestate"), r.hp["fire_return"]
        detail = ("raider ordered to return fire (%d), unarmed enemy pylon 180 elmos away: lowest hp seen %.2f; "
                  "engine firestate %s" % (back, hp, got))
        r.result("fire_state_return", "works" if got == str(back) and hp >= 1 else "no effect", detail)

    # Second phase of the toggles.
    r.set_state("cloak_toggle", WANT_CLOAK, cloak)
    r.set_state("air_toggle", IDLEMODE, fly)
    r.set_state("radar", WANT_ONOFF, radar_on)
    r.advance(8)

    lost = r.missing(("repeat_on", "repeat_off"))
    if lost:
        r.result("repeat", "untestable", "missing " + lost)
    else:
        a, c = r.moved_to.get("repeat_on", []), r.moved_to.get("repeat_off", [])
        end = dist(r.unit("repeat_off")["pos"], point(*LOOPS["repeat_off"][1]))
        detail = ("two queued moves A(0), B(1): waypoints reached with repeat on %s, with repeat off %s "
                  "(ends %.0f elmos from B); engine repeat %s / %s" % (
                      a, c, end, r.state("repeat_on", "repeat"), r.state("repeat_off", "repeat")))
        if c != [0, 1] or end >= 80:
            r.result("repeat", "untestable", "repeat-off baseline not A then B; " + detail)
        else:
            r.result("repeat", "works" if a[:4] == [0, 1, 0, 1] else "no effect", detail)

    again = (r.state("cloak_toggle", "cloaked"), r.state("cloak_control", "cloaked"))
    detail = "cloaked (toggled, control) at start %s, after decloak wish %s, after cloak wish %s" % (
        initial_cloak, off_cloak, again)
    if initial_cloak != ("true", "true"):
        r.result("cloak", "untestable", "units not cloaked at start; " + detail)
    else:
        ok = off_cloak == ("false", "true") and again == ("true", "true")
        r.result("cloak", "works" if ok else "no effect", detail)

    risen = (r.state("air_toggle", "alt"), r.state("air_control", "alt"))
    detail = ("idle gunship height above ground (toggled, control) after land/fly %s, after switching the first "
              "to fly %s" % (landed, risen))
    if None in landed + risen:
        r.result("fly_land", "untestable", "no engine state; " + detail)
    else:
        ok = int(landed[0]) < 20 and int(landed[1]) > 60 and int(risen[0]) > 60
        r.result("fly_land", "works" if ok else "no effect", detail)

    seen_again = contact in b.units
    active_again = r.state("radar", "active")
    detail = ("enemy 1500 elmos from the radar tower, nobody else near: radar contact on=%s off=%s on again=%s; "
              "tower active %s / %s / %s" % (seen_on, seen_off, seen_again, active_on, active_off, active_again))
    if not seen_on:
        r.result("on_off", "untestable", "no radar contact with the tower switched on; " + detail)
    else:
        ok = not seen_off and seen_again and (active_off, active_again) == ("false", "true")
        r.result("on_off", "works" if ok else "no effect", detail)

def orders(r):
    """Scene "orders": stop, patrol, strafe switch, jump. Times are game frames."""
    b = r.b
    if not b.until(lambda m: m["msg"] == "game" and m["phase"] == "running", 90):
        raise AssertionError("game did not start")

    def all_own():
        r.ids = {k: i for k, i in ((k, r.find(s, "own", 90)) for k, s in ORDERS_OWN.items()) if i is not None}
        return len(r.ids) == len(ORDERS_OWN)

    if not b.wait(all_own, 40):
        raise AssertionError("missing own units: %s" % sorted(set(ORDERS_OWN) - set(r.ids)))
    r.advance(4)
    print("own units: %s" % json.dumps(r.ids), flush=True)
    hold = r.option("stop_attack", FIRE_STATE, "hold")
    strafe_off = r.option("strafe_a", AIR_STRAFE, "off")
    strafe_on = r.option("strafe_a", AIR_STRAFE, "on")
    b.select([r.ids["jump"]])
    print("command_descs jump %d: %s" % (JUMP, json.dumps(b.desc(JUMP))), flush=True)
    if None in (hold, strafe_off, strafe_on) or not b.desc(JUMP):
        raise AssertionError("button or label missing")
    # Hold fire: after a stop the raider must not start to shoot by itself; an attack order still shoots.
    for key in ("stop_attack", "stop_attack_control"):
        r.command("cmd", key, setup=True, cmd=FIRE_STATE, params=[hold])
    r.advance(1)
    with open(os.path.join(os.path.dirname(r.infolog), "zkg_targets.flag"), "w"):
        pass

    def all_targets():
        for k, s in ORDERS_TARGETS.items():
            if k not in r.targets:
                found = r.find(s, "enemy", 90)
                if found is not None:
                    r.targets[k] = found
        return len(r.targets) == len(ORDERS_TARGETS)

    if not b.wait(all_targets, 10):
        raise AssertionError("targets not seen: %s" % sorted(set(ORDERS_TARGETS) - set(r.targets)))
    print("targets: %s" % json.dumps(r.targets), flush=True)

    def ground(name):
        x, z = JUMPS[name]
        if (x, z) not in r.ground:
            raise AssertionError("no ground height for %s" % name)
        return [x, r.ground[x, z], z]

    def jump(key, name, setup=False):
        r.command("cmd", key, setup=setup, cmd=JUMP, params=ground(name))

    r.advance(0.5)
    r.moved_to.clear()
    start = b.frame
    for key, goal in ORDERS_GOALS.items():
        r.command("move", key, setup=True, target=point(*goal))
    for key in ORDERS_TARGETS:
        r.command("attack", key, setup=True, target_unit=r.targets[key])
    r.command("patrol", "patrol", target=point(*PATROLS["patrol"][1]))
    r.command("move", "patrol_control", setup=True, target=point(*PATROLS["patrol_control"][1]))
    r.command("cmd", "strafe_a", cmd=AIR_STRAFE, params=[strafe_off])
    for key in ("jump", "jump_far"):
        jump(key, key)
    jump("jump_twice", "jump_twice", setup=True)  # first jump of the unit that tests the reload
    for key in ("jump_walk", "jump_far_walk"):
        r.command("move", key, setup=True, target=point(*JUMPS[key]))
    r.advance(3)
    stop_move = b.frame
    r.command("stop", "stop_move")
    r.advance(2)
    again = b.frame
    jump("jump_twice", "jump_again")
    jump("jump_fresh", "jump_fresh", setup=True)
    r.advance(3)
    stop_attack = b.frame
    r.command("stop", "stop_attack")
    r.advance(8)
    swap = b.frame

    def engine_values():
        """AIR_STRAFE value the engine describes for each gunship, None if the unit is gone."""
        values = []
        for k in ("strafe_a", "strafe_b"):
            there = r.unit(k) and r.option(k, AIR_STRAFE, "off") is not None
            values.append(b.desc(AIR_STRAFE).get("value") if there else None)
        return values

    strafe_values = engine_values()
    r.command("cmd", "strafe_a", cmd=AIR_STRAFE, params=[strafe_on])
    r.command("cmd", "strafe_b", cmd=AIR_STRAFE, params=[strafe_off])
    r.advance(13)
    end = b.frame
    swapped_values = engine_values()
    print("frames: start %d, stop move %d, second jump %d, stop attack %d, strafe swap %d, end %d" % (
        start, stop_move, again, stop_attack, swap, end), flush=True)

    def samples(key, first, last):
        return [(int(s["frame"]), point(int(s["x"]), int(s["z"])), s) for s in r.history.get(r.ids[key], [])
                if first <= int(s["frame"]) <= last]

    def drift(rows):
        return max((dist(p, rows[0][1]) for _, p, _ in rows), default=0)

    def path(rows):
        return sum(dist(a[1], c[1]) for a, c in zip(rows, rows[1:]))

    def shots(key, first, last):
        return sum(e.get("unit") == r.ids[key] and e["k"] == "muzzle" and first <= f <= last for f, e in b.events)

    def left(key, goal):
        return dist(r.unit(key)["pos"], point(*goal))

    lost = r.missing(("stop_move", "stop_move_control"))
    if lost:
        r.result("stop_move", "untestable", "missing " + lost)
    else:
        before = drift(samples("stop_move", start, stop_move))
        after = drift(samples("stop_move", stop_move + FPS, end))
        rest, control = left("stop_move", ORDERS_GOALS["stop_move"]), left(
            "stop_move_control", ORDERS_GOALS["stop_move_control"])
        detail = ("both ordered to move 1300 elmos; stop after 3 s: moved %.0f before it, at most %.0f from 1 s after "
                  "it, ends %.0f from goal; control without stop ends %.0f from goal" % (before, after, rest, control))
        if before < 100 or control >= 80:
            r.result("stop_move", "untestable", "no running move or control did not arrive; " + detail)
        else:
            r.result("stop_move", "works" if after < 20 and rest > 300 else "no effect", detail)

    lost = r.missing(("stop_attack", "stop_attack_control"), ())
    if lost:
        r.result("stop_attack", "untestable", "missing " + lost)
    else:
        keys = ("stop_attack", "stop_attack_control")
        before = [shots(k, start, stop_attack) for k in keys]
        after = [shots(k, stop_attack + FPS, end) for k in keys]
        moved = drift(samples("stop_attack", stop_attack + FPS, end))
        detail = ("both on hold fire and ordered to attack an enemy factory; muzzle events (stopped, control) before "
                  "the stop %s, from 1 s after it for %.0f s %s; stopped unit moved at most %.0f after it" % (
                      before, (end - stop_attack - FPS) / FPS, after, moved))
        if not all(before) or not after[1]:
            r.result("stop_attack", "untestable", "no running attack or control stopped shooting; " + detail)
        else:
            r.result("stop_attack", "works" if not after[0] and moved < 20 else "no effect", detail)

    lost = r.missing(("patrol", "patrol_control"))
    if lost:
        r.result("patrol", "untestable", "missing " + lost)
    else:
        a, c = r.moved_to.get("patrol", []), r.moved_to.get("patrol_control", [])
        rest = left("patrol_control", PATROLS["patrol_control"][1])
        detail = ("start A(0), target B(1) 500 elmos apart, %.0f s: points reached with one patrol order %s, with one "
                  "move order %s (ends %.0f from B)" % ((end - start) / FPS, a, c, rest))
        if c != [0, 1] or rest >= 80:
            r.result("patrol", "untestable", "move control not A then B; " + detail)
        else:
            r.result("patrol", "works" if a[:4] == [0, 1, 0, 1] else "no effect", detail)

    lost = r.missing(("strafe_a", "strafe_b"))
    if lost:
        r.result("air_strafe", "untestable", "missing " + lost)
    else:
        # Windows start some seconds after the orders: approach and braking are over.
        windows = ((start + 6 * FPS, swap), (swap + 3 * FPS, end))
        flown, spread, fired = [], [], []
        for first, last in windows:
            rows = [samples(k, first, last) for k in ("strafe_a", "strafe_b")]
            flown.append([path(x) / ((last - first) / FPS) for x in rows])
            spread.append([drift(x) for x in rows])
            fired.append([shots(k, first, last) for k in ("strafe_a", "strafe_b")])
        detail = ("two gunships attack one factory each; elmos flown per second (a, b): a switched off / b untouched "
                  "[%.0f, %.0f], after switching a on / b off [%.0f, %.0f]; farthest from window start [%.0f, %.0f] / "
                  "[%.0f, %.0f]; muzzle events %s / %s; engine state values %s / %s (off=%d)" % (
                      *flown[0], *flown[1], *spread[0], *spread[1], fired[0], fired[1], strafe_values, swapped_values,
                      strafe_off))
        if not all(fired[0] + fired[1]):
            r.result("air_strafe", "untestable", "a gunship did not attack in a window; " + detail)
        else:
            off, on = (flown[0][0], flown[1][1]), (flown[0][1], flown[1][0])
            ok = max(off) < STRAFE_OFF_MAX and min(on) > STRAFE_ON_MIN
            r.result("air_strafe", "works" if ok else "no effect", detail)

    def flight(key, first, last):
        """Takeoff and landing frame (None if not), peak height, last row on the ground before takeoff."""
        takeoff = landing = ground_row = None
        peak = 0
        for frame, pos, s in samples(key, first, last):
            airborne = s["jumping"] == "1"
            if takeoff is None:
                if airborne:
                    takeoff = frame
                else:
                    ground_row = (frame, pos, s)
            elif landing is None and not airborne:
                landing = frame
            if takeoff is not None and landing is None:
                peak = max(peak, int(s["alt"]))
        return takeoff, landing, peak, ground_row

    def height(key):
        return max((int(s["alt"]) for _, _, s in samples(key, start, end)), default=0)

    def at(key, frame):
        return next(((p, s) for f, p, s in samples(key, frame, end)), (None, None))

    first = flight("jump", start, again) if r.unit("jump") else (None, None, 0, None)
    lost = r.missing(("jump", "jump_walk"))
    if lost:
        r.result("jump", "untestable", "missing " + lost)
    else:
        takeoff, landing, peak, _ = first
        land = dist(at("jump", landing)[0], point(*JUMPS["jump"])) if landing else None
        walked, high = left("jump_walk", JUMPS["jump_walk"]), height("jump_walk")
        detail = ("jumpraid, target 300 elmos away: takeoff %s frames after the order, peak height %d, landing %s "
                  "frames after the order %s elmos from the target; control with a move order to an equal target: "
                  "highest %d, ends %.0f from it" % (
                      takeoff and takeoff - start, peak, landing and landing - start,
                      None if land is None else round(land), high, walked))
        if walked >= 80 or high >= 20:
            r.result("jump", "untestable", "walking control did not arrive on the ground; " + detail)
        else:
            ok = takeoff is not None and peak > 100 and land is not None and land < 60
            r.result("jump", "works" if ok else "no effect", detail)

    lost = r.missing(("jump_far", "jump_far_walk"))
    if lost:
        r.result("jump_out_of_range", "untestable", "missing " + lost)
    else:
        takeoff, landing, peak, ground_row = flight("jump_far", start, end)
        goal = point(*JUMPS["jump_far"])
        origin = point(*ORDERS_OWN["jump_far"][1:])
        walked_first = dist(ground_row[1], origin) if takeoff and ground_row else None
        from_goal = dist(ground_row[1], goal) if takeoff and ground_row else None
        land = dist(at("jump_far", landing)[0], goal) if landing else None
        walked, high = left("jump_far_walk", JUMPS["jump_far_walk"]), height("jump_far_walk")
        detail = ("jumpraid, target 1000 elmos away (jump range %d): walked %s on the ground, took off %s from the "
                  "target (last ground sample), peak height %d, lands %s from the target; control with a move order: "
                  "highest %d, ends %.0f from its target" % (
                      JUMP_RANGE, walked_first and round(walked_first), from_goal and round(from_goal), peak,
                      None if land is None else round(land), high, walked))
        if walked >= 80 or high >= 20:
            r.result("jump_out_of_range", "untestable", "walking control did not arrive on the ground; " + detail)
        else:
            ok = (from_goal is not None and walked_first > 500 and from_goal < JUMP_RANGE + 50 and peak > 100
                  and land is not None and land < 60)
            r.result("jump_out_of_range", "works" if ok else "no effect", detail)

    lost = r.missing(("jump_twice", "jump_fresh"))
    if lost:
        r.result("jump_reload", "untestable", "missing " + lost)
    else:
        landed = flight("jump_twice", start, again)[1]
        fresh = flight("jump_fresh", again, end)[0]
        row = at("jump_twice", again)[1]
        charge = float(row["reload"]) if row and row["reload"] != "nil" else None
        takeoff, landing, peak, _ = flight("jump_twice", again, end)
        waiting = samples("jump_twice", again, (takeoff or end) - 15)
        land = dist(at("jump_twice", landing)[0], point(*JUMPS["jump_again"])) if landing else None
        detail = ("second jump ordered %s frames after the first landing with charge %s: stays on the ground (moved at "
                  "most %.0f, highest %d), takes off %s frames after the first landing (reload %d), peak %d, lands %s "
                  "from the target; control with full charge, ordered at the same moment, takes off after %s frames" % (
                      landed and again - landed, charge, drift(waiting),
                      max((int(s["alt"]) for _, _, s in waiting), default=0), landed and takeoff and takeoff - landed,
                      JUMP_RELOAD, peak, None if land is None else round(land), fresh and fresh - again))
        if landed is None or charge is None or charge >= 1 or fresh is None or fresh - again > 60:
            r.result("jump_reload", "untestable", "no landed first jump, empty charge or fresh control; " + detail)
        else:
            ok = (takeoff is not None and JUMP_RELOAD - 30 <= takeoff - landed <= JUMP_RELOAD + 60
                  and drift(waiting) < 20 and land is not None and land < 60)
            r.result("jump_reload", "works" if ok else "no effect", detail)

def cycle_states(r):
    """Sends every value of every state button of CYCLE_UNITS (absolute, as the client does), first stepping
    forwards, then backwards to the start value, and reads each one back from the engine's command descriptions."""
    def read(key):
        r.b.select([r.ids[key]])
        return {c["id"]: c for c in r.b.desc_all() if "states" in c and not c["disabled"]}

    buttons = {}  # (unit key, command id) -> [description, values sent, values read]
    for key in CYCLE_UNITS:
        found = read(key) if r.unit(key) else {}
        if not found:
            r.wrong.append("no state buttons: " + key)
        for cid, d in found.items():
            buttons[key, cid] = [d, [d["value"]], [d["value"]]]
    longest = max((len(d["states"]) for d, _, _ in buttons.values()), default=0)
    for step in [1] * longest + [-1] * longest:
        for (key, cid), (d, sent, _) in buttons.items():
            sent.append((sent[-1] + step) % len(d["states"]))
            r.set_state(key, cid, sent[-1])
        r.advance(1)
        for key in CYCLE_UNITS:
            found = read(key)
            for (owner, cid), (_, _, got) in buttons.items():
                if owner == key:
                    got.append(found.get(cid, {}).get("value"))
    for (key, cid), (d, sent, got) in buttons.items():
        print("STATES %s %s (%d): sent %s engine %s - %s" % (
            key, d["action"], cid, sent, got, "ok" if sent == got else "WRONG"), flush=True)
        if sent != got:
            r.wrong.append("state %s of %s" % (d["action"], key))

def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--port", type=int, default=47800)
    p.add_argument("--infolog", required=True)
    p.add_argument("--no-commands", action="store_true")
    p.add_argument("--scene", choices=sorted(SCENES), default="basic")
    a = p.parse_args()
    broken = []
    r = None
    try:
        with socket.socket() as srv:
            srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            srv.bind(("127.0.0.1", a.port))
            srv.listen(1)
            srv.settimeout(90)
            b = Bridge(srv)
        if a.scene == "orders":
            r = Run(b, a.infolog, not a.no_commands, PATROLS, 80)
            orders(r)
        else:
            r = Run(b, a.infolog, not a.no_commands)
            scenario(r)
            if r.send:
                cycle_states(r)
        broken = list(b.violations) + r.wrong
        if any(s != "accepted" for s in r.status):
            broken.append("command not accepted: %s" % r.status)
    except (AssertionError, OSError) as e:
        broken.append(repr(e))
    results = r.results if r else {}
    counts = {v: sum(x == v for x in results.values()) for v in ("works", "no effect", "untestable")}
    print("SUMMARY functions=%d works=%d no_effect=%d untestable=%d commands_sent=%d" % (
        len(results), counts["works"], counts["no effect"], counts["untestable"], len(r.status) if r else 0))
    for text in broken:
        print("BROKEN", text)
    complete = len(results) == FUNCTIONS[a.scene] and not broken
    if a.no_commands:
        judged = CONTROLLED if a.scene == "basic" else set(results)
        return 0 if complete and not counts["works"] and all(results.get(k) == "no effect" for k in judged) else 1
    return 0 if complete and counts["works"] == len(results) else 1

if __name__ == "__main__":
    sys.exit(main())
