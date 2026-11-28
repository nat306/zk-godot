#!/usr/bin/env python3
"""Counterpart for tests/couple_run.py units (ZKG-153): unit behaviour of Zero-K on the real engine, driven with
bridge commands like the client's. Units are spawned by tests/zkg_behaviourprobe.lua (against NullAI), which also
reports their command queues, hit points, set target and retreat wish.
One line per behaviour: RESULT <name>: works | no effect | untestable - <measurement>.

Three counter runs show that the results measure something. Each result except the known gaps belongs to one of
them (COUNTERS) and must be "no effect" there: the situation to judge arose and the effect did not. "untestable"
does not count. The other results of a counter run are not judged.
  --no-commands (COMMAND_RESULTS): the orders that prepare a situation are sent, the command or flag under test is
      not. retreat_off: the unit gets the retreat wish instead. retreat_done: the caretaker at the zone gets a wait,
      so that nothing repairs.
  --no-zone (ZONE_RESULTS): everything is sent except the retreat zone.
  --without-widgets (WIDGET_RESULTS): everything is sent, but the probe switches off the Zero-K widgets in WIDGETS.

  python3 -B tests/units_check.py --infolog <engine infolog.txt> [--port 47800]
      [--no-commands | --no-zone | --without-widgets]"""
import argparse, os, re, socket, sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from behaviour_check import FIRE_STATE, FPS, Run, point
from e2e_driver import Bridge, dist

ATTACK, GUARD, WAIT, MOVE, PATROL, REPAIR = 20, 25, 5, 10, 15, 40
RETREAT_ZONE, RETREAT, RAW_MOVE = 10001, 34223, 31109
HOLD_FIRE, RETURN_FIRE, FIRE_AT_WILL = 0, 1, 2
HAVEN, HAVEN_RADIUS = (1200, 3300), 160
RALLY = (3800, 3700)
FORM, LOOSE = (4600, 2900), (5500, 3100)  # goals of the two groups of two

OWN = {
    "wait": ("shieldraid", 3600, 500), "wait_control": ("shieldraid", 3600, 900),
    "guard": ("shieldraid", 2400, 1700), "ward": ("shieldraid", 2400, 1950), "guard_control": ("shieldraid", 2400, 1450),
    "keep": ("shieldraid", 1100, 600), "keep_ctrl": ("shieldraid", 1100, 1000),
    # constructors: Guard Remove acts on mobile builders only
    "drop_guard": ("cloakcon", 3300, 1300), "drop_patrol": ("cloakcon", 3300, 1650),
    "keep_move_queue": ("cloakcon", 3300, 2000),
    "victim": ("shieldraid", 2200, 2800), "victim_off": ("shieldraid", 2900, 2500),
    "interrupt": ("shieldraid", 2200, 3600), "cancel": ("shieldraid", 2900, 3600),
    "shoot_victim": ("shieldraid", 2350, 2800), "shoot_victim_off": ("shieldraid", 3050, 2500),
    "shoot_interrupt": ("shieldraid", 2350, 3600), "shoot_cancel": ("shieldraid", 3050, 3600),
    "healer": ("staticcon", 1000, 3500),
    "builder": ("cloakcon", 3500, 3000),
    "nano": ("staticcon", 4600, 3300), "nano_stop": ("staticcon", 5400, 3300),
    "bomber_fight": ("bomberprec", 600, 2100), "bomber_user": ("bomberprec", 600, 2500),
    "bomber_move": ("bomberprec", 400, 1100),
    "bomber_return": ("bomberprec", 600, 1600),
    "duplicate": ("shieldraid", 4920, 1800),
    "insert": ("shieldraid", 4500, 500),
    "form_a": ("shieldraid", 4300, 2300), "form_b": ("shieldraid", 4500, 2500),
    "loose_a": ("shieldraid", 5300, 2300), "loose_b": ("shieldraid", 5500, 2500),
    "factory": ("factoryshield", 3800, 2900),
}
TARGETS = {"keep": ("factoryshield", 1450, 600), "keep_ctrl": ("factoryshield", 1450, 1000),
           "duplicate": ("factoryshield", 5200, 1800)}
