#!/usr/bin/env python3
"""Mock der Bridge (Vertrag v8, protocol/PROTOCOL.md): verbindet zu 127.0.0.1:PORT, sendet hello,
catalog, mex_spots, game und im Takt Einheitenmeldungen, snapshot, events und command_descs; beantwortet
command, select, pause, say und afk, mit --pregame zuvor die Commanderwahl (commanders, commander), mit --startpos
dazu die Wahl der Startposition (startbox, startpos).
Spieldaten und Spielverhalten sind erfunden und stark vereinfacht (tests/README.md)."""
import argparse, copy, json, math, os, re, select, socket, struct, time

VERSION = 8
SHARE_ACTIONS = ("units", "metal", "energy", "invite", "accept", "kick", "leave")
OWN, ENEMY = 101, 205
MAP = (8192, 8192)
MAX_LINE = 4096
MAX_UNITS = 256        # Einheiten je Befehl
MAX_EVENTS = 256       # Ereignisse je Nachricht
SNAPSHOT_HZ = 10
SIGHT_TICKS = 3        # Sichtgitter: hoechstens jede dritte Meldung (>= 0.25 s)
SIGHT_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
SIGHT_BITS = (("los", 1), ("radar", 2), ("jammer", 4))
BUILD_STEP = 0.05      # Baufortschritt je Takt (Bauplaetze, Fabriken, repair)
FIRE_EVERY = 5         # Takte zwischen zwei Schuessen
DAMAGE = 0.1           # Lebensanteil je Schuss
COMMANDS = ("move", "fight", "patrol", "attack", "stop", "repair", "build", "factory", "cmd")
MAX_PARAMS = 8
CMD_FLAGS = ("queue", "alt", "ctrl", "meta", "right", "more")
RIGHT_TYPES = ("move", "fight", "patrol", "attack", "repair")
UNIT_TARGET_TYPES = ("icon_unit", "icon_unit_or_map", "icon_unit_or_area", "icon_unit_feature_or_area",
                     "icon_unit_or_rectangle")
CMD_REPEAT = 115       # Dauerauftrag; Wert in states, im Katalog des Mocks nicht gefuehrt
MAX_UNIT_ID = 32000    # Parameter darunter bezeichnen in Einheitenbefehlen eine Einheit

# Trainer der Commanderwahl (gamedata/modularcomms/dyncomms_predefined.lua), nach id sortiert.
COMMANDERS = tuple({"id": "dyntrainer_" + c, "name": n, "def": "dyntrainer_%s_base" % c, "chassis": c}
                   for c, n in (("assault", "Guardian"), ("recon", "Recon"), ("strike", "Strike"),
                                ("support", "Engineer")))
DEFAULT_COMMANDER = "dyntrainer_strike"
# Startflaeche (zwei Dreiecke) und empfohlener Punkt des eigenen Teams, wie protocol/examples/startbox.json.
START_BOXES = (((0.0, 0.0), (2048.0, 0.0), (2048.0, 4096.0)), ((0.0, 0.0), (2048.0, 4096.0), (0.0, 4096.0)))
START_POINTS = ((900.0, 3300.0),)
# hello.ally_starts (option --ally-starts): own alliance in the southwest, the opponent in the northeast.
ALLY_STARTS = ({"ally_team": 0, "origin": [900.0, 3300.0], "area": [0.0, 2600.0, 2048.0, 4096.0],
                "start_box": [0.0, 2048.0, 2048.0, 4096.0]},
               # As in Zero-K, a player gets no recommended start of the opponent.
               {"ally_team": 1, "start_box": [4096.0, 0.0, 6144.0, 2048.0]})

def command_desc(cid, name, action, kind, fits, states=None, value=0, hidden=False, tooltip=""):
    return {"id": cid, "name": name, "action": action, "type": kind, "fits": fits, "states": states,
            "value": value, "hidden": hidden, "tooltip": tooltip or name}

# Befehlskatalog: Auswahl aus Zero-K (IDs und Zustandstexte), fits waehlt die Typen.
UNIT_COMMANDS = (
    command_desc(20, "Attack", "attack", "icon_unit_or_map", lambda t: "attack" in t["orders"]),
    command_desc(31109, "Move", "rawmove", "icon_map", lambda t: t["mobile"]),
    command_desc(34223, "Retreat", "retreat", "icon_mode", lambda t: t["mobile"],
                 ["Retreat Off", "Retreat 30%", "Retreat 65%", "Retreat 99%"]),
    command_desc(34220, "Priority", "priority", "icon_mode", lambda t: t["builder"],
                 ["Low Priority", "Normal Priority", "High Priority"], 1),
    command_desc(13921, "Auto Assist", "autoassist", "icon_mode", lambda t: t["factory"], ["Off", "On"]),
)
# Widgeteigene Knoepfe: gelten fuer die ganze Auswahl, nur ein Widget fuehrt sie aus.
WIDGET_COMMANDS = (command_desc(10001, "Retreat Zone", "sethaven", "icon_map", lambda t: True),)
# ZK "Wanted Speed" and the single unload of the engine: accepted through cmd without a button.
CMD_WANTED_SPEED, CMD_UNLOAD_UNIT, CMD_UNLOAD_UNITS = 38825, 81, 80
GROUND = ("move", "fight", "patrol", "build")  # Befehle mit Pflichtfeld target

def line(obj):
    return (json.dumps(obj, separators=(",", ":")) + "\n").encode()

def msg(kind, **fields):
    return {"protocol_version": VERSION, "msg": kind, **fields}

def is_number(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v)

def is_integer(v):
    return is_number(v) and v == int(v)

def inside(polygon, x, z):
    """Punkt im Vieleck (gerade-ungerade)."""
    hit = False
    for (ax, az), (bx, bz) in zip(polygon, polygon[1:] + polygon[:1]):
        if (az > z) != (bz > z) and x < ax + (z - az) / (bz - az) * (bx - ax): hit = not hit
    return hit

def reject_constant(name):
    raise ValueError(name)  # NaN/Infinity sind kein JSON

def unit_type(human, metal, health, footprint, kind, build_options=(), weapons=(), **sensors):
    """kind: mobile, builder (mobiler Bauer), factory, building, extractor; sensors: los, radar, jammer."""
    mobile = kind in ("mobile", "builder")
    builder = kind in ("builder", "factory")
    orders = ["move", "fight", "patrol"] if mobile or kind == "factory" else []
    if weapons: orders.append("attack")
    orders.append("stop")
    if kind == "builder": orders.append("repair")
    out = {"human": human, "metal": metal, "energy": metal, "buildtime": metal, "health": health,
            "footprint": list(footprint), "mobile": mobile, "builder": builder, "factory": kind == "factory",
            "extractor": kind == "extractor", "build_range": 128 if kind == "builder" else 0,
            "build_options": list(build_options), "orders": orders, "weapons": list(weapons),
            "rank": 1 if kind in ("building", "extractor") else 2 if kind in ("builder", "factory") else 3,
            "commander": False, "aircraft": False, "transport": False}
    if sensors: out["sensors"] = sensors
    return out

