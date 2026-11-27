#!/usr/bin/env python3
"""Counterpart for tests/couple_run.py behaviour: do commands sent over the bridge change what Zero-K does?
Plays the client on 127.0.0.1, sends commands through bridge protocol v6 and judges the effect on units
spawned by tests/zkg_behaviourprobe.lua. Most functions compare two units (or two moments) that differ only in
the command; move_state_roam and fire_state_return check the engine state read back plus the behaviour.
One line per function: RESULT <function>: works | no effect | untestable - <measurement>.
Afterwards every state button of some own units is set to every value, forwards and backwards, and read back
from the engine (one line each: STATES <unit> <action>: ... ok | WRONG).
Exit 0 only if every function works, every state value arrives and no message violates the protocol.

--no-commands: negative control. The tested commands are not sent; exit 0 only if no function is judged
"works" (a function that still "works" is not measuring the command).

  python3 -B tests/behaviour_check.py --infolog <engine infolog.txt> [--port 47800] [--no-commands]"""
import argparse, json, os, re, socket, sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from e2e_driver import Bridge, dist

FPS = 30
FUNCTIONS = 10
FIRE_STATE, MOVE_STATE, REPEAT, IDLEMODE = 45, 50, 115, 145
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

def scene_lua():
    def block(units):
        return "".join('    { "%s", %d, %d },\n' % u for u in units.values())
    return "return {\n  own = {\n%s  },\n  targets = {\n%s  },\n}\n" % (block(OWN), block(TARGETS))

def point(x, z):
    return [x, 0, z]

class Run:
    def __init__(self, b, infolog, send):
        self.b, self.infolog, self.send = b, infolog, send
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
            for key, points in LOOPS.items():
                u = self.unit(key)
                if u:
                    seen = self.moved_to.setdefault(key, [])
                    for i, (x, z) in enumerate(points):
                        if dist(u["pos"], point(x, z)) < 60 and (not seen or seen[-1] != i):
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

    def command(self, kind, key, **fields):
        if not self.send or key not in self.ids:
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
        r.command("move", key, target=point(*first))
        r.command("move", key, target=point(*second), queue=True)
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
            r.result("repeat", "no effect" if not c else "untestable", "repeat-off baseline not A then B; " + detail)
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
    complete = len(results) == FUNCTIONS and not broken
    if a.no_commands:
        return 0 if complete and not counts["works"] else 1
    return 0 if complete and counts["works"] == len(results) else 1

if __name__ == "__main__":
    sys.exit(main())