# A weak enemy next to each retreat victim damages it until the "shoot_" unit on the other side kills it.
VICTIMS = ("victim", "victim_off", "interrupt", "cancel")
TARGETS.update({"flea_" + k: ("spiderscout", OWN[k][1] - 90, OWN[k][2]) for k in VICTIMS})
# Zero-K widgets the probe switches off for --without-widgets.
WIDGETS = ("Keep Target", "Guard Remove", "Auto Patrol Nanos", "Smart Bombers", "UnitNoStuckInFactory",
           "NoDuplicateOrders", "CommandInsert")
# The results each counter run must judge "no effect".
WIDGET_RESULTS = {"keep_target_attack", "keep_target_move", "repair_adds_guard", "nano_patrol", "bomber_fire_state",
                  "duplicate_attack", "insert_shortest"}
COMMAND_RESULTS = {"wait", "guard", "keep_target_ctrl", "keep_target_clear", "retreat_off", "retreat_done",
                   "retreat_interrupt", "retreat_cancel", "insert_front", "ctrl_move", "nano_stop",
                   "bomber_user_state", "guard_remove", "patrol_remove"}
ZONE_RESULTS = {"retreat_zone", "retreat_move"}
COUNTERS = {"--no-commands": COMMAND_RESULTS, "--no-zone": ZONE_RESULTS, "--without-widgets": WIDGET_RESULTS}
# Known gap, expected "no effect". factory_exit: the unit leaves the factory with the rally order alone, no 100 elmo
# move and stop of UnitNoStuckInFactory is seen in its queue (cause open).
GAPS = {"factory_exit"}
RESULTS = ("wait", "guard", "keep_target_attack", "keep_target_ctrl", "keep_target_move", "keep_target_clear",
           "guard_remove", "patrol_remove", "retreat_zone", "retreat_move", "retreat_off", "retreat_done",
           "retreat_interrupt", "retreat_cancel", "duplicate_attack", "insert_front", "insert_shortest",
           "ctrl_move", "nano_patrol", "nano_stop", "bomber_fire_state", "bomber_user_state", "repair_adds_guard",
           "factory_exit")


def scene_lua(widgets_off=False):
    def block(units):
        return "".join('    { "%s", %d, %d },\n' % u for u in units)
    off = "".join('"%s", ' % w for w in WIDGETS) if widgets_off else ""
    return ("return {\n  queues = true,\n  disable = { %s},\n  own = {\n%s  },\n  targets = {\n%s  },\n"
            "  marks = {\n%s  },\n}\n") % (
        off, block(OWN.values()), block(TARGETS.values()),
        "".join("    { %d, %d },\n" % m for m in (HAVEN, RALLY, FORM, LOOSE)))