BUILDINGS = ("staticmex", "energysolar", "factoryshield")
UNIT_TYPES = {
    "dyntrainer_strike_base": unit_type("Strike Trainer", 1200, 4200, (48, 48), "builder", BUILDINGS,
                                        ["commweapon_beamlaser"], los=500),
    "shieldcon": unit_type("Convict", 120, 780, (32, 32), "builder", BUILDINGS, los=375),
    "factoryshield": unit_type("Shieldbot Factory", 600, 4000, (112, 144), "factory",
                               ["shieldcon", "shieldraid", "shieldriot"], los=273),
    "shieldraid": unit_type("Bandit", 75, 360, (32, 32), "mobile", weapons=["shieldraid_laser"], los=560),
    "shieldriot": unit_type("Outlaw", 250, 1400, (32, 32), "mobile", weapons=["shieldriot_blast"], los=400),
    "cloakraid": unit_type("Glaive", 70, 230, (32, 32), "mobile", weapons=["cloakraid_emg"], los=430),
    "staticmex": unit_type("Metal Extractor", 85, 600, (48, 48), "extractor", los=273),
    "energysolar": unit_type("Solar Collector", 70, 500, (80, 80), "building", los=273),
}
UNIT_TYPES["energysolar"]["default_spacing"] = 0  # wie in den Spieldaten; Typen ohne den Wert: Vorgabe 4
UNIT_TYPES["dyntrainer_strike_base"].update(rank=3, commander=True)
WEAPONS = {
    "commweapon_beamlaser": {"type": "BeamLaser", "aoe": 12, "color": [0.2, 0.9, 1.0]},
    "shieldraid_laser": {"type": "LaserCannon", "aoe": 8, "color": [1.0, 0.8, 0.2]},
    "shieldriot_blast": {"type": "Cannon", "aoe": 120, "color": [1.0, 0.5, 0.1]},
    "cloakraid_emg": {"type": "Cannon", "aoe": 8},
}
MENU = {
    "staticmex": {"tab": "economy", "row": 1, "col": 1},
    "energysolar": {"tab": "economy", "row": 1, "col": 2},
    "factoryshield": {"tab": "factory", "row": 1, "col": 1},
    "shieldcon": {"tab": "units_factory", "factory": "factoryshield", "row": 1, "col": 1},
    "shieldraid": {"tab": "units_factory", "factory": "factoryshield", "row": 1, "col": 2},
    "shieldriot": {"tab": "units_factory", "factory": "factoryshield", "row": 1, "col": 3},
}
MEX_SPOTS = [[1024.0, 95.0, 768.0, 2.1], [1888.0, 80.5, 2240.0, 1.8], [4256.0, 80.5, 1856.0, 1.8],
             [5120.0, 95.0, 3328.0, 2.1]]

def unit(uid, defid, vis, x, z, y=30.0, d=0.0, team=None, hp=1.0, **extra):
    if team is None: team = {"own": 0, "ally": 0}.get(vis, 1)
    return {"id": uid, "defid": defid, "team": team, "pos": [float(x), float(y), float(z)], "dir": d,
            "visibility": vis, "hp": hp, **extra}

class Bridge:
    """Zustand und Befehle; Grundszene mit einer eigenen und einer gegnerischen Einheit."""
    MAP = MAP
    NAME = "Mock Map"
    FRAME0 = 0

    def __init__(self, spectator=False):
        self.spectator = spectator
        self.frame, self.ticks, self.phase = self.FRAME0, 0, "running"
        self.winners = None
        self.ids, self.last_seq = set(), 0
        self.orders, self.patrol = {}, {}
        self.known, self.destroyed, self.events = set(), set(), []
        self.economy = {"metal": {"current": 212.5, "storage": 500, "income": 4.2, "expense": 3.1, "pull": 5.0},
                        "energy": {"current": 340.0, "storage": 500, "income": 6.0, "expense": 4.8, "pull": 6.5}}
        self.types = copy.deepcopy(UNIT_TYPES)
        self.units = {u["id"]: u for u in self.scene()}
        self.next_id = 1000
        self.selected, self.states, self.last_descs = None, {}, None  # select; (unit, cmd) -> Wert
        self.groups = {}  # Einheit -> Kontrollgruppe 0..9
        self.chosen, self.sent_commanders, self.later = None, None, None
        self.choose_start, self.start_at, self.sent_startbox = False, None, None
        self.paused, self.sent_paused = False, False
        self.start_info = None  # game.start before the match, None: not reported
        self.ally_starts = None  # hello.ally_starts, None: not reported

    def scene(self):
        return [unit(OWN, "dyntrainer_strike_base", "own", 512, 640),
                unit(ENEMY, "cloakraid", "enemy", 2048, 1900)]

    def y(self, x, z):
        return None  # None: Hoehe der Einheit bleibt

    # ---- Commanderwahl vor Spielbeginn

    def pregame(self, startpos=False):
        """Stand vor Spielbeginn: noch keine Einheiten, die Wahl ist offen. startpos: Die Partie verlangt
        eine Startposition."""
        self.phase, self.frame, self.choose_start = "pregame", 0, startpos
        self.later, self.units = self.units, {}
        for o in COMMANDERS:
            self.types.setdefault(o["def"], unit_type(o["name"] + " Trainer", 1200, 4200, (48, 48), "builder",
                                                      BUILDINGS, los=500))
        return self

    def start(self):
        """Spielbeginn: der eigene Commander ist der gewaehlte, sonst die Vorgabe."""
        self.phase, self.frame = "running", self.FRAME0
        self.units = self.later
        if OWN in self.units and self.units[OWN]["defid"] == "dyntrainer_strike_base":
            self.units[OWN]["defid"] = (self.chosen or DEFAULT_COMMANDER) + "_base"
        if OWN in self.units and self.choose_start:
            x, z = (self.start_at[0], self.start_at[2]) if self.start_at else START_POINTS[0]
            self.units[OWN]["pos"] = [x, self.ground(x, z), z]
        return self.game()

    def window(self):
        return self.later is not None and self.phase == "pregame" and not self.spectator

    def commanders(self):
        if not self.window():
            return msg("commanders", open=False, options=[])
        chosen = {"chosen": self.chosen} if self.chosen else {}
        return msg("commanders", open=True, options=[dict(o) for o in COMMANDERS],
                   default=DEFAULT_COMMANDER, **chosen)

    def commanders_change(self):
        """Wie die Bridge: bei Aenderung; geschlossen nur nach einer gemeldeten offenen Wahl."""
        if not self.window() and self.sent_commanders is None: return []
        now = self.commanders()
        if now == self.sent_commanders: return []
        self.sent_commanders = now
        return [now]

    # ---- Startposition vor Spielbeginn

    def ground(self, x, z):
        y = self.y(x, z)
        return 50.0 if y is None else y

    def start_window(self):
        return self.choose_start and self.window()

    def startbox(self):
        if not self.start_window():
            return msg("startbox", open=False, boxes=[], points=[])
        chosen = {"chosen": list(self.start_at)} if self.start_at else {}
        return msg("startbox", open=True, boxes=[[list(c) for c in box] for box in START_BOXES],
                   points=[list(c) for c in START_POINTS], **chosen)

    def startbox_change(self):
        """Wie die Bridge: bei Aenderung; geschlossen nur nach einer gemeldeten offenen Wahl."""
        if not self.start_window() and self.sent_startbox is None: return []
        now = self.startbox()
        if now == self.sent_startbox: return []
        self.sent_startbox = now
        return [now]

    # ---- Nachrichten Bridge -> Client

    def hello(self):
        starts = {} if self.ally_starts is None else {"ally_starts": copy.deepcopy(list(self.ally_starts))}
        return msg("hello", **starts, engine="Recoil-mock", game="Zero-K", map=self.NAME, map_size=list(self.MAP),
                   my_team=-1 if self.spectator else 0, my_ally_team=0, spectator=self.spectator,
                   teams=[{"id": 0, "ally_team": 0, "color": [0.1, 0.4, 1.0], "name": "tbtest", "ai": False},
                          {"id": 1, "ally_team": 1, "color": [1.0, 0.2, 0.1], "name": "CAI", "ai": True}])

    ally_ai = False  # True: the AI team plays on the own side (sharing)

    def players(self):
        offered = self.ally_ai and self.phase == "running" and not self.spectator
        me = [] if self.spectator else [{"player": 0, "team": 0, "ally_team": 0, "name": "tbtest", "ai": False,
                                         "me": True, "leader": True, "state": "", "actions": [], "ping": 40, "cpu": 20}]
        return msg("players", players=me + [{"player": -1, "team": 1, "ally_team": 0 if self.ally_ai else 1,
                                             "name": "CAI", "ai": True, "me": False, "leader": False, "state": "",
                                             "actions": ["units", "metal", "energy"] if offered else []}])

    def share(self, m):
        """None when accepted, else the error code; checks in the order of the bridge."""
        if self.spectator or self.phase != "running": return "not_running"
        action, team, player = m.get("action"), m.get("team"), m.get("player")
        if action not in SHARE_ACTIONS or not is_integer(team) or not is_integer(player): return "bad_param"
        row = next((r for r in self.players()["players"] if r["team"] == team and r["player"] == player), None)
        if row is None or action not in row["actions"]: return "bad_param"
        if action == "units":
            if not self.unit_list(m.get("units"), 1): return "bad_units"
            ids = [int(i) for i in m["units"]]
            if self.own(ids) != ids: return "bad_units"
            for uid in ids: self.units[uid].update(team=int(team), visibility="ally")
            if self.selected: self.selected = [u for u in self.selected if u not in ids]
        else:
            amount = m.get("amount")
            if not is_integer(amount) or not 1 <= amount <= 10000000: return "bad_param"
            stored = self.economy[action]
            if int(min(amount, stored["current"])) < 1: return "bad_param"
            stored["current"] -= int(min(amount, stored["current"]))

    def catalog(self):
        return msg("catalog", units=self.types, weapons=WEAPONS, menu=MENU)

    def mex_spots(self):
        return msg("mex_spots", spots=[s for s in MEX_SPOTS if s[0] <= self.MAP[0] and s[2] <= self.MAP[1]])

    def game(self):
        m = msg("game", frame=self.frame, phase=self.phase, paused=self.paused, speed=1.0)
        if self.phase == "pregame" and self.start_info:
            m["start"] = dict(self.start_info)
        if self.phase == "over":
            m["winners"] = self.winners
            m["result"] = "won" if 0 in self.winners else "draw" if 2 in self.winners else "lost"
        return m

    def announce(self, stage, countdown=None, waiting=()):
        """Like the bridge: game with the start phase, only on change."""
        info = {"stage": stage}
        if countdown is not None:
            info["countdown"] = countdown
        if waiting:
            info["waiting"] = [dict(w) for w in waiting]
        if info == self.start_info:
            return []
        self.start_info = info
        return [self.game()]

    def end(self, result):
        """Spielende; Ally-Team 2 ist Gaia (Unentschieden)."""
        self.phase = "over"
        self.winners = [{"won": 0, "lost": 1, "draw": 2}[result]]
        return self.game()

    def view(self, u):
        """Einheit, wie der Spieler sie sehen darf (PROTOCOL.md, Sichtregeln)."""
        vis = "ally" if self.spectator and u["visibility"] == "own" else u["visibility"]
        radar = vis == "radar"
        out = {"id": u["id"], "defid": u["defid"] if not radar or u.get("typed") else "",
               "team": -1 if radar else u["team"], "pos": [round(c, 2) for c in u["pos"]],
               "dir": 0.0 if radar else u["dir"], "visibility": vis}
        if radar: return out
        out["hp"] = round(u["hp"], 2)
        if "build" in u: out["build"] = round(u["build"], 7)
        if vis == "own":  # Kontrollgruppe und Untaetigkeit (fertig, ohne Befehl, Fabrik ohne Bauschlange)
            if u["id"] in self.groups: out["group"] = self.groups[u["id"]]
            busy = u.get("queue") if self.types[u["defid"]]["factory"] else \
                self.orders.get(u["id"]) or u["id"] in self.patrol
            if not busy and "build" not in u: out["idle"] = True
        if vis in ("own", "ally"):  # Laufzeit-Sensorwerte: nur eigene Allianz und nur Abweichungen
            catalog = self.types[u["defid"]].get("sensors", {})
            changed = {k: v for k, v in u.get("runtime", {}).items() if v != catalog.get(k, 0)}
            if changed: out["sensors"] = changed
        if vis == "own" and self.types[u["defid"]]["factory"] and "queue" in u:
            out["queue"] = copy.deepcopy(u["queue"])
            if u["queue"] and "build" not in u:
                out["producing"] = {"def": u["queue"][0]["def"], "build": round(u.get("progress", 0.0), 7)}
        return out

    def tick(self):
        """Nachrichten eines Takts: commanders, startbox, game (Pause), unit_removed, unit_created, snapshot,
        events."""
        out = self.commanders_change() + self.startbox_change()
        if self.paused != self.sent_paused:
            self.sent_paused = self.paused
            out.append(self.game())
        for uid in sorted(self.known - self.units.keys()):
            extra = {"reason": "destroyed"} if uid in self.destroyed else {}
            out.append(msg("unit_removed", frame=self.frame, id=uid, **extra))
        units = [self.view(u) for u in self.units.values()]
        out += [msg("unit_created", frame=self.frame, unit=u) for u in units if u["id"] not in self.known]
        self.known, self.destroyed = set(self.units), set()
        snap = msg("snapshot", frame=self.frame, units=units)
        if not self.spectator: snap["economy"] = copy.deepcopy(self.economy)
        out.append(snap)
        if self.events:
            out.append(self.event_message())
        if self.selected is not None:
            descs = self.command_descs()
            if self.desc_key(descs) != self.last_descs:
                self.last_descs = self.desc_key(descs)
                out.append(descs)
        return out

    # ---- Auswahl und Befehlskatalog

    def on_map(self, target):
        return (isinstance(target, list) and len(target) == 3 and all(map(is_number, target))
                and 0 <= target[0] <= self.MAP[0] and 0 <= target[2] <= self.MAP[1])

    def own(self, ids):
        return [i for i in ids if i in self.units and self.units[i]["visibility"] == "own"]

    def offered(self, uid):
        t = self.types[self.units[uid]["defid"]]
        return [d for d in UNIT_COMMANDS if d["fits"](t)]

    def command_descs(self):
        units = self.own(self.selected)
        entries = {}
        for uid in units:
            for d in self.offered(uid):
                e = entries.setdefault(d["id"], {"desc": d, "source": "unit", "units": []})
                e["units"].append(uid)
        for d in WIDGET_COMMANDS if units else ():
            entries[d["id"]] = {"desc": d, "source": "widget", "units": list(units)}
        commands = []
        for e in entries.values():
            d = e["desc"]
            c = {"id": d["id"], "name": d["name"], "action": d["action"], "type": d["type"],
                 "tooltip": d["tooltip"], "hidden": d["hidden"], "disabled": False, "source": e["source"],
                 "units": e["units"]}
            if d["states"]:
                values = [self.states.get((u, d["id"]), d["value"]) for u in e["units"]]
                c.update(states=list(d["states"]), value=values[0], mixed=len(set(values)) > 1)
            commands.append(c)
        return msg("command_descs", frame=self.frame, units=units, commands=commands)

    @staticmethod
    def desc_key(descs):
        return json.dumps([descs["units"], descs["commands"]])

    def event_message(self):
        """Hoechstens MAX_EVENTS; Ueberzaehliges zaehlt dropped, Muendungen fallen zuerst weg."""
        events, self.events = self.events, []
        dropped = max(0, len(events) - MAX_EVENTS)
        left, kept = dropped, []
        for e in events:
            if left and e["k"] == "muzzle":
                left -= 1
            else:
                kept.append(e)
        return msg("events", frame=self.frame, events=kept[:MAX_EVENTS], dropped=dropped)

    # ---- command

    def handle(self, raw):
        """Antwort auf eine Client-Zeile (None: group, commander, startpos und pause haben angenommen keine, say die chat-Zeile
        wie die Engine sie meldet, afk nie); Reihenfolge der
        Pruefungen wie in PROTOCOL.md."""
        def error(code, cid=None):
            return msg("error", code=code, text=code, **({"command_id": cid} if cid else {}))
        try:
            m = json.loads(raw, parse_constant=reject_constant)
            assert isinstance(m, dict)
        except Exception:
            return error("bad_json")
        if not is_number(m.get("protocol_version")) or m["protocol_version"] != VERSION: return error("bad_version")
        if m.get("msg") == "select":
            if self.spectator: return error("not_running")
            if not self.unit_list(m.get("units"), 0): return error("bad_units")
            self.selected = self.own([int(i) for i in m["units"]])
            descs = self.command_descs()
            self.last_descs = self.desc_key(descs)
            return descs
        if m.get("msg") == "group":
            if self.spectator: return error("not_running")
            number, add = m.get("group"), m.get("add")
            if not is_integer(number) or not -1 <= number <= 9: return error("bad_param")
            if not isinstance(add, bool): return error("bad_param")
            replace = number >= 0 and not add
            if not self.unit_list(m.get("units"), 0 if replace else 1): return error("bad_units")
            if replace:
                self.groups = {u: g for u, g in self.groups.items() if g != number}
            for uid in self.own([int(i) for i in m["units"]]):
                if number < 0: self.groups.pop(uid, None)
                else: self.groups[uid] = int(number)
            return None
        if m.get("msg") == "commander":
            if not self.window(): return error("no_choice")
            if m.get("commander") not in [o["id"] for o in COMMANDERS]: return error("bad_commander")
            self.chosen = m["commander"]
            return None
        if m.get("msg") == "startpos":
            if not self.start_window(): return error("no_choice")
            target = m.get("target")
            if not self.on_map(target): return error("bad_target")
            x, z = target[0], target[2]
            if any(inside(box, x, z) for box in START_BOXES):  # sonst verwerfen die Spielregeln still
                self.start_at = [x, self.ground(x, z), z]
            return None
        if m.get("msg") == "pause":
            if self.phase != "running" or self.spectator: return error("not_running")
            if not isinstance(m.get("paused"), bool): return error("bad_param")
            self.paused = m["paused"]
            return None
        if m.get("msg") == "say":
            channel, text = m.get("channel"), m.get("text")
            if channel not in ("all", "allies") or not isinstance(text, str): return error("bad_param")
            text = re.sub(r"[\x00-\x1f\x7f-\x9f\u2028-\u202e\u2066-\u2069]", " ", text)
            text = text.encode()[:127].decode(errors="ignore").lstrip(" /").rstrip()
            if not text: return error("bad_param")
            return {**msg("chat", frame=self.frame, name="Player", spectator=self.spectator, text=text), "kind": channel}
        if m.get("msg") == "share":
            code = self.share(m)
            return error(code) if code else None
        if m.get("msg") == "afk": return None  # Lebenszeichen: keine Antwort, der Mock hat keinen Lag-Monitor
        if m.get("msg") != "command": return error("bad_message")
        cid = m.get("id")
        if not isinstance(cid, str) or not re.fullmatch(r"[A-Za-z0-9_.:-]{1,64}", cid): return error("bad_id")
        if cid in self.ids: return error("duplicate_id", cid)
        seq = m.get("seq")
        if not is_integer(seq) or not self.last_seq < seq <= 2 ** 53: return error("bad_seq", cid)
        self.last_seq = seq
        self.ids.add(cid)
        kind = m.get("type")
        if kind not in COMMANDS: return error("bad_type", cid)
        if self.phase != "running" or self.spectator: return error("not_running", cid)
        ids = m.get("units")
        if not self.unit_list(ids, 1): return error("bad_units", cid)
        ids = [int(i) for i in ids]
        ground = kind in GROUND
        if kind == "attack":  # genau eines von target und target_unit
            if ("target" in m) == ("target_unit" in m): return error("bad_target", cid)
            ground = "target" in m
        target = m.get("target")
        if ground and not self.on_map(target): return error("bad_target", cid)
        other = None
        if kind == "repair" or (kind == "attack" and not ground):
            allowed = ("own", "ally") if kind == "repair" else ("enemy", "radar")
            tid = m.get("target_unit")
            if not is_integer(tid) or tid not in self.units or self.units[tid]["visibility"] not in allowed:
                return error("bad_target_unit", cid)
            other = int(tid)
        name = m.get("def")
        if kind in ("build", "factory") and (not isinstance(name, str) or name not in self.types):
            return error("bad_def", cid)
        wanted = m.get("cmd")
        if kind == "cmd" and not (is_integer(wanted) and 0 <= wanted < 2 ** 31): return error("bad_cmd", cid)
        flags = (("queue", "remove", "front", "behind") if kind == "factory" else CMD_FLAGS if kind == "cmd"
                 else ("queue", "start_only") if kind == "build"
                 else ("queue", "right") if kind in RIGHT_TYPES else ("queue",))
        if any(f in m and not isinstance(m[f], bool) for f in flags + ("shift_press",)): return error("bad_param", cid)
        facing, count = m.get("facing", 0), m.get("count", 1)
        if kind == "build" and not (is_integer(facing) and 0 <= facing <= 3): return error("bad_param", cid)
        height = m.get("height", 0)
        if kind == "build" and not (is_number(height) and -10000 <= height <= 10000): return error("bad_param", cid)
        if kind == "factory" and not (is_integer(count) and 1 <= count <= 100): return error("bad_param", cid)
        if kind == "factory" and m.get("behind") and (m.get("remove") or m.get("front")):
            return error("bad_param", cid)
        params = m.get("params", [])
        if kind == "cmd" and not (isinstance(params, list) and len(params) <= MAX_PARAMS
                                  and all(map(is_number, params))):
            return error("bad_param", cid)
        own = self.own(ids)
        desc, widget = None, False
        if kind == "cmd" and wanted == CMD_WANTED_SPEED:
            if len(params) > 1: return error("bad_param", cid)
            return self.wanted_speed(cid, ids, own, params, m)
        if kind == "cmd":
            button = CMD_UNLOAD_UNITS if wanted == CMD_UNLOAD_UNIT else wanted
            able = [i for i in own if any(d["id"] == button for d in self.offered(i))]
            if able:
                desc = next(d for d in self.offered(able[0]) if d["id"] == button)
            elif own:
                desc = next((d for d in WIDGET_COMMANDS if d["id"] == wanted), None)
                if desc: able, widget = own, True
        else:
            able = [i for i in own if self.capable(self.units[i], kind, name)]
        if not able: return error("not_capable" if own else "not_own_unit", cid)
        # ZK "Alt Inserts Behind": ohne Dauerauftrag nur die erste Fabrik, mit Dauerauftrag Alt (vorn) fuer alle.
        if kind == "factory" and m.get("behind"):
            if self.states.get((able[0], CMD_REPEAT)) == 1:
                m = {**m, "behind": False, "front": True}
            else:
                able = able[:1]
        if desc and desc["states"]:
            if not (len(params) == 1 and is_integer(params[0]) and 0 <= params[0] < len(desc["states"])) \
                    or any(m.get(f) for f in ("alt", "ctrl", "meta", "right")):
                return error("bad_value", cid)
        elif desc and desc["type"] in UNIT_TARGET_TYPES and len(params) == 1 \
                and is_integer(params[0]) and 0 <= params[0] < MAX_UNIT_ID and params[0] not in self.units:
            return error("bad_target_unit", cid)
        pos = None
        if kind == "build":
            pos = self.snap(target)
            if self.blocked(name, pos, int(facing)): return error("build_blocked", cid)
        # Nur im Mock: das Feld mock_fail erzwingt die Fehler, die sonst nur die Engine ausloest.
        if m.get("mock_fail") in ("order_rejected", "widget_error"): return error(m["mock_fail"], cid)
        if m.get("mock_fail") == "internal": return error("internal")
        # mock_fail "widget_takes": ein Widget uebernimmt einen Befehl, den sonst die Engine bekaeme.
        widget = widget or m.get("mock_fail") == "widget_takes"
        if kind == "cmd":
            if desc["states"]:
                for i in able: self.states[(i, desc["id"])] = int(params[0])
            else:
                self.targeted(able, wanted, params, m)
        elif not widget:
            self.execute(kind, able, m, target if ground else None, other, pos)
        reply = msg("status", text="accepted", command_id=cid, frame=self.frame, via="widget" if widget else "engine")
        reply["offered" if widget else "units"] = len(able)
        skipped = [i for i in ids if i not in able]
        if skipped: reply["skipped"] = skipped
        if pos: reply["pos"] = pos
        return reply

    def targeted(self, able, cmd, params, m):
        """A target command of cmd was accepted; only the scene targets simulates one (jump)."""

    def wanted_speed(self, cid, ids, own, params, m):
        """Collects units over "more" messages; self.paced records [units, value or None for the group
        speed (ctrl), -1 clears]."""
        self.pending_speed = getattr(self, "pending_speed", []) + own
        if not m.get("more"):
            value = params[0] if params else None if m.get("ctrl") else -1
            self.paced = getattr(self, "paced", []) + [[self.pending_speed, value]]
            self.pending_speed = []
        if not own: return msg("error", code="not_own_unit", text="not_own_unit", command_id=cid)
        reply = msg("status", text="accepted", command_id=cid, frame=self.frame, via="engine", units=len(own))
        skipped = [i for i in ids if i not in own]
        if skipped: reply["skipped"] = skipped
        return reply

    @staticmethod
    def unit_list(ids, least):
        return (isinstance(ids, list) and least <= len(ids) <= MAX_UNITS
                and all(is_integer(i) and i >= 0 for i in ids) and len(set(ids)) == len(ids))

    def capable(self, u, kind, name):
        t = self.types[u["defid"]]
        if kind in ("build", "factory"):
            return name in t["build_options"] and t["factory"] == (kind == "factory")
        return kind in t["orders"]

    def snap(self, target):
        """Vereinfachtes Pos2BuildPos: 16-Elmo-Raster."""
        x, z = (float(16 * math.floor(target[i] / 16 + 0.5)) for i in (0, 2))
        y = self.y(x, z)
        return [x, float(target[1]) if y is None else y, z]

    def blocked(self, name, pos, facing):
        def half(defid, turn):
            w, h = self.types[defid]["footprint"]
            return (h / 2, w / 2) if turn % 2 else (w / 2, h / 2)
        hx, hz = half(name, facing)
        if not (hx <= pos[0] <= self.MAP[0] - hx and hz <= pos[2] <= self.MAP[1] - hz): return True
        for u in self.units.values():
            if u["visibility"] == "radar" or self.types[u["defid"]]["mobile"]: continue
            ux, uz = half(u["defid"], u.get("facing", 0))
            if abs(pos[0] - u["pos"][0]) < hx + ux and abs(pos[2] - u["pos"][2]) < hz + uz: return True
        return False

    def execute(self, kind, able, m, target, other, pos):
        if kind == "factory":
            for i in able:
                self.factory(self.units[i], m["def"], int(m.get("count", 1)), m.get("remove", False),
                             m.get("front", False), m.get("behind", False))
            return
        append = m.get("queue", False)
        if kind == "build":
            facing = int(m.get("facing", 0))
            self.units[self.next_id] = unit(self.next_id, m["def"], "own", pos[0], pos[2], pos[1], hp=0.0,
                                            build=0.0, auto=True, facing=facing)
            self.next_id += 1
        for i in able:
            if not append: self.orders.pop(i, None)
            self.patrol.pop(i, None)
            if kind in ("stop", "build"): continue
            order = {"type": kind, "target": list(target) if target else None, "unit": other}
            if kind == "patrol": order["back"] = list(self.units[i]["pos"])
            self.orders.setdefault(i, []).append(order)

    def factory(self, u, name, count, remove, front, behind=False):
        queue = u.setdefault("queue", [])
        first = queue[0]["def"] if queue else None
        if remove:  # von hinten, mit front von vorn
            order = range(len(queue)) if front else reversed(range(len(queue)))
            for k in list(order):
                if queue[k]["def"] == name:
                    n = min(count, queue[k]["count"])
                    queue[k]["count"] -= n
                    count -= n
        elif behind and queue:  # hinter dem laufenden Stueck, auch mitten im ersten Block
            head = queue[0]
            queue[:1] = [{"def": head["def"], "count": 1}, {"def": name, "count": count},
                         {"def": head["def"], "count": head["count"] - 1}]
        else:
            queue.insert(0 if front else len(queue), {"def": name, "count": count})
        merged = []
        for e in queue:
            if not e["count"]: continue
            if merged and merged[-1]["def"] == e["def"]: merged[-1]["count"] += e["count"]
            else: merged.append(e)
        queue[:] = merged
        if not queue or queue[0]["def"] != first: u["progress"] = 0.0

    # ---- Simulation

    def step(self, dist):
        if self.phase == "pregame" or self.paused: return
        self.ticks += 1
        self.frame += 30 // SNAPSHOT_HZ
        for res in self.economy.values():
            res["current"] = round(min(res["storage"], res["current"] + (res["income"] - res["expense"]) / SNAPSHOT_HZ), 2)
        for uid, goal in self.patrol.items():
            if uid in self.units and uid not in self.orders:
                self.orders[uid] = [{"type": "patrol", "target": list(goal), "back": list(self.units[uid]["pos"])}]
        for uid in list(self.orders):
            if uid in self.units and self.orders.get(uid):
                self.advance(self.units[uid], self.orders[uid], dist)
            if not self.orders.get(uid): self.orders.pop(uid, None)
        for u in list(self.units.values()):
            if "build" in u:
                if u.get("auto"): self.construct(u)
            elif u.get("queue"):
                self.produce(u)
            y = self.y(u["pos"][0], u["pos"][2])
            if y is not None and u["visibility"] != "radar": u["pos"][1] = y

    def advance(self, u, orders, dist):
        o = orders[0]
        if o["type"] in ("move", "fight", "patrol"):
            if not self.types[u["defid"]]["mobile"]:  # Fabrik: Sammelpunkt, keine Bewegung
                orders.pop(0)
                return
            p, t = u["pos"], o["target"]
            dx, dz = t[0] - p[0], t[2] - p[2]
            d = math.hypot(dx, dz)
            if d > 0: u["dir"] = round(math.atan2(dx, dz), 3)
            if d > dist:
                p[0] += dx / d * dist
                p[2] += dz / d * dist
                return
            p[0], p[2] = t[0], t[2]
            if o["type"] == "patrol": o["target"], o["back"] = o["back"], o["target"]
            else: orders.pop(0)
        elif o["type"] == "repair":
            other = self.units.get(o["unit"])
            if not other or ("build" not in other and other["hp"] >= 1):
                orders.pop(0)
            elif "build" in other:
                self.construct(other)
            else:
                other["hp"] = min(1.0, other["hp"] + BUILD_STEP)
        elif o["type"] == "attack":
            other = self.units.get(o["unit"]) if o["unit"] is not None else None
            if o["unit"] is not None and not other:
                orders.pop(0)
            elif self.ticks % FIRE_EVERY == 0:
                self.shoot(u, other["pos"] if other else o["target"])
                if other:
                    other["hp"] -= DAMAGE
                    if other["hp"] <= 1e-9: self.destroy(other["id"])

    def shoot(self, u, at):
        weapon = self.types[u["defid"]]["weapons"][0]
        muzzle = {"k": "muzzle", "pos": [round(u["pos"][0], 2), round(u["pos"][1] + 10, 2), round(u["pos"][2], 2)],
                  "weapon": weapon}
        impact = {"k": "impact", "pos": [round(c, 2) for c in at], "weapon": weapon}
        if u["visibility"] != "radar": muzzle["unit"] = impact["unit"] = u["id"]
        self.events += [muzzle, impact]

    def destroy(self, uid):
        if self.units.pop(uid)["visibility"] != "radar": self.destroyed.add(uid)
        self.orders.pop(uid, None)

    def construct(self, u):
        u["build"] = min(1.0, u["build"] + BUILD_STEP)
        u["hp"] = min(1.0, u["hp"] + BUILD_STEP)
        if u["build"] >= 1 - 1e-9:
            del u["build"]

    def produce(self, u):
        u["progress"] = u.get("progress", 0.0) + BUILD_STEP
        if u["progress"] < 1 - 1e-9: return
        first = u["queue"][0]
        x, z = u["pos"][0] + 100, u["pos"][2]
        self.units[self.next_id] = unit(self.next_id, first["def"], u["visibility"], x, z, u["pos"][1], team=u["team"])
        self.next_id += 1
        first["count"] -= 1
        if not first["count"]: u["queue"].pop(0)
        u["progress"] = 0.0