class Units(Run):
    def __init__(self, b, infolog, send, zone=True):
        super().__init__(b, infolog, send, loops={})
        self.zone = zone  # False: no retreat zone is placed
        self.queues = {}  # unit id -> [(frame, [(command, options, [params])])]
        self.defs = {}  # unit id -> unit type name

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
                self.defs[int(s["id"])] = s["def"]
                self.history.setdefault(int(s["id"]), []).append(s)
            elif "ZKGB q " in line:
                m = re.search(r"ZKGB q frame=(\d+) id=(\d+) q=(\S*)", line)
                if not m:
                    continue
                commands = []
                for part in filter(None, m.group(3).split(";")):
                    cid, options, params = part.split(":")
                    commands.append((int(cid), int(options), [float(p) for p in params.split(",") if p]))
                self.queues.setdefault(int(m.group(2)), []).append((int(m.group(1)), commands))
            elif "ZKGB ground " in line:
                s = dict(re.findall(r"(\w+)=(\S+)", line.split("ZKGB ground ", 1)[1]))
                self.ground[int(s["x"]), int(s["z"])] = int(s["y"])
            elif "ZKGB " in line and ("spawn" in line or "disabled" in line):
                print(line[line.index("ZKGB"):], flush=True)

    def queue(self, key):
        """Current command queue of the unit (up to six commands)."""
        rows = self.queues.get(self.ids.get(key, key))
        return rows[-1][1] if rows else []

    def ids_in_queue(self, key):
        return [c[0] for c in self.queue(key)]

    def xz(self, key):
        u = self.b.units.get(self.ids.get(key, key))
        return (u["pos"][0], u["pos"][2]) if u else None

    def away(self, key, spot):
        u = self.b.units.get(self.ids.get(key, key))
        return dist(u["pos"], point(*spot)) if u else float("inf")

    def number(self, key, field):
        value = self.state(key, field)
        return None if value in (None, "nil") else float(value)

    def group(self, kind, keys, setup=False, **fields):
        """One command for several units, like for a selection."""
        if not (self.send or setup):
            return
        reply = self.b.command(kind, [self.ids[k] for k in keys], **fields)
        self.status.append(reply.get("text") or reply.get("code"))
        print("sent %s %s %s -> %s" % (keys, kind, fields, reply), flush=True)

    def order(self, key, cid, params, setup=False, **flags):
        self.command("cmd", key, setup=setup, cmd=cid, params=params, **flags)

    def judge(self, name, premise, ok, detail):
        """premise False: the situation to judge never arose."""
        self.result(name, "untestable" if not premise else "works" if ok else "no effect", detail)