class Skirmish(Bridge):
    """Gefecht auf Red Comet fuer den Client-Test: Commander, Bauer, Fabrik mit Warteschlange, Mex im Bau,
    Bandit-Trupp, Gegner in Sicht und auf Radar (mit und ohne bekannten Typ), Schuesse."""
    MAP = (6144, 4096)
    NAME = "Red Comet"
    FRAME0 = 5400

    def scene(self):
        return [unit(OWN, "dyntrainer_strike_base", "own", 898, 3314, 52.1, 1.57, hp=0.82),
                unit(110, "shieldcon", "own", 960, 840, 90.0),
                unit(140, "factoryshield", "own", 1008, 3200, 50.0,
                     queue=[{"def": "shieldcon", "count": 1}, {"def": "shieldraid", "count": 4}], progress=0.35),
                unit(151, "staticmex", "own", 1024, 768, 95.0, hp=0.4, build=0.4),
                unit(312, "shieldraid", "own", 1200, 3100, 50.0, 2.4),
                unit(313, "shieldraid", "own", 1240, 3140, 50.0, 2.4),
                unit(318, "shieldraid", "own", 1160, 3060, 50.0, 2.4),
                unit(ENEMY, "cloakraid", "enemy", 2048, 1900, 30.0, 0.3, hp=0.55),
                unit(233, "shieldriot", "radar", 2400, 2100, 0.0),
                unit(234, "cloakraid", "radar", 2600, 1800, 0.0, typed=True)]

    def step(self, dist):
        super().step(dist)
        if self.phase == "running" and self.ticks % FIRE_EVERY == 1 and ENEMY in self.units and 312 in self.units:
            self.shoot(self.units[ENEMY], self.units[312]["pos"])