def fmt(queue):
    return [(c, o, [round(p) for p in params]) for c, o, params in queue]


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
    r.advance(4)  # Zero-K applies its default unit states, caretakers get their patrol
    ids = r.ids

    def target(spot):
        return [spot[0], r.ground.get(spot, 100), spot[1]]

    retreat99 = r.option("victim", RETREAT, "99")
    if retreat99 is None:
        raise AssertionError("retreat button or label missing")
    for key in ("bomber_fight", "bomber_user", "bomber_move") + VICTIMS + tuple("shoot_" + k for k in VICTIMS):
        r.order(key, FIRE_STATE, [HOLD_FIRE], setup=True)
    r.order("bomber_return", FIRE_STATE, [RETURN_FIRE], setup=True)
    # Retreat zone (a command of the widget "Havens") and the retreat wish of three victims.
    if r.zone:
        r.order("healer", RETREAT_ZONE, target(HAVEN), setup=True)
    for key in ("victim", "interrupt", "cancel"):
        r.order(key, RETREAT, [retreat99], setup=True)
    if not r.send:  # counter run: the unit without retreat gets it (retreat_off), nothing heals (retreat_done)
        r.order("victim_off", RETREAT, [retreat99], setup=True)
        r.order("healer", WAIT, [], setup=True)
    with open(os.path.join(os.path.dirname(r.infolog), "zkg_targets.flag"), "w"):
        pass
    if not b.wait(lambda: all(r.find(s, "enemy", 120) is not None for s in TARGETS.values()), 15):
        raise AssertionError("targets not seen: %s of %s, enemies %s" % (
            [k for k, s in TARGETS.items() if r.find(s, "enemy", 120) is None], sorted(TARGETS),
            [(u["defid"], [round(v) for v in u["pos"]]) for u in b.of("enemy") + b.of("radar")]))
    r.targets = {k: r.find(s, "enemy", 120) for k, s in TARGETS.items()}
    print("targets: %s" % r.targets, flush=True)
    nano_start = r.ids_in_queue("nano"), r.ids_in_queue("nano_stop")
    for _ in range(16):  # until every victim is damaged
        r.advance(0.25)
        if all((r.number(k, "hp") or 1) < 0.99 for k in VICTIMS):
            break
    shot = {k: r.number(k, "hp") for k in VICTIMS}
    for key in VICTIMS:
        r.order("shoot_" + key, ATTACK, [r.targets["flea_" + key]], setup=True)

    # --- first orders
    r.command("move", "wait", setup=True, target=point(4800, 500))
    r.command("move", "wait_control", setup=True, target=point(4800, 900))
    r.order("guard", GUARD, [ids["ward"]])
    r.command("move", "ward", setup=True, target=point(3000, 1950))
    r.order("keep", ATTACK, [r.targets["keep"]], setup=True)
    # counter run: the same attack without Ctrl
    r.order("keep_ctrl", ATTACK, [r.targets["keep_ctrl"]], setup=True, **({"ctrl": True} if r.send else {}))
    r.order("drop_guard", GUARD, [ids["ward"]], setup=True)
    r.command("patrol", "drop_patrol", setup=True, target=point(3700, 1650))
    r.command("move", "keep_move_queue", setup=True, target=point(4900, 2000))
    r.command("stop", "nano_stop")
    fire_before = {k: r.number(k, "firestate") for k in ("bomber_fight", "bomber_return")}
    r.command("fight", "bomber_fight", target=point(1900, 2100))
    r.command("fight", "bomber_return", target=point(1900, 1600))
    r.command("fight", "bomber_user", setup=True, target=point(1900, 2500))
    r.command("move", "bomber_move", setup=True, target=point(2500, 1100))
    r.command("attack", "duplicate", setup=True, target_unit=r.targets["duplicate"], right=True)
    r.command("move", "insert", setup=True, target=point(5300, 500))
    r.command("move", "insert", setup=True, target=point(5700, 1100), queue=True)
    # counter run: the same group move without Ctrl
    r.group("cmd", ("form_a", "form_b"), setup=True, cmd=RAW_MOVE, params=target(FORM),
            **({"ctrl": True} if r.send else {}))
    r.group("cmd", ("loose_a", "loose_b"), setup=True, cmd=RAW_MOVE, params=target(LOOSE))
    # factory with a rally point; the constructor order follows once something is being built
    r.order("factory", MOVE, target(RALLY), setup=True)
    before = {u["id"] for u in b.of("own")}
    r.command("factory", "factory", setup=True, count=1, **{"def": "shieldraid"})
    r.advance(1)

    def newcomers():
        return [u["id"] for u in b.of("own") if u["id"] not in before]

    repair = []
    # --- 2 s after the first orders
    state = {k: r.number(k, "firestate") for k in ("bomber_fight", "bomber_user", "bomber_move", "bomber_return")}
    bomber_queues = {k: r.ids_in_queue(k) for k in state}
    r.order("bomber_user", FIRE_STATE, [1])
    r.order("wait", WAIT, [])
    kept_attack = (r.number("keep", "target"), r.number("keep_ctrl", "target"))
    ctrl_queue = r.ids_in_queue("keep_ctrl")
    # ZK "Guard Remove": the queued orders report a Shift press; counter run: the same orders without it
    before_drop = {k: r.ids_in_queue(k) for k in ("drop_guard", "drop_patrol")}
    press = {"shift_press": True} if r.send else {}
    r.command("cmd", "drop_guard", setup=True, cmd=MOVE, params=target(RALLY)[:1] + [100, 1300], queue=True, **press)
    r.command("move", "drop_patrol", setup=True, target=point(3700, 1350), queue=True, **press)
    r.order("keep_move_queue", MOVE, [4900, 100, 2300], setup=True, queue=True, **press)
    attack_head = r.queue("duplicate")[:1], r.number("duplicate", "tag")
    r.command("attack", "duplicate", target_unit=r.targets["duplicate"], right=True)
    # third point of "insert" lies between the two queued ones
    r.order("insert", MOVE, [5500, 100, 780], queue=True, meta=True)
    r.advance(1.5)
    after_repeat = r.queue("duplicate")[:1], r.number("duplicate", "tag")
    r.command("attack", "duplicate", target_unit=r.targets["duplicate"])
    inserted = r.queue("insert")
    r.advance(1.5)
    after_plain = r.number("duplicate", "tag")
    # --- 5 s
    wait_at = r.xz("wait")
    r.command("move", "keep", setup=True, target=point(1100, 850))
    r.order("insert", MOVE, [4600, 100, 800], meta=True)
    guards = {k: r.ids_in_queue(k) for k in ("drop_guard", "drop_patrol", "keep_move_queue")}
    retreating = {k: (r.ids_in_queue(k), r.number(k, "retreat")) for k in ("victim", "interrupt", "cancel")}
    r.advance(1.5)
    front = r.queue("insert")
    kept_move = (r.ids_in_queue("keep"), r.number("keep", "target"))
    bombers_during = {k: r.number(k, "firestate") for k in ("bomber_fight", "bomber_user")}
    r.command("stop", "keep")
    cancel_from = r.xz("cancel")
    r.order("cancel", RETREAT, [0])
    r.command("move", "interrupt", target=point(2200, 2300))
    for key in ("bomber_fight", "bomber_user", "bomber_return"):
        r.command("stop", key, setup=True)
    r.advance(1.5)
    wait_after = r.xz("wait")
    kept_clear = r.number("keep", "target")
    cancel_queue, cancel_wish = r.ids_in_queue("cancel"), r.number("cancel", "retreat")
    r.order("wait", WAIT, [])
    stopped_queue = r.ids_in_queue("nano_stop")
    r.advance(3)
    stopped_queue_later = r.ids_in_queue("nano_stop")
    bombers_after = {k: r.number(k, "firestate") for k in state}
    # another order that ends by itself: the caretaker becomes idle again and resumes
    r.order("nano_stop", REPAIR, [ids["nano"]], setup=True)

    r.advance(9)
    nano_resumed = r.ids_in_queue("nano_stop")

    # --- a constructor right clicks a unit that is still being built
    built = newcomers()
    if built:
        r.ids["built"] = built[0]
    before = {u["id"] for u in b.of("own")}
    r.command("factory", "factory", setup=True, count=1, **{"def": "shieldfelon"})
    if b.wait(lambda: any("build" in b.units[i] for i in newcomers()), 20):
        r.ids["second"] = next(i for i in newcomers() if "build" in b.units[i])
        r.command("repair", "builder", target_unit=r.ids["second"], right=True)
        r.advance(1.5)
        repair = r.queue("builder")
    r.advance(25)

    # --- verdicts
    moved = dist(point(*wait_at), point(*wait_after)) if wait_at and wait_after else None
    control = r.away("wait_control", (4800, 900))
    r.judge("wait", control < 150, moved is not None and moved < 15 and r.away("wait", (4800, 500)) < 150,
            "wait 2 s into a 1200 elmo move: moved %s elmos in the 3 s while waiting, after the second wait it ends "
            "%.0f from the goal; control without wait ends %.0f from its goal" % (
                moved and round(moved), r.away("wait", (4800, 500)), control))
    ward = r.xz("ward")
    g, c = (r.away("guard", ward), r.away("guard_control", ward)) if ward else (None, None)
    r.judge("guard", ward and ward[0] > 2850, g is not None and g < 250 and c > 400,
            "ward moved to %s; guarding unit ends %s elmos from it, unordered control %s" % (
                ward, g and round(g), c and round(c)))
    r.judge("keep_target_attack", "keep" in r.targets, kept_attack[0] == r.targets["keep"],
            "set target after an attack order %s (enemy %d)" % (kept_attack[0], r.targets["keep"]))
    r.judge("keep_target_ctrl", kept_attack[0] == r.targets["keep"] and ATTACK in ctrl_queue,
            kept_attack[1] != r.targets["keep_ctrl"],
            "set target after attack %s, after the same order with Ctrl %s (its queue %s)" % (*kept_attack, ctrl_queue))
    r.judge("keep_target_move", True, kept_move[1] == r.targets["keep"] and ATTACK not in kept_move[0],
            "after a move order replaced the attack: queue %s, set target %s" % kept_move)
    r.judge("keep_target_clear", kept_move[1] == r.targets["keep"], kept_clear != r.targets["keep"],
            "stop without Shift: set target before %s, after %s" % (kept_move[1], kept_clear))
    keeps = MOVE in guards["keep_move_queue"] or RAW_MOVE in guards["keep_move_queue"]
    for name, key, cid in (("guard_remove", "drop_guard", GUARD), ("patrol_remove", "drop_patrol", PATROL)):
        q = guards[key]
        r.judge(name, cid in before_drop[key] and keeps and len(guards["keep_move_queue"]) >= 2,
                bool(q) and cid not in q and (MOVE in q or RAW_MOVE in q),
                "queued move behind %s: queue before %s, after %s; control queued move behind a move: %s" % (
                    cid, before_drop[key], q, guards["keep_move_queue"]))
    hurt = all(v is not None and v < 0.99 for v in shot.values())
    r.judge("retreat_zone", hurt, "victim" in r.ids and WAIT in retreating["victim"][0],
            "zone placed at %s, hp after 1 s of fire %s; victim queue %s, wish %s" % (HAVEN, shot, *retreating["victim"]))
    off_far = r.away("victim_off", HAVEN)
    off_moved = r.away("victim_off", OWN["victim_off"][1:])
    zone = r.away("victim", HAVEN)
    r.judge("retreat_move", hurt and off_far > 1000, zone < HAVEN_RADIUS + 40,
            "victim with retreat 99%% ends %.0f elmos from the zone centre (radius %d); damaged control with retreat off "
            "is still %.0f away" % (zone, HAVEN_RADIUS, off_far))
    r.judge("retreat_off", hurt and zone < HAVEN_RADIUS + 40,
            off_far > 1000 and off_moved < 250 and r.number("victim_off", "retreat") in (None, 0),
            "retreat off, damaged (hp %s): no retreat wish, %.0f elmos from its start, %.0f from the zone" % (
                shot["victim_off"], off_moved, off_far))
    hp, q = r.number("victim", "hp"), r.ids_in_queue("victim")
    r.judge("retreat_done", WAIT in retreating["victim"][0] and zone < HAVEN_RADIUS + 40, hp == 1 and WAIT not in q,
            "retreating unit at the zone next to a caretaker: hp %s, queue %s" % (hp, q))
    goal = point(2200, 2300)
    at = min((dist(point(float(s["x"]), float(s["z"])), goal) for s in r.history.get(ids["interrupt"], [])),
             default=float("inf"))
    r.judge("retreat_interrupt", WAIT in retreating["interrupt"][0], at < 100,
            "move order without Shift during the retreat (queue before %s): came within %.0f elmos of the ordered goal, "
            "ends %.0f from the zone" % (retreating["interrupt"][0], at, r.away("interrupt", HAVEN)))
    r.judge("retreat_cancel", WAIT in retreating["cancel"][0], cancel_wish == 0 and not cancel_queue,
            "retreat set to off at %s: queue before %s; 1.5 s later queue %s, retreat wish %s (the unit still drives on "
            "to the old goal, ends %.0f from the zone)" % (
                cancel_from, retreating["cancel"][0], cancel_queue, cancel_wish, r.away("cancel", HAVEN)))
    r.judge("duplicate_attack", attack_head[1] is not None and bool(attack_head[0]),
            after_repeat[1] == attack_head[1] and after_plain != after_repeat[1],
            "command tag of the attack %s, after the same right click again %s, after the same order without the right "
            "click mark %s" % (attack_head[1], after_repeat[1], after_plain))
    xs = [round(c[2][0]) for c in inserted if len(c[2]) >= 3]
    r.judge("insert_shortest", len(xs) >= 2, xs[:3] == [5300, 5500, 5700],
            "queue x of 5300 and 5700, then Meta+Shift 5500: %s" % xs)
    xs = [round(c[2][0]) for c in front if len(c[2]) >= 3]
    r.judge("insert_front", len(xs) >= 2, xs[0] == 4600 and 5700 in xs, "after a Meta order to x=4600: queue x %s" % xs)
    pos = [r.xz(k) for k in ("form_a", "form_b", "loose_a", "loose_b")]
    if all(pos):
        loose = dist(point(*pos[2]), point(*pos[3]))
    r.judge("nano_patrol", True, PATROL in nano_start[0], "queue of idle caretakers shortly after spawn %s" % (nano_start,))
    r.judge("nano_stop", PATROL in nano_start[1],
            not stopped_queue and not stopped_queue_later and PATROL in nano_resumed,
            "after stop: queue %s, 3 s later %s, after a repair order that ends: %s" % (
                stopped_queue, stopped_queue_later, nano_resumed))
    old = {"bomber_fight": HOLD_FIRE, "bomber_return": RETURN_FIRE}
    r.judge("bomber_fire_state", fire_before == old and state["bomber_move"] == HOLD_FIRE
            and bombers_after["bomber_move"] == HOLD_FIRE,
            all(state[k] == FIRE_AT_WILL and bombers_after[k] == v for k, v in old.items()),
            "fire state before the fight order %s, while fighting %s, after stop %s; control with a move order "
            "%s / %s; queues %s" % (fire_before, {k: state[k] for k in old}, {k: bombers_after[k] for k in old},
                                    state["bomber_move"], bombers_after["bomber_move"], bomber_queues))
    r.judge("bomber_user_state", state["bomber_user"] == FIRE_AT_WILL,
            bombers_during["bomber_user"] == 1 and bombers_after["bomber_user"] == 1,
            "return fire chosen during the fight order: %s, after stop %s" % (
                bombers_during["bomber_user"], bombers_after["bomber_user"]))
    qids = [c[0] for c in repair]
    r.judge("repair_adds_guard", "second" in r.ids and bool(qids),
            qids[:2] == [REPAIR, GUARD] and repair[1][2][:1] == [r.ids["factory"]],
            "right click repair on a unit in the factory: constructor queue %s (factory %d)" % (
                fmt(repair), r.ids["factory"]))
    records = [q for _, q in r.queues.get(r.ids.get("built"), []) if q]
    if records:
        first = records[0]
        factory = OWN["factory"][1:]
        run = dist(point(*factory), point(first[0][2][0], first[0][2][2])) if len(first[0][2]) >= 3 else None
        r.judge("factory_exit", True, first[0][0] == RAW_MOVE and run is not None and run < 250
                and [c[0] for c in first[1:2]] == [0],
                "first queue of the new unit %s, its first goal %s elmos from the factory (rally point 800)" % (
                    fmt(first), run and round(run)))
    else:
        r.result("factory_exit", "untestable", "no new unit with orders seen")
    if all(pos):
        gap = dist(point(*pos[0]), point(*pos[1]))
        # centre of the pair (4400, 2400): the offsets to it are kept at the goal
        kept = r.away("form_a", (FORM[0] - 100, FORM[1] - 100)) < 90 and r.away("form_b", (FORM[0] + 100, FORM[1] + 100)) < 90
        r.judge("ctrl_move", loose < 150, kept and gap > 200,
                "two units 283 apart moved to one point: with Ctrl they end %.0f apart, without %.0f" % (gap, loose))
    else:
        r.result("ctrl_move", "untestable", "unit missing")


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--port", type=int, default=47800)
    p.add_argument("--infolog", required=True)
    g = p.add_mutually_exclusive_group()
    g.add_argument("--no-commands", action="store_true")
    g.add_argument("--no-zone", action="store_true")
    g.add_argument("--without-widgets", action="store_true")
    a = p.parse_args()
    broken, r = [], None
    try:
        with socket.socket() as srv:
            srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            srv.bind(("127.0.0.1", a.port))
            srv.listen(1)
            srv.settimeout(90)
            b = Bridge(srv)
        r = Units(b, a.infolog, not a.no_commands, not a.no_zone)
        scenario(r)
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
    counter = ("--no-commands" if a.no_commands else "--no-zone" if a.no_zone
               else "--without-widgets" if a.without_widgets else None)
    if counter:
        return 0 if complete and all(results[k] == "no effect" for k in COUNTERS[counter]) else 1
    good = {k for k, v in results.items() if v == "works"}
    return 0 if complete and good == set(results) - GAPS and all(results[g] == "no effect" for g in GAPS) else 1

if __name__ == "__main__":
    sys.exit(main())