class Showcase(Bridge):
    """Szene fuer Bildvergleiche auf Red Comet (6144 x 4096): Bandit-Trupp, Aspis mit Schild, Fabrik,
    Gebaeude, Verbuendete, Gegner, Radarpunkt. Hoehen aus assets-extern, sonst 0. Einheiten laufen Schleifen."""
    MAP = (6144, 4096)
    NAME = "Red Comet"

    def __init__(self, assets=None, spectator=False):
        self.heights = None
        if assets:
            try:
                m = json.load(open(os.path.join(assets, "manifest.json")))["maps"]["Red Comet"]
                h = m["heights"]
                raw = open(os.path.join(assets, m["dir"], h["file"]), "rb").read()
                vals = struct.unpack("<%dH" % (h["width"] * h["height"]), raw)
                self.heights = (h["width"], [h["min"] + v * (h["max"] - h["min"]) / 65535 for v in vals])
            except (OSError, KeyError, ValueError, struct.error):
                self.heights = None
        super().__init__(spectator)
        # Typen ohne eigenen Katalogeintrag bekommen Platzhalterwerte.
        for u in self.units.values():
            d = u["defid"]
            if d not in self.types:
                kind = "factory" if d.startswith("factory") else \
                    "building" if d.startswith(("static", "energy")) else \
                    "builder" if d.endswith(("con", "_base")) else "mobile"
                self.types[d] = unit_type(d, 100, 1000, (32, 32), kind)
        home = {i: self.units[i]["pos"] for i in (*range(102, 108), 130, 131, 140, 141, 142)}
        # Patrouillen: Trupp und Gegner laufen zwischen Heimat und Ziel hin und her.
        self.patrol = {i: [home[i][0] + 260, 0, home[i][2] - 330] for i in range(102, 108)}
        self.patrol.update({i: [home[i][0] - 300, 0, home[i][2] + 260] for i in (140, 141, 142)})
        self.patrol[130] = [1300, 0, 3250]
        self.patrol[131] = [1350, 0, 3300]

    def scene(self):
        def u(i, defid, vis, x, z, d=0.0, team=0):
            return unit(i, defid, vis, x, z, self.y(x, z), d, team)
        units = [u(101, "shieldraid", "own", 898, 3314, 2.4)]
        for k, (dx, dz) in enumerate([(-50, -40), (55, -30), (-20, 60), (70, 50), (-80, 30), (20, -90)]):
            units.append(u(102 + k, "shieldraid", "own", 1010 + dx, 3150 + dz, 2.6))
        units += [u(120, "shieldshield", "own", 1180, 3420, 2.0), u(121, "factoryshield", "own", 1180, 3600, 0.0),
                  u(122, "staticmex", "own", 960, 3480), u(123, "energysolar", "own", 1330, 3560),
                  u(124, "dyntrainer_recon_base", "own", 1320, 3330, 2.2),
                  # Weitere eigene Modelle (ZKG-35): uebrige Shieldbots, Commander, Gebaeude.
                  u(160, "shieldskirm", "own", 700, 3400, 2.0), u(161, "shieldriot", "own", 760, 3460, 2.0),
                  u(162, "shieldaa", "own", 680, 3520, 2.0), u(163, "shieldarty", "own", 740, 3580, 2.0),
                  u(164, "shieldfelon", "own", 660, 3640, 2.0), u(165, "shieldcon", "own", 800, 3660, 2.0),
                  u(166, "shieldbomb", "own", 820, 3540, 2.0), u(167, "shieldscout", "own", 640, 3460, 2.0),
                  u(170, "dyntrainer_strike_base", "own", 1040, 3700, 2.6),
                  u(171, "dyntrainer_assault_base", "own", 930, 3760, 2.6),
                  u(172, "dyntrainer_support_base", "own", 1150, 3790, 2.6),
                  u(173, "dyntrainer_knight_base", "own", 820, 3800, 2.6),
                  u(180, "energywind", "own", 1420, 3690), u(181, "energywind", "own", 1480, 3740),
                  u(182, "energywind", "own", 1400, 3770), u(183, "staticradar", "own", 1460, 3440),
                  u(184, "staticcon", "own", 1050, 3600), u(185, "shieldassault", "own", 590, 3560, 2.0),
                  u(186, "cloakraid", "own", 1520, 3260, 2.8),
                  u(190, "factorycloak", "ally", 1700, 3200, 3.1, 1), u(191, "cloakcon", "ally", 1600, 3130, 2.5, 1),
                  u(192, "cloakassault", "ally", 1450, 3080, 2.5, 1),
                  u(130, "shieldassault", "ally", 1500, 3000, 2.5, 1), u(131, "cloakraid", "ally", 1560, 3060, 2.5, 1),
                  u(140, "shieldraid", "enemy", 1700, 2850, -0.8, 2), u(141, "shieldraid", "enemy", 1760, 2800, -0.8, 2),
                  u(142, "shieldraid", "enemy", 1680, 2760, -0.8, 2),
                  unit(150, "shieldraid", "radar", 2100, 2500, 0.0)]
        return units

    def y(self, x, z):
        if not self.heights: return 0.0
        w, hs = self.heights
        fx, fz = min(max(x / 8, 0), w - 1.001), min(max(z / 8, 0), len(hs) // w - 1.001)
        ix, iz = int(fx), int(fz); tx, tz = fx - ix, fz - iz; i = iz * w + ix
        a = hs[i] + (hs[i + 1] - hs[i]) * tx; b = hs[i + w] + (hs[i + w + 1] - hs[i + w]) * tx
        return round(a + (b - a) * tz, 2)

class Battle(Showcase):
    """Showcase as a still battle for pictures: nobody walks, an enemy line stands north-east of the own squad
    and two nanoframes are under construction at the base. The shots themselves are staged by the client."""

    def __init__(self, assets=None, spectator=False):
        super().__init__(assets, spectator)
        self.patrol = {}
        for i, (x, z) in {130: (1180, 3180), 131: (1240, 3240), 192: (1100, 3040)}.items():
            self.units[i]["pos"] = [float(x), self.y(x, z), float(z)]
            self.units[i]["dir"] = 2.4
        for i, defid, x, z in ((140, "shieldraid", 1270, 2930), (141, "shieldraid", 1340, 2990),
                               (142, "shieldraid", 1200, 2870), (143, "shieldriot", 1400, 2900),
                               (144, "cloakassault", 1330, 2820), (145, "cloakraid", 1440, 3050),
                               (146, "cloakraid", 1230, 2780), (147, "shieldassault", 1480, 2940),
                               (148, "shieldskirm", 1420, 2780)):
            self.units[i] = unit(i, defid, "enemy", x, z, self.y(x, z), -0.8, 2)
        for i, defid, x, z, build in ((200, "energysolar", 960, 3640, 0.55), (201, "shieldfelon", 1290, 3510, 0.7)):
            self.units[i] = unit(i, defid, "own", x, z, self.y(x, z), 2.4, 0, build=build)
        for i, x, z, d in ((165, 880, 3600, 1.9), (202, 960, 3560, 0.0), (203, 1370, 3470, -0.9)):
            self.units[i] = unit(i, "shieldcon", "own", x, z, self.y(x, z), d, 0)
        self.types.update({d: self.types.get(d) or unit_type(d, 100, 1000, (32, 32), "mobile")
                           for d in {u["defid"] for u in self.units.values()}})

class Army(Skirmish):
    """Grosse Gruppe fuer den Linientest: 220 Bandits, 80 Outlaws, ein Bauer und abseits eine Fabrik (hoechste
    id, also hinter den ersten 256 einer Auswahl) auf freiem Gelaende. Bandits and Outlaws also offer
    target commands (jump, manual fire, unload, set target, beacon) for the formation test."""
    TARGETS = (
        command_desc(38521, "Jump", "jump", "icon_map", None),
        command_desc(105, "Manual Fire", "manualfire", "icon_unit_or_map", None),
        command_desc(80, "Unload Units", "unloadunits", "icon_area", None),
        command_desc(34923, "Set Target", "settarget", "icon_unit_or_map", None),
        command_desc(34925, "Set Target Circle", "settargetcircle", "icon_unit_or_area", None),
        command_desc(35170, "Place Beacon", "placebeacon", "icon_map", None),
    )

    def offered(self, uid):
        name = self.units[uid]["defid"]
        return super().offered(uid) + list(self.TARGETS if name in ("shieldraid", "shieldriot") else ())

    def scene(self):
        units = [unit(2000 + i, "shieldraid" if i < 220 else "shieldriot", "own",
                      1500 + 36 * (i % 20), 2700 + 36 * (i // 20), 50.0) for i in range(300)]
        return units + [unit(110, "shieldcon", "own", 1300, 2200, 50.0),
                        unit(2300, "factoryshield", "own", 3900, 3600, 50.0)]

class Targets(Skirmish):
    """Skirmish plus units with the target commands (client/targets_test.gd): two jumpers with the catalog
    field jump, a transport and the builder 110. Jumps like Zero-K (unit_jumpjets.lua): the command queue is
    reported in the unit field jumps; a target on impassable ground (REFUSED) is accepted by the bridge but never
    queued; a jump into the north (z < LANDING_Z) is flown after JUMP_TICKS and lands SPREAD beside its target,
    every other jump stays queued as if the jets were loading."""
    JUMP_CMD, JUMP_TICKS, SPREAD, LANDING_Z, REFUSED = 38521, 15, 60.0, 2600.0, (1900.0, 2750.0, 40.0)
    JUMPERS = (400, 401)
    TRANSPORT = 410
    JUMP = {"range": 400, "height": 180}
    ANYWHERE = lambda t: True
    GUARD = command_desc(13922, "Guard", "areaguard", "icon_unit_or_area", ANYWHERE)
    OFFERS = {
        "jumpraid": (command_desc(38521, "Jump", "jump", "icon_map", ANYWHERE), GUARD,
                     command_desc(105, "Manual Fire", "manualfire", "icon_unit_or_map", ANYWHERE),
                     command_desc(34925, "Set Target Circle", "settargetcircle", "icon_unit_or_area", ANYWHERE)),
        "shieldcon": (command_desc(90, "Reclaim", "reclaim", "icon_unit_feature_or_area", ANYWHERE),
                      command_desc(125, "Resurrect", "resurrect", "icon_unit_feature_or_area", ANYWHERE),
                      command_desc(30100, "Mex", "areamex", "icon_area", ANYWHERE), GUARD),
        "gunshiptrans": (command_desc(75, "Load Units", "loadunits", "icon_unit_or_area", ANYWHERE),
                         command_desc(80, "Unload Units", "unloadunits", "icon_area", ANYWHERE),
                         command_desc(38571, "Air Manual Fire", "airmanualfire", "icon_unit_or_map", ANYWHERE),
                         command_desc(35170, "Place Beacon", "placebeacon", "icon_map", ANYWHERE), GUARD),
    }

    def __init__(self, spectator=False):
        super().__init__(spectator)
        self.types["jumpraid"] = unit_type("Pyro", 220, 700, (32, 32), "mobile", weapons=["shieldraid_laser"])
        self.types["jumpraid"]["jump"] = dict(self.JUMP)
        self.types["gunshiptrans"] = unit_type("Charon", 200, 900, (48, 48), "mobile")
        self.types["gunshiptrans"].update(aircraft=True, transport=True)
        for u in (unit(400, "jumpraid", "own", 1500, 2900, 50.0), unit(401, "jumpraid", "own", 1560, 2900, 50.0),
                  unit(self.TRANSPORT, "gunshiptrans", "own", 1400, 2700, 50.0)):
            self.units[u["id"]] = u
        self.jumps, self.jumping = {}, {}

    def offered(self, uid):
        return super().offered(uid) + list(self.OFFERS.get(self.units[uid]["defid"], ()))

    def targeted(self, able, cmd, params, m):
        if m.get("meta"): return
        for uid in able:
            if not m.get("queue"):
                self.jumps.pop(uid, None)
                self.jumping.pop(uid, None)
            x, z, radius = self.REFUSED
            if cmd != self.JUMP_CMD or len(params) != 3 or math.hypot(params[0] - x, params[2] - z) <= radius:
                continue
            queue = self.jumps.setdefault(uid, [])
            if [params[0], params[2]] not in queue: queue.append([params[0], params[2]])

    def execute(self, kind, able, m, target, other, pos):
        if not m.get("queue"):
            for uid in able:
                self.jumps.pop(uid, None)
                self.jumping.pop(uid, None)
        super().execute(kind, able, m, target, other, pos)

    def step(self, dist):
        super().step(dist)
        if self.phase != "running" or self.paused: return
        for uid, queue in self.jumps.items():
            if not queue or uid not in self.units or queue[0][1] >= self.LANDING_Z: continue
            self.jumping[uid] = self.jumping.get(uid, 0) + 1
            if self.jumping[uid] < self.JUMP_TICKS: continue
            x, z = queue.pop(0)
            # Group jumps spread the landings around the target.
            self.units[uid]["pos"] = [x + (self.SPREAD if uid == self.JUMPERS[0] else -self.SPREAD),
                                      self.units[uid]["pos"][1], z]
            del self.jumping[uid]

    def view(self, u):
        out = super().view(u)
        if out["visibility"] == "own" and "jump" in self.types[u["defid"]]:
            out["jumps"] = [list(t) for t in self.jumps.get(u["id"], ())]
        return out

# Wreck, debris heap and a feature the client has no model for: [id, model, x, z, dir, footprint side]
WRECKS = [[501, "mbot_d", 1350.0, 2990.0, 1.57, 32], [502, "debris2x2a", 1450.0, 3060.0, -0.4, 32],
          [503, "pinetree", 1500.0, 2900.0, 0.0, 32]]

# [id, metal, energy] of the features above that hold something
RESOURCES = [[501, 120.0, 0.0], [502, 15.5, 0.0], [503, 0.0, 40.0]]

class Wreckage(Skirmish):
    """Skirmish with map features: the first snapshot carries them all, the next one removes one."""
    def __init__(self, spectator=False):
        super().__init__(spectator)
        self.features_sent = 0

    def tick(self):
        out = super().tick()
        if self.features_sent < 2:
            full = self.features_sent == 0
            next(m for m in out if m["msg"] == "snapshot")["features"] = {
                "full": full, "add": WRECKS if full else [], "remove": [] if full else [502]}
            if full:
                next(m for m in out if m["msg"] == "snapshot")["features"]["res"] = RESOURCES
            self.features_sent += 1
        return out

def create(scene=None, assets=None, spectator=False):
    if scene == "wrecks": return Wreckage(spectator)
    if scene == "targets": return Targets(spectator)
    if scene == "showcase": return Showcase(assets, spectator)
    if scene == "battle": return Battle(assets, spectator)
    if scene == "army": return Army(spectator)
    if scene == "sight": return Sight(spectator)
    return Skirmish(spectator) if scene == "skirmish" else Bridge(spectator)

def sight_grid(size):
    """(Zellgroesse, Spalten, Zeilen) wie in der Bridge: Zelle ab 64, hoechstens 128 Zellen je Achse."""
    cell = 64
    while max(size) > cell * 128: cell += 32
    return cell, math.ceil(size[0] / cell), math.ceil(size[1] / cell)

class Sight(Skirmish):
    """Gefecht mit Sichtraster: zusaetzlich eigenes Radar und eigener Stoersender, der Bauer laeuft
    Patrouille. Eigener und gegnerischer Commander bzw. Trupp haben zur Laufzeit mehr Radar als laut
    Katalog (gemeldet wird nur das eigene). Das Raster rechnet Kreise um die Einheiten der eigenen
    Allianz (ohne Gelaende)."""
    def __init__(self, spectator=False):
        super().__init__(spectator)
        self.types["staticradar"] = unit_type("Radar Tower", 55, 330, (32, 32), "building", los=800, radar=2100)
        self.types["staticjammer"] = unit_type("Cornea", 420, 900, (48, 48), "building", los=250, jammer=600)
        for u in (unit(160, "staticradar", "own", 1400, 3500, 50.0),
                  unit(161, "staticjammer", "own", 700, 3000, 50.0)):
            self.units[u["id"]] = u
        for uid in (OWN, ENEMY): self.units[uid]["runtime"] = {"radar": 1800}
        self.patrol = {110: [1800.0, 0, 840.0]}
        self.sight_sent, self.sight_age = None, SIGHT_TICKS

    def hello(self):
        cell, cols, rows = sight_grid(self.MAP)
        return {**super().hello(), "sight_grid": {"cell": cell, "size": [cols, rows]}}

    def sight_rows(self):
        cell, cols, rows = sight_grid(self.MAP)
        grid = [bytearray(cols + cols % 2) for _ in range(rows)]
        for u in self.units.values():
            if u["visibility"] not in ("own", "ally"): continue  # nur die eigene Allianz
            x, z = u["pos"][0], u["pos"][2]
            sensors = {**self.types[u["defid"]].get("sensors", {}), **u.get("runtime", {})}
            for name, bit in SIGHT_BITS:
                r = sensors.get(name, 0)
                if not r: continue
                for row in range(max(0, int((z - r) // cell)), min(rows, int((z + r) // cell) + 1)):
                    for col in range(max(0, int((x - r) // cell)), min(cols, int((x + r) // cell) + 1)):
                        if math.hypot((col + 0.5) * cell - x, (row + 0.5) * cell - z) <= r: grid[row][col] |= bit
        return ["".join(SIGHT_CHARS[8 * g[i] + g[i + 1]] for i in range(0, len(g), 2)) for g in grid]

    def tick(self):
        """Wie Bridge.tick; das erste Mal das volle Raster, dann nur geaenderte Zeilen."""
        out = super().tick()
        self.sight_age += 1
        if self.sight_age >= SIGHT_TICKS:
            now, old = self.sight_rows(), self.sight_sent
            changed = [[i, t] for i, t in enumerate(now) if old is None or old[i] != t]
            if changed:
                next(m for m in out if m["msg"] == "snapshot")["sight"] = {"rows": changed, "full": old is None}
                self.sight_sent, self.sight_age = now, 0
        return out

def connect(port, wait):
    """Verbindet zum lauschenden Client; versucht es bis zu wait Sekunden erneut."""
    deadline = time.monotonic() + wait
    while True:
        try:
            return socket.create_connection(("127.0.0.1", port), timeout=5)
        except ConnectionRefusedError:
            if time.monotonic() >= deadline: raise
            time.sleep(0.1)

def run(port, frames, interval, speed=20.0, scene=None, assets=None, wait=0.0, end_after=None,
        result="won", spectator=False, pregame=None, startpos=False, countdown=None, ally_starts=False):
    """Sends `frames` snapshots, one per interval; ends earlier when the client disconnects. pregame: this many
    snapshots before the match starts, with the commander choice open; with startpos the match then starts only
    once a start position is accepted. countdown: the start phase is reported, and this many seconds are counted
    down before the match starts."""
    bridge, buf, due = create(scene, assets, spectator), b"", None
    if pregame is not None: bridge.pregame(startpos)
    if ally_starts: bridge.ally_starts = ALLY_STARTS
    with connect(port, wait) as s:
        try:
            for m in (bridge.hello(), bridge.catalog(), *bridge.commanders_change(), *bridge.startbox_change(),
                      bridge.mex_spots(), bridge.game(), bridge.players()):
                s.sendall(line(m))
            for f in range(frames):
                if bridge.phase == "pregame" and pregame is not None:
                    chosen = not startpos or bridge.start_at
                    if due is None and f >= pregame and chosen:
                        due = f
                    if countdown is None:
                        if due is not None: s.sendall(line(bridge.start()))
                    elif due is None:
                        for m in bridge.announce("starting" if chosen else "choose"): s.sendall(line(m))
                    elif (left := countdown - (f - due) // SNAPSHOT_HZ) >= 0:
                        for m in bridge.announce("countdown", left): s.sendall(line(m))
                    else:
                        s.sendall(line(bridge.start()))
                if f % SNAPSHOT_HZ == 0:
                    s.sendall(line(msg("status", text="frame %d" % bridge.frame, frame=bridge.frame)))
                if f == frames // 2 and scene is None:  # Grundszene: Gegner geht aus der Sicht
                    bridge.units.pop(ENEMY, None)
                if f == end_after:
                    s.sendall(line(bridge.end(result)))
                for m in bridge.tick():
                    s.sendall(line(m))
                end = time.monotonic() + interval
                while (left := end - time.monotonic()) > 0:
                    if not select.select([s], [], [], left)[0]: break
                    chunk = s.recv(4096)
                    if not chunk: return
                    buf += chunk
                    while b"\n" in buf and buf.index(b"\n") <= MAX_LINE:
                        raw, buf = buf.split(b"\n", 1)
                        reply = bridge.handle(raw)
                        if reply: s.sendall(line(reply))
                    if len(buf) > MAX_LINE:
                        s.sendall(line(msg("error", code="line_too_long", text="line_too_long")))
                        return
                bridge.step(speed)
        except (BrokenPipeError, ConnectionResetError):
            return

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=47800)
    ap.add_argument("--frames", type=int, default=100)
    ap.add_argument("--interval", type=float, default=0.1)
    ap.add_argument("--scene", choices=["showcase", "battle", "skirmish", "army", "sight", "targets", "wrecks"],
                    help="picture scene, staged battle, skirmish, large group, skirmish with sight grid or with "
                         "targeted commands on Red Comet instead of the basic scene")
    ap.add_argument("--assets", help="assets-extern for terrain heights of the scenes showcase and battle")
    ap.add_argument("--speed", type=float, default=20.0, help="Elmos je Snapshot")
    ap.add_argument("--wait", type=float, default=0.0, help="Sekunden auf den lauschenden Client warten")
    ap.add_argument("--end-after", type=int, help="Spielende beim Snapshot mit diesem Index (ab 0)")
    ap.add_argument("--result", choices=["won", "lost", "draw"], default="won", help="Ausgang bei --end-after")
    ap.add_argument("--spectator", action="store_true", help="Zuschauer: keine Befehle, keine economy")
    ap.add_argument("--pregame", type=int, help="so viele Snapshots vor Spielbeginn mit Commanderwahl")
    ap.add_argument("--startpos", action="store_true",
                    help="mit --pregame: die Partie verlangt eine Startposition, Spielbeginn erst nach der Wahl")
    ap.add_argument("--countdown", type=int,
                    help="with --pregame: report the start phase and count down this many seconds before the start")
    ap.add_argument("--ally-starts", action="store_true",
                    help="hello reports where the alliances start (ally_starts)")
    a = ap.parse_args()
    if a.countdown is not None and a.pregame is None: ap.error("--countdown needs --pregame")
    if a.startpos and a.pregame is None: ap.error("--startpos braucht --pregame")
    run(a.port, a.frames, a.interval, a.speed, a.scene, a.assets, a.wait, a.end_after, a.result, a.spectator,
        a.pregame, a.startpos, a.countdown, a.ally_starts)
