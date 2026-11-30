#!/usr/bin/env python3
"""Vertragstests v8: protocol/examples und die JSON-Beispiele in PROTOCOL.md gegen die Pflichtfelder,
die Mock-Bridge gegen PROTOCOL.md (im Prozess und ueber TCP). Der Anzeigeclient wird hier nicht geprueft."""
import copy, json, os, re, socket, subprocess, sys, threading

sys.dont_write_bytecode = True
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tests"))
import mock_bridge as mb

EXAMPLES = os.path.join(ROOT, "protocol", "examples")
SPEC = open(os.path.join(ROOT, "protocol", "PROTOCOL.md"), encoding="utf-8").read()
NUM, STR, BOOL, LIST, OBJ = (int, float), str, bool, list, dict
REQUIRED = {  # aus PROTOCOL.md (zusaetzlich protocol_version und msg)
    "hello": {"engine": STR, "game": STR, "map": STR, "map_size": LIST, "my_team": NUM, "my_ally_team": NUM,
              "spectator": BOOL, "teams": LIST},
    "catalog": {"units": OBJ, "weapons": OBJ},
    "mex_spots": {"spots": LIST},
    "game": {"frame": NUM, "phase": STR, "paused": BOOL, "speed": NUM},
    "snapshot": {"frame": NUM, "units": LIST},
    "unit_created": {"frame": NUM, "unit": OBJ},
    "unit_removed": {"frame": NUM, "id": NUM},
    "events": {"frame": NUM, "events": LIST, "dropped": NUM},
    "status": {"text": STR},
    "error": {"code": STR, "text": STR},
    "command": {"id": STR, "seq": NUM, "type": STR, "units": LIST},
    "select": {"units": LIST},
    "group": {"units": LIST, "group": NUM, "add": BOOL},
    "command_descs": {"frame": NUM, "units": LIST, "commands": LIST},
    "commanders": {"open": BOOL, "options": LIST},
    "commander": {"commander": STR},
    "startbox": {"open": BOOL, "boxes": LIST, "points": LIST},
    "startpos": {"target": LIST},
    "pause": {"paused": BOOL},
    "say": {"channel": STR, "text": STR},
    "chat": {"frame": NUM, "kind": STR, "text": STR},
    "afk": {},
    "players": {"players": LIST},
    "share": {"action": STR, "team": NUM, "player": NUM},
}
PLAYER = {"player", "team", "ally_team", "name", "ai", "me", "leader", "state", "actions"}
UNIT = {"id", "defid", "team", "pos", "dir", "visibility"}
TYPE = {"human", "metal", "energy", "buildtime", "health", "footprint", "mobile", "builder", "factory",
        "extractor", "build_range", "build_options", "orders", "weapons"}
TYPE_FLAGS = ("commander", "aircraft", "transport")
COMMAND = {"move": {"target"}, "fight": {"target"}, "patrol": {"target"}, "attack": set(), "stop": set(),
           "repair": {"target_unit"}, "build": {"def", "target"}, "factory": {"def"}, "cmd": {"cmd"}}
ORDERED = ["bad_json", "bad_version", "bad_message", "no_choice", "bad_commander", "bad_id", "duplicate_id", "bad_seq", "bad_type",
           "not_running", "bad_units", "bad_target", "bad_target_unit", "bad_def", "bad_cmd", "bad_param",
           "not_own_unit", "not_capable", "bad_value", "build_blocked", "widget_error", "order_rejected"]
DESC = {"id": NUM, "name": STR, "action": STR, "type": STR, "tooltip": STR, "hidden": BOOL, "disabled": BOOL,
        "source": STR, "units": LIST}
EXTRA = ["line_too_long", "internal"]
SENSORS = {"los", "radar", "jammer", "sonar"}
SIGHT_VALUES = {c: divmod(i, 8) for i, c in enumerate(mb.SIGHT_CHARS)}  # Zeichen -> zwei Zellwerte

def check_unit(u, name):
    if UNIT - u.keys(): return ["%s: Einheit unvollstaendig" % name]
    errs = []
    if u["visibility"] not in ("own", "ally", "enemy", "radar") or len(u["pos"]) != 3:
        errs.append("%s: Einheit ungueltig" % name)
    if u["visibility"] == "radar" and (u["team"] != -1 or u["dir"] != 0 or {"hp", "build"} & u.keys()):
        errs.append("%s: Radarkontakt verraet zu viel" % name)
    if u["visibility"] != "own" and {"queue", "producing"} & u.keys():
        errs.append("%s: fremde Warteschlange" % name)
    if u["visibility"] != "own" and {"group", "idle"} & u.keys():
        errs.append("%s: fremde Gruppe" % name)
    if "group" in u and not (is_count(u["group"]) and u["group"] <= 9):
        errs.append("%s: group" % name)
    if u.get("idle", True) is not True:
        errs.append("%s: idle" % name)
    if any(not 0 <= u[k] <= 1 for k in ("hp", "build") if k in u):
        errs.append("%s: Anteil ausserhalb 0..1" % name)
    if any(set(e) != {"def", "count"} or e["count"] < 1 for e in u.get("queue", [])):
        errs.append("%s: queue" % name)
    if "producing" in u and set(u["producing"]) != {"def", "build"}:
        errs.append("%s: producing" % name)
    if "sensors" in u:
        v = u["sensors"]
        if u["visibility"] not in ("own", "ally"): errs.append("%s: fremde Sensorwerte" % name)
        if not (isinstance(v, dict) and v and set(v) <= SENSORS and all(
                isinstance(r, (int, float)) and not isinstance(r, bool) and r >= 0 for r in v.values())):
            errs.append("%s: sensors" % name)
    return errs

def is_count(v):
    return isinstance(v, int) and not isinstance(v, bool) and v >= 0

def check_sight_grid(g, map_size):
    if not (isinstance(g, dict) and is_count(g.get("cell")) and isinstance(g.get("size"), list)
            and len(g["size"]) == 2 and all(map(is_count, g["size"]))): return False
    cell = g["cell"]
    return (cell >= 64 and cell % 32 == 0 and all(1 <= n <= 128 for n in g["size"])
            and g["size"] == [-(-side // cell) for side in map_size]
            and (cell == 64 or max(map_size) > (cell - 32) * 128))

def check_sight_form(sight):
    """Form ohne Rastergroesse: Zeilennummern aufsteigend, gleich lange Zeilen aus dem Alphabet."""
    if not (isinstance(sight, dict) and isinstance(sight.get("full"), bool) and isinstance(sight.get("rows"), list)
            and sight["rows"]): return False
    if not all(isinstance(r, list) and len(r) == 2 and is_count(r[0]) and isinstance(r[1], str) and r[1]
               and set(r[1]) <= set(SIGHT_VALUES) for r in sight["rows"]): return False
    numbers = [r[0] for r in sight["rows"]]
    return numbers == sorted(set(numbers)) and numbers[-1] < 128 and len({len(r[1]) for r in sight["rows"]}) == 1 \
        and (not sight["full"] or numbers == list(range(len(numbers))))

def apply_sight(cells, sight, size):
    """Traegt eine Meldung in cells (Zeile -> Zellwerte) ein, geprueft gegen die Rastergroesse aus hello."""
    cols, rows = size
    assert check_sight_form(sight), sight
    if sight["full"]:
        assert len(sight["rows"]) == rows, len(sight["rows"])
        cells.clear()
    else:
        assert len(cells) == rows, "Differenz ohne volles Raster"
    for row, text in sight["rows"]:
        values = [v for c in text for v in SIGHT_VALUES[c]]
        assert row < rows and len(text) == (cols + 1) // 2 and not any(values[cols:]), (row, text)
        cells[row] = values[:cols]
    return cells

def check_havens(v):
    number = lambda n: isinstance(n, NUM) and not isinstance(n, bool)
    return (isinstance(v, dict) and set(v) == {"radius", "zones"} and number(v["radius"]) and v["radius"] > 0
            and isinstance(v["zones"], list) and 0 < len(v["zones"]) <= 64
            and all(isinstance(z, dict) and set(z) == {"team", "pos"} and number(z["team"]) and isinstance(z["pos"], list)
                    and len(z["pos"]) == 2 and all(map(number, z["pos"])) for z in v["zones"]))

def check_places(v, least, most):
    return (isinstance(v, list) and least <= len(v) <= most and all(isinstance(p, list) and len(p) == 2
            and all(isinstance(n, NUM) and not isinstance(n, bool) for n in p) for p in v))

def check_ferry(v):
    if not isinstance(v, dict) or not v or set(v) - {"routes", "pending", "moving"}:
        return False
    routes = v.get("routes")
    if "routes" in v and not (isinstance(routes, list) and 0 < len(routes) <= 32 and all(
            set(r) == {"path", "transports"} and check_places(r["path"], 1, 66) and is_count(r["transports"])
            for r in routes)):
        return False
    if "pending" in v and not (set(v["pending"]) == {"path"} and check_places(v["pending"]["path"], 1, 66)):
        return False
    return "moving" not in v or (set(v["moving"]) == {"links", "start"} and check_places(v["moving"]["links"], 0, 2)
                                 and isinstance(v["moving"]["start"], bool))

def check_firezones(v):
    if not isinstance(v, dict) or not v or set(v) - {"zones", "landings"}:
        return False
    zones = v.get("zones")
    if "zones" in v and not (isinstance(zones, list) and 0 < len(zones) <= 32 and all(
            set(z) == {"rect", "color", "newtons"} and len(z["rect"]) == 4 and len(z["color"]) == 3
            and all(0 <= c <= 1 for c in z["color"]) and len(z["newtons"]) <= 64 and all(map(is_count, z["newtons"]))
            for z in zones)):
        return False
    return "landings" not in v or check_places(v["landings"], 1, 32)

def check_start(msg):
    """game.start: only before the match; countdown exactly with its stage; waiting never empty."""
    v = msg["start"]
    if msg["phase"] != "pregame" or not isinstance(v, dict) or set(v) - {"stage", "countdown", "waiting"}:
        return False
    if v.get("stage") not in ("choose", "waiting", "starting", "countdown"):
        return False
    if ("countdown" in v) != (v["stage"] == "countdown") or "countdown" in v and not is_count(v["countdown"]):
        return False
    waiting = v.get("waiting")
    return "waiting" not in v or v["stage"] != "starting" and isinstance(waiting, list) and bool(waiting) and all(
        isinstance(w, dict) and set(w) == {"name", "state"} and isinstance(w["name"], str)
        and w["state"] in ("notready", "missing") for w in waiting)

def check_features(v):
    number = lambda n: isinstance(n, NUM) and not isinstance(n, bool)
    rows = v.get("res", []) if isinstance(v, dict) else []
    amount = lambda n: number(n) and n >= 0
    return (isinstance(v, dict) and set(v) - {"res"} == {"full", "add", "remove"} and isinstance(v["full"], bool)
            and isinstance(rows, list) and len(rows) <= 600
            and all(isinstance(r, list) and len(r) == 3 and is_count(r[0]) and amount(r[1]) and amount(r[2])
                    for r in rows)
            and isinstance(v["add"], list) and len(v["add"]) <= 400
            and isinstance(v["remove"], list) and all(map(is_count, v["remove"]))
            and all(isinstance(e, list) and len(e) == 6 and is_count(e[0]) and isinstance(e[1], str)
                    and re.fullmatch(r"[a-z0-9_.\-]+", e[1]) and all(map(number, e[2:])) and e[5] > 0
                    for e in v["add"]))

CHAT_KINDS = ("all", "allies", "spectators", "private", "host", "game", "console")

def check(msg, name):
    version = msg.get("protocol_version")
    errs = [] if version == 8 and not isinstance(version, bool) else ["%s: protocol_version" % name]
    kind = msg.get("msg")
    if kind not in REQUIRED: return errs + ["%s: unbekannte msg %r" % (name, kind)]
    for k, t in REQUIRED[kind].items():
        if k not in msg: errs.append("%s: fehlt %s" % (name, k))
        elif not isinstance(msg[k], t) or (t == NUM and isinstance(msg[k], bool)):
            errs.append("%s: Typ von %s" % (name, k))
    if errs: return errs
    if kind == "hello":
        if "protocol" in msg or len(msg["map_size"]) != 2: errs.append("%s: hello" % name)
        if "double_click_ms" in msg and not is_count(msg["double_click_ms"]): errs.append("%s: double_click_ms" % name)
        if any({"id", "ally_team", "color", "name", "ai"} - t.keys() for t in msg["teams"]):
            errs.append("%s: teams" % name)
        if "sight_grid" in msg and not check_sight_grid(msg["sight_grid"], msg["map_size"]):
            errs.append("%s: sight_grid" % name)
    elif kind == "catalog":
        if any(TYPE - t.keys() for t in msg["units"].values()): errs.append("%s: Einheitentyp" % name)
        for t in msg["units"].values():
            if "rank" in t and not (is_count(t["rank"]) and t["rank"] <= 3):
                errs.append("%s: rank" % name)
            if any(not isinstance(t.get(k, False), bool) for k in TYPE_FLAGS):
                errs.append("%s: Typschalter" % name)
            v = t.get("sensors")
            if "sensors" in t and not (isinstance(v, dict) and v and set(v) <= SENSORS and all(
                    isinstance(n, NUM) and not isinstance(n, bool) and n > 0 for n in v.values())):
                errs.append("%s: sensors" % name)
        if any({"type", "aoe"} - w.keys() for w in msg["weapons"].values()): errs.append("%s: Waffe" % name)
        if any({"tab", "row", "col"} - e.keys() for e in msg.get("menu", {}).values()):
            errs.append("%s: menu" % name)
    elif kind == "mex_spots":
        if any(len(s) != 4 for s in msg["spots"]): errs.append("%s: spots" % name)
    elif kind == "game":
        if msg["phase"] not in ("pregame", "running", "over"): errs.append("%s: phase" % name)
        if msg.get("result", "won") not in ("won", "lost", "draw"): errs.append("%s: result" % name)
        if "start" in msg and not check_start(msg): errs.append("%s: start" % name)
        if "havens" in msg and not check_havens(msg["havens"]): errs.append("%s: havens" % name)
        if "ferry" in msg and not check_ferry(msg["ferry"]): errs.append("%s: ferry" % name)
        if "firezones" in msg and not check_firezones(msg["firezones"]): errs.append("%s: firezones" % name)
    elif kind == "snapshot":
        for u in msg["units"]: errs += check_unit(u, name)
        if "sight" in msg and not check_sight_form(msg["sight"]): errs.append("%s: sight" % name)
        if "features" in msg and not check_features(msg["features"]): errs.append("%s: features" % name)
        if "economy" in msg and any({"current", "storage", "income", "expense", "pull"} - msg["economy"].get(r, {}).keys()
                                    for r in ("metal", "energy")):
            errs.append("%s: economy" % name)
    elif kind == "unit_created":
        errs += check_unit(msg["unit"], name)
    elif kind == "unit_removed":
        if msg.get("reason", "destroyed") != "destroyed": errs.append("%s: reason" % name)
    elif kind == "events":
        if len(msg["events"]) > 256 or any(
                {"k", "pos", "weapon"} - e.keys() or e["k"] not in ("muzzle", "impact") for e in msg["events"]):
            errs.append("%s: events" % name)
    elif kind == "status" and msg["text"] == "accepted":
        # units nur, wenn die Bridge selbst ausgab; bei Uebernahme durch ein Widget nur offered.
        counts = {"engine": {"units"}, "widget": {"offered"}}.get(msg.get("via"))
        if "command_id" not in msg or counts is None or {"units", "offered"} & msg.keys() != counts:
            errs.append("%s: accepted unvollstaendig" % name)
    elif kind == "command_descs":
        for c in msg["commands"]:
            if any(k not in c or not isinstance(c[k], t) for k, t in DESC.items()):
                errs.append("%s: Befehl unvollstaendig" % name)
            elif c["source"] not in ("unit", "widget") or c["id"] < 0 or not set(c["units"]) <= set(msg["units"]):
                errs.append("%s: Befehl ungueltig" % name)
            elif "states" in c and not ({"value", "mixed"} <= c.keys() and 0 <= c["value"] < len(c["states"])):
                errs.append("%s: Zustand" % name)
    elif kind == "commanders":
        options = msg["options"]
        if any(not isinstance(o, dict) or any(not isinstance(o.get(k), str) for k in ("id", "name", "def", "chassis"))
               or not o["id"] or not o["def"] for o in options):
            errs.append("%s: Commander unvollstaendig" % name)
        else:
            ids = [o["id"] for o in options]
            if ids != sorted(set(ids)) or bool(ids) != msg["open"]: errs.append("%s: options" % name)
            if any(k in msg and msg[k] not in ids for k in ("default", "chosen")):
                errs.append("%s: default/chosen" % name)
    elif kind == "startbox":
        pairs = lambda v: isinstance(v, list) and all(
            isinstance(c, list) and len(c) == 2 and all(isinstance(n, NUM) and not isinstance(n, bool) for n in c)
            for c in v)
        if not all(pairs(box) and len(box) >= 3 for box in msg["boxes"]) or not pairs(msg["points"]):
            errs.append("%s: Flaeche" % name)
        if "chosen" in msg and len(msg["chosen"]) != 3: errs.append("%s: chosen" % name)
        if not msg["open"] and (msg["boxes"] or msg["points"] or "chosen" in msg):
            errs.append("%s: geschlossen mit Inhalt" % name)
    elif kind == "startpos":
        if len(msg["target"]) != 3: errs.append("%s: target" % name)
    elif kind == "say":
        if msg["channel"] not in ("all", "allies") or not msg["text"]: errs.append("%s: say" % name)
    elif kind == "players":
        for row in msg["players"]:
            if PLAYER - row.keys() or row["state"] not in ("", "dead", "waiting", "lagging", "afk") \
                    or set(row["actions"]) - set(mb.SHARE_ACTIONS) or len(row["name"].encode()) > 64:
                errs.append("%s: players" % name)
    elif kind == "share":
        action = msg["action"]
        if action not in mb.SHARE_ACTIONS or (action in ("metal", "energy")) != ("amount" in msg) \
                or (action == "units") != bool(msg.get("units")):
            errs.append("%s: share" % name)
    elif kind == "chat":
        if msg["kind"] not in CHAT_KINDS or not msg["text"] or re.search(r"[\x00-\x1f\x7f]", msg["text"]) \
                or ("name" in msg) != ("spectator" in msg):
            errs.append("%s: chat" % name)
    elif kind == "error":
        if msg["code"] not in ORDERED + EXTRA: errs.append("%s: code" % name)
    elif kind == "command":
        t = msg["type"]
        if t not in COMMAND or COMMAND[t] - msg.keys(): errs.append("%s: command" % name)
        elif t == "attack" and ("target" in msg) == ("target_unit" in msg): errs.append("%s: attack" % name)
        elif "target" in msg and len(msg["target"]) != 3: errs.append("%s: target" % name)
    return errs

def examples():
    files = sorted(f for f in os.listdir(EXAMPLES) if f.endswith(".json"))
    return {f[:-5]: json.loads(open(os.path.join(EXAMPLES, f), encoding="utf-8").read()) for f in files}

def test_examples():
    all_ = examples()
    for name, m in all_.items():
        assert name == m["msg"] or name.startswith(m["msg"] + "_"), name
        assert not check(m, name), check(m, name)
    assert {m["msg"] for m in all_.values()} == set(REQUIRED)
    assert {m["type"] for m in all_.values() if m["msg"] == "command"} == set(COMMAND)

def test_examples_match_mock():
    all_, b = examples(), mb.create("skirmish")
    for name, m in (("hello", b.hello()), ("catalog", b.catalog()), ("mex_spots", b.mex_spots()),
                    ("game", b.game()), ("snapshot", b.tick()[-1])):
        assert all_[name] == json.loads(mb.line(m)), name
    ally = mb.create("skirmish")
    ally.ally_ai = True
    assert all_["players"] == json.loads(mb.line(ally.players()))
    b.step(20)
    assert all_["events"] == json.loads(mb.line(b.tick()[-1]))
    assert all_["game_over"] == mb.create("skirmish").end("won")
    b = mb.create("skirmish")
    assert all_["command_descs"] == json.loads(mb.line(b.handle(mb.line(all_["select"]))))
    b = mb.create("skirmish").pregame()
    assert all_["commanders"] == json.loads(mb.line(b.commanders()))
    assert b.handle(mb.line(all_["commander"])) is None and b.chosen == all_["commander"]["commander"]
    b = mb.create("skirmish")
    b.ally_starts = mb.ALLY_STARTS
    assert all_["hello_starts"] == json.loads(mb.line(b.hello()))
    b = mb.create("sight")
    assert all_["hello_sight"] == json.loads(mb.line(b.hello()))
    assert sight_diff(b) == all_["snapshot_sight"]
    b = mb.create("wrecks")
    assert all_["snapshot_features"] == json.loads(mb.line(b.tick()[-1]))
    assert b.tick()[-1]["features"] == {"full": False, "add": [], "remove": [502]}
    assert "features" not in b.tick()[-1]

def sight_diff(b):
    """Erste Meldung mit geaenderten Zeilen der Szene sight (Beispiel snapshot_sight)."""
    b.tick()
    for _ in range(mb.SIGHT_TICKS):
        b.step(20)
        m = next(m for m in b.tick() if m["msg"] == "snapshot")
        if "sight" in m: return json.loads(mb.line(m))

def test_command_examples_accepted():
    """Alle Befehlsbeispiele werden in seq-Reihenfolge von der Szene skirmish angenommen."""
    all_, b = examples(), mb.create("skirmish")
    commands = sorted((m for m in all_.values() if m["msg"] == "command"), key=lambda m: m["seq"])
    for c in commands:
        r = b.handle(mb.line(c))
        assert r.get("text") == "accepted" and r["units"] == len(c["units"]) and "skipped" not in r, (c, r)
        assert r["via"] == "engine", r
        assert not check(r, c["type"]), r
        if c["type"] == "build": assert r == all_["status_accepted"], r

def test_spec_examples():
    blocks = re.findall(r"```json\n(.*?)```", SPEC, re.S)
    lines = [json.loads(x) for block in blocks for x in block.splitlines()]
    assert len(lines) >= 12
    for m in lines: assert not check(m, "PROTOCOL.md"), (check(m, "PROTOCOL.md"), m)

def test_spec_codes_and_types():
    table = SPEC.split("## Error codes")[1].split("## Examples")[0]
    assert re.findall(r"^\| `(\w+)` \|", table, re.M) == ORDERED
    assert all("`%s`" % c in table for c in EXTRA)
    commands = SPEC.split("## Message client to bridge")[1].split("## Rules")[0]
    assert set(re.findall(r"^\| `(\w+)` \|", commands, re.M)) - {"type"} == set(COMMAND) == set(mb.COMMANDS)

def test_check_rejects_features():
    msg = examples()["snapshot_features"]
    good, entry = msg["features"], msg["features"]["add"][0]
    assert not check(msg, "x")
    for bad in (dict(good, full=1), dict(good, remove=[-1]), dict(good, add=[entry[:5]]),
                dict(good, add=[[entry[0], "A/b"] + entry[2:]]), dict(good, add=[entry] * 401),
                dict(good, res=[[1, 2]]), dict(good, res=[[1, -1, 0]]), dict(good, res=[[1, 0, 0]] * 601),
                {k: v for k, v in good.items() if k != "remove"}):
        assert check(dict(msg, features=bad), "x"), bad

def test_check_rejects():  # Negativ: die Pruefung greift wirklich
    snap = examples()["snapshot"]
    radar = {"id": 1, "defid": "", "team": -1, "pos": [0, 0, 0], "dir": 0.0, "visibility": "radar"}
    bad = [{"protocol_version": 8, "msg": "hello", "engine": "x"},
           {"msg": "status", "text": "a"},
           {"protocol_version": 1, "msg": "status", "text": "a"},
           {**snap, "units": [{"id": 1}]},
           {**snap, "units": [{**radar, "hp": 1.0}]},
           {**snap, "units": [{**radar, "visibility": "enemy", "queue": []}]},
           {**examples()["command_attack"], "target": [1, 2, 3]},
           {**examples()["command_move"], "units": 101},
           {**examples()["status_accepted"], "via": "widget"},
           {k: v for k, v in examples()["status_accepted"].items() if k != "via"},
           {**examples()["command_descs"], "units": []},
           {k: v for k, v in examples()["command_cmd"].items() if k != "cmd"}]
    hello, catalog = examples()["hello_sight"], examples()["catalog"]
    wahl = examples()["commanders"]
    first = wahl["options"][0]
    bad += [{k: v for k, v in wahl.items() if k != "options"}, {**wahl, "open": False},
            {**wahl, "options": []}, {**wahl, "options": [{**first, "def": ""}]},
            {**wahl, "options": [{k: v for k, v in first.items() if k != "name"}]},
            {**wahl, "options": wahl["options"][::-1]}, {**wahl, "chosen": "dyntrainer_knight"},
            {**wahl, "default": 1}, {**examples()["commander"], "commander": 7},
            {**examples()["group"], "add": 1}, {**examples()["group"], "group": "1"},
            {k: v for k, v in examples()["group"].items() if k != "add"}]
    bad += [{**catalog, "units": {"shieldraid": {**catalog["units"]["shieldraid"], key: value}}}
            for key, value in (("rank", 4), ("rank", "1"), ("commander", 1), ("aircraft", "ja"))]
    own_unit = {**{k: v for k, v in examples()["snapshot"]["units"][0].items() if k != "idle"}, "visibility": "own"}
    assert not check({**examples()["snapshot"], "units": [{**own_unit, "group": 9, "idle": True}]}, "x")
    bad += [{**snap, "units": [{**own_unit, key: value}]} for key, value in (("group", 10), ("group", -1),
            ("idle", False))]
    bad += [{**snap, "units": [{**own_unit, "visibility": "ally", **extra}]} for extra in (
            {"group": 1}, {"idle": True})]
    bad += [{**hello, "sight_grid": g} for g in (
        {"cell": 64}, {"cell": 32, "size": [192, 128]}, {"cell": 96, "size": [64, 43]},
        {"cell": 64, "size": [96, 65]})]
    bad += [{**catalog, "units": {"shieldraid": {**catalog["units"]["shieldraid"], "sensors": v}}} for v in (
        {}, {"los": 0}, {"sight": 560}, {"los": "560"})]
    bad += [{**snap, "sight": v} for v in (
        {"rows": [[0, "AA"]]}, {"rows": [], "full": False}, {"rows": [[0, "A="]], "full": False},
        {"rows": [[1, "AA"], [0, "AA"]], "full": False}, {"rows": [[0, "AA"], [0, "AA"]], "full": False},
        {"rows": [[1, "AA"]], "full": True}, {"rows": [[0, "AA"], [1, "A"]], "full": False},
        {"rows": [[128, "AA"]], "full": False})]
    assert not check({**hello, "double_click_ms": 200}, "x")
    bad += [{**hello, "double_click_ms": v} for v in (-1, 1.5, "200", True)]
    own = next(u for u in snap["units"] if u["visibility"] == "own")
    enemy = {**{k: v for k, v in own.items() if k not in ("queue", "group", "idle")}, "visibility": "enemy"}
    bad += [{**snap, "units": [u]} for u in (
        {**enemy, "sensors": {"radar": 1800}}, {**radar, "sensors": {"radar": 1800}},
        *({**own, "sensors": v} for v in ({}, {"sight": 1}, {"radar": -1}, {"radar": "1800"}, {"radar": True},
                                          [1800])))]
    unit = {k: v for k, v in own.items() if k not in ("queue", "producing", "group", "idle")}
    for good in ({"radar": 1800}, {"los": 0, "sonar": 12.5}):
        for vis in ("own", "ally"):
            assert not check({**snap, "units": [{**unit, "visibility": vis, "sensors": good}]}, "x"), (vis, good)
    assert not check({**snap, "units": [enemy]}, "x")  # Gegenstueck: erst sensors macht ihn ungueltig
    for m in bad: assert check(m, "x"), m

# ---- Sichtraster

def uncovered(b, cells, cell):
    """Gesetzte Bits ohne Abdeckung durch eine Einheit der eigenen Allianz und fehlende Bits mit Abdeckung.
    Rechnet unabhaengig vom Mock ueber alle Zellen."""
    team_of = {t["id"]: t["ally_team"] for t in b.hello()["teams"]}
    mine = b.hello()["my_ally_team"]
    own = [(u["pos"], {**b.types[u["defid"]].get("sensors", {}), **u.get("runtime", {})}) for u in b.units.values()
           if u["visibility"] in ("own", "ally") and team_of.get(u["team"]) == mine]
    wrong = []
    for row, values in cells.items():
        for col, value in enumerate(values):
            x, z = (col + 0.5) * cell, (row + 0.5) * cell
            want = 0
            for name, bit in (("los", 1), ("radar", 2), ("jammer", 4)):
                if any((x - p[0]) ** 2 + (z - p[2]) ** 2 <= s.get(name, -1) ** 2 for p, s in own if s.get(name)):
                    want |= bit
            if value != want: wrong.append((col, row, value, want))
    return wrong

def test_mock_sight_rules():
    """Keine Zelle ohne Abdeckung der eigenen Allianz; volles Raster einmal, dann nur geaenderte Zeilen,
    hoechstens jede dritte Meldung."""
    for spectator in (False, True):
        b = mb.create("sight", spectator=spectator)
        grid = b.hello()["sight_grid"]
        assert grid == {"cell": 64, "size": [96, 64]}
        cells, sent = {}, []
        for i in range(40):
            snap = next(m for m in b.tick() if m["msg"] == "snapshot")
            assert not check(snap, "mock"), check(snap, "mock")
            if "sight" in snap:
                before = {k: list(v) for k, v in cells.items()}
                apply_sight(cells, snap["sight"], grid["size"])
                assert snap["sight"]["full"] == (not sent)
                assert not sent or all(before[row] != cells[row] for row, _ in snap["sight"]["rows"])
                assert not uncovered(b, cells, grid["cell"]), uncovered(b, cells, grid["cell"])[:5]
                sent.append((i, len(snap["sight"]["rows"])))
            b.step(20)
        assert sent[0] == (0, 64) and len(sent) > 5, sent
        assert all(b2[0] - a[0] >= mb.SIGHT_TICKS and b2[1] < 64 for a, b2 in zip(sent, sent[1:])), sent
        values = {v for row in cells.values() for v in row}
        assert 0 in values and all(any(v & bit for v in values) for bit in (1, 2, 4)), values
        # Gegner (Sicht- und Radarkontakte) tragen nichts bei: ohne sie dasselbe Raster.
        full = b.sight_rows()
        for uid in [i for i, u in b.units.items() if u["visibility"] in ("enemy", "radar")]: del b.units[uid]
        assert b.sight_rows() == full

def test_mock_sight_check_rejects():  # Negativ: die Regelpruefung findet fremde Abdeckung
    b = mb.create("sight")
    size, cell = b.hello()["sight_grid"]["size"], b.hello()["sight_grid"]["cell"]
    snap = next(m for m in b.tick() if m["msg"] == "snapshot")
    cells = apply_sight({}, snap["sight"], size)
    leak = {k: list(v) for k, v in cells.items()}
    leak[int(1900 // cell)][int(2048 // cell)] |= 1  # Sicht am Standort eines Gegners
    assert uncovered(b, leak, cell)
    b.units[mb.ENEMY]["visibility"] = "own"  # Fehler im Mock: Gegner zaehlt als eigene Quelle
    foreign = apply_sight({}, {"full": True, "rows": [[i, t] for i, t in enumerate(b.sight_rows())]}, size)
    assert uncovered(b, foreign, cell)
    for bad in ({"full": False, "rows": [[0, "A" * 48]]}, {"full": True, "rows": [[0, "A" * 48]]}):
        try:
            apply_sight({}, bad, size)
        except AssertionError:
            continue
        raise AssertionError(bad)

def test_mock_sensor_values():
    """sensors nur fuer die eigene Allianz und nur abweichende Werte; jeder Eintrag ist vollstaendig,
    eine entfallene Abweichung fehlt ab dem naechsten Snapshot."""
    for spectator in (False, True):
        b = mb.create("sight", spectator=spectator)
        for uid in (233, 234): b.units[uid]["runtime"] = {"radar": 1800}  # Radarkontakte
        b.units[312]["runtime"] = {"los": 560, "radar": 0}                # wie Katalog bzw. wie "keins"
        b.units[313]["runtime"] = {"los": 0, "jammer": 300}               # 0 statt 560, Sensor dazu
        def reported(expect_created=()):
            out = b.tick()
            for m in out: assert not check(m, "mock"), check(m, "mock")
            snap = next(m for m in out if m["msg"] == "snapshot")
            seen = {u["id"]: u for u in snap["units"]}
            assert {seen[i]["visibility"] for i in (mb.ENEMY, 233, 234)} == {"enemy", "radar"}
            created = [m["unit"] for m in out if m["msg"] == "unit_created"]
            assert {u["id"] for u in created} >= set(expect_created)
            assert all(u == seen[u["id"]] for u in created)
            return {i: u["sensors"] for i, u in seen.items() if "sensors" in u}
        both = {"los": 0, "jammer": 300}
        assert reported((mb.OWN, 313)) == {mb.OWN: {"radar": 1800}, 313: both}
        del b.units[313]["runtime"]["los"]  # ein Wert entfaellt
        assert reported() == {mb.OWN: {"radar": 1800}, 313: {"jammer": 300}}
        b.units[313]["runtime"] = {}        # alle entfallen
        del b.units[mb.OWN]["runtime"]
        assert reported() == {}
        b.units[mb.ENEMY]["runtime"] = {"los": 1}
        assert reported() == {}

def test_mock_sight_grid_sizes():
    assert mb.sight_grid((6144, 4096)) == (64, 96, 64)
    assert mb.sight_grid((8192, 8192)) == (64, 128, 128)
    assert mb.sight_grid((8704, 4096)) == (96, 91, 43)
    assert mb.sight_grid((16384, 16384)) == (128, 128, 128)
    for size in ((6144, 4096), (8704, 4096), (16384, 512)):
        cell, cols, rows = mb.sight_grid(size)
        assert check_sight_grid({"cell": cell, "size": [cols, rows]}, size), size

# ---- Befehle und Fehlercodes im Prozess

def command(cid, seq, kind="move", units=(312,), /, **fields):
    m = {"protocol_version": 8, "msg": "command", "id": cid, "seq": seq, "type": kind, "units": list(units)}
    if kind in ("move", "fight", "patrol"): m["target"] = [1400.0, 50.0, 2900.0]
    m.update(fields)
    return json.dumps({k: v for k, v in m.items() if v is not None}).encode()

class Session:
    def __init__(self, scene="skirmish", **kw):
        self.b, self.n = mb.create(scene, **kw), 0
        self.seen = []
        self.tick()

    def ask(self, kind="move", units=(312,), /, **fields):
        self.n += 1
        r = self.b.handle(command("c%d" % self.n, self.n, kind, units, **fields))
        assert not check(r, "mock"), check(r, "mock")
        return r

    def ok(self, kind="move", units=(312,), /, **fields):
        r = self.ask(kind, units, **fields)
        assert r.get("text") == "accepted", r
        return r

    def tick(self, steps=0):
        for _ in range(steps):
            self.b.step(20)
            self.tick()
        for m in self.b.tick():
            assert not check(m, "mock"), (check(m, "mock"), m)
            self.seen.append(json.loads(mb.line(m)))

    def unit(self, uid):
        snap = [m for m in self.seen if m["msg"] == "snapshot"][-1]
        return next((u for u in snap["units"] if u["id"] == uid), None)

    def of(self, kind):
        return [m for m in self.seen if m["msg"] == kind]

def test_error_codes():
    build = {"def": "staticmex", "target": [1888, 80, 2240]}
    cases = [  # je Fall genau eine verletzte Regel
        ("bad_type", "move2", [312], {}),
        ("bad_units", "stop", [], {}),
        ("bad_units", "stop", range(257), {}),
        ("bad_units", "stop", [312, 312], {}),
        ("bad_units", "stop", [1.5], {}),
        ("bad_units", "stop", [-1], {}),
        ("bad_units", "stop", ["312"], {}),
        ("bad_units", "stop", [True], {}),
        ("bad_units", "stop", [312], {"units": 312}),
        ("bad_units", "stop", [312], {"units": None}),
        ("bad_target", "move", [312], {"target": None}),
        ("bad_target", "fight", [312], {"target": [1, 2]}),
        ("bad_target", "patrol", [312], {"target": [-1, 0, 0]}),
        ("bad_target", "move", [312], {"target": [0, 0, 4097]}),
        ("bad_target", "move", [312], {"target": [6145, 0, 0]}),
        ("bad_target", "build", [101], {"def": "staticmex"}),
        ("bad_target", "attack", [312], {}),
        ("bad_target", "attack", [312], {"target": [1, 2, 3], "target_unit": 205}),
        ("bad_target_unit", "attack", [312], {"target_unit": 101}),
        ("bad_target_unit", "attack", [312], {"target_unit": 999}),
        ("bad_target_unit", "attack", [312], {"target_unit": 205.5}),
        ("bad_target_unit", "repair", [110], {"target_unit": 205}),
        ("bad_target_unit", "repair", [110], {}),
        ("bad_def", "build", [101], {**build, "def": "nix"}),
        ("bad_def", "factory", [140], {}),
        ("bad_def", "factory", [140], {"def": 5}),
        ("bad_param", "stop", [312], {"queue": 1}),
        ("bad_param", "move", [312], {"target": [1, 2, 3], "right": 1}),
        ("bad_param", "repair", [110], {"target_unit": 101, "right": "ja"}),
        ("bad_param", "build", [101], {**build, "facing": 4}),
        ("bad_param", "build", [101], {**build, "facing": True}),
        ("bad_param", "factory", [140], {"def": "shieldraid", "count": 0}),
        ("bad_param", "factory", [140], {"def": "shieldraid", "count": 101}),
        ("bad_param", "factory", [140], {"def": "shieldraid", "remove": "ja"}),
        ("bad_param", "factory", [140], {"def": "shieldraid", "front": 1}),
        ("bad_param", "factory", [140], {"def": "shieldraid", "behind": 1}),
        ("bad_param", "factory", [140], {"def": "shieldraid", "behind": True, "front": True}),
        ("bad_param", "factory", [140], {"def": "shieldraid", "behind": True, "remove": True}),
        ("not_own_unit", "stop", [205], {}),
        ("not_own_unit", "stop", [233, 999], {}),
        ("not_capable", "attack", [110, 205], {"target_unit": 205}),
        ("not_capable", "move", [151], {}),
        ("not_capable", "repair", [312], {"target_unit": 151}),
        ("not_capable", "build", [312], build),
        ("not_capable", "build", [140], {"def": "shieldraid", "target": [1888, 80, 2240]}),
        ("not_capable", "build", [101], {**build, "def": "shieldraid"}),
        ("not_capable", "factory", [101], {"def": "staticmex"}),
        ("not_capable", "factory", [140], {"def": "staticmex"}),
        ("build_blocked", "build", [101], {**build, "target": [1024, 95, 768]}),
        ("build_blocked", "build", [101], {**build, "target": [8, 0, 8]}),
        ("order_rejected", "stop", [312], {"mock_fail": "order_rejected"}),
        ("internal", "stop", [312], {"mock_fail": "internal"}),
        ("widget_error", "cmd", [101], {"cmd": 10001, "mock_fail": "widget_error"}),
        ("bad_cmd", "cmd", [101], {}),
        ("bad_cmd", "cmd", [101], {"cmd": -1}),
        ("bad_cmd", "cmd", [101], {"cmd": 2 ** 31}),
        ("bad_cmd", "cmd", [101], {"cmd": 1.5}),
        ("bad_cmd", "cmd", [101], {"cmd": "34220"}),
        ("bad_param", "cmd", [101], {"cmd": 34220, "params": 1}),
        ("bad_param", "cmd", [101], {"cmd": 34220, "params": ["1"]}),
        ("bad_param", "cmd", [101], {"cmd": 34220, "params": [True]}),
        ("bad_param", "cmd", [101], {"cmd": 34220, "params": [0] * 9}),
        ("bad_param", "cmd", [101], {"cmd": 34220, "params": [1], "right": 1}),
        ("not_capable", "cmd", [312], {"cmd": 34220, "params": [1]}),
        ("not_capable", "cmd", [101], {"cmd": 4711}),
        ("not_own_unit", "cmd", [205], {"cmd": 34220, "params": [1]}),
        ("bad_value", "cmd", [101], {"cmd": 34220}),
        ("bad_value", "cmd", [101], {"cmd": 34220, "params": [3]}),
        ("bad_value", "cmd", [101], {"cmd": 34220, "params": [-1]}),
        ("bad_value", "cmd", [101], {"cmd": 34220, "params": [0.5]}),
        ("bad_value", "cmd", [101], {"cmd": 34220, "params": [1, 1]}),
        ("bad_value", "cmd", [101], {"cmd": 34220, "params": [1], "right": True}),
        ("bad_target_unit", "cmd", [312], {"cmd": 20, "params": [999]}),
    ]
    s = Session()
    seen = set()
    for code, kind, units, fields in cases:
        before = json.dumps([s.b.units, s.b.orders, list(s.b.states.items())], sort_keys=True)
        r = s.ask(kind, units, **fields)
        assert r["msg"] == "error" and r["code"] == code, (code, kind, units, fields, r)
        assert ("command_id" in r) == (code != "internal"), r
        assert json.dumps([s.b.units, s.b.orders, list(s.b.states.items())], sort_keys=True) == before, \
            ("abgelehnt, aber veraendert", code)
        seen.add(code)
    good = command("x", 1000)
    envelope = [("bad_json", b"{kaputt"), ("bad_json", b"[1]"), ("bad_json", b'{"seq":NaN}'), ("bad_json", b"[" * 4000),
                ("bad_version", good.replace(b'"protocol_version": 8', b'"protocol_version": 5')),
                ("bad_version", good.replace(b'"protocol_version": 8', b'"protocol_version": true')),
                ("bad_message", good.replace(b'"msg": "command"', b'"msg": "status"')),
                ("bad_id", command("a b", 1000)), ("bad_id", command("x" * 65, 1000)),
                ("duplicate_id", command("c1", 1000)), ("bad_seq", command("y", 1)),
                ("bad_seq", command("z", 1000.5)), ("bad_seq", good.replace(b'"seq": 1000', b'"seq": 1e999'))]
    for code, raw in envelope:
        r = s.b.handle(raw)
        assert r["msg"] == "error" and r["code"] == code, (raw[:80], r)
        seen.add(code)
    assert s.b.handle(good)["msg"] == "status"  # Gegenprobe: die Vorlage selbst ist gueltig
    for code, b, wanted in (("no_choice", s.b, "dyntrainer_recon"),
                            ("no_choice", mb.create("skirmish", spectator=True).pregame(), "dyntrainer_recon"),
                            ("bad_commander", mb.create("skirmish").pregame(), "dyntrainer_knight"),
                            ("bad_commander", mb.create("skirmish").pregame(), None)):
        r = b.handle(choose(wanted))
        assert r["msg"] == "error" and r["code"] == code and "command_id" not in r, (code, wanted, r)
        assert b.chosen is None and not check(r, "mock"), (code, wanted, b.chosen)
        seen.add(code)
    assert seen | {"not_running", "line_too_long"} == set(ORDERED + EXTRA)

def test_error_order():
    """Jede Zeile verletzt zwei benachbarte Regeln; gemeldet wird die fruehere."""
    s = Session()
    s.ok("stop")  # verbraucht id c1, seq 1
    def code(**change):
        m = json.loads(command("n%d" % code.n, 100 + code.n))
        code.n += 1
        m.update(change)
        return s.b.handle(mb.line(m))["code"]
    code.n = 0
    bad = {"def": "nix", "facing": 9, "type": "build", "units": [101]}
    assert code(protocol_version=2, msg="x") == "bad_version"
    assert code(msg="x", id="a b") == "bad_message"
    assert code(msg="commander", commander="x") == "no_choice"
    assert mb.create("skirmish").pregame().handle(choose("x"))["code"] == "bad_commander"
    assert mb.create("skirmish").pregame().handle(choose("x", protocol_version=2))["code"] == "bad_version"
    assert code(id="a b", seq=0) == "bad_id"
    assert code(id="c1", seq=0) == "duplicate_id"
    assert code(seq=0, type="x") == "bad_seq"
    s.b.phase = "pregame"
    assert code(type="x") == "bad_type"
    assert code(units=[]) == "not_running"
    s.b.phase = "running"
    assert code(units=[], target=None) == "bad_units"
    assert code(type="attack", target=None, target_unit=None) == "bad_target"
    assert code(**{**bad, "type": "repair", "target_unit": 999}) == "bad_target_unit"
    assert code(**{**bad, "target": None}) == "bad_target"
    assert code(**bad) == "bad_def"
    assert code(**{**bad, "def": "staticmex", "units": [205]}) == "bad_param"
    assert code(type="cmd", cmd=None, params="x") == "bad_cmd"
    assert code(type="cmd", cmd=34220, params="x", units=[205]) == "bad_param"
    assert code(type="cmd", cmd=34220, params=[9], units=[312]) == "not_capable"
    fail = {"type": "cmd", "cmd": 34220, "units": [101], "mock_fail": "widget_error"}
    assert code(**fail, params=[9]) == "bad_value"
    assert code(**fail, params=[1]) == "widget_error"
    assert code(units=[205, 151]) == "not_capable"
    assert code(units=[205]) == "not_own_unit"
    blocked = {"type": "build", "def": "staticmex", "target": [1024, 95, 768], "mock_fail": "order_rejected"}
    assert code(**blocked, units=[312]) == "not_capable"
    assert code(**blocked, units=[101]) == "build_blocked"

def choose(commander, **change):
    m = {"protocol_version": 8, "msg": "commander", "commander": commander, **change}
    return mb.line({k: v for k, v in m.items() if v is not None})

def test_commander_choice():
    """Wahl vor Spielbeginn: gemeldet bei Aenderung, bestaetigt in chosen, danach geschlossen."""
    for wanted, base in (("dyntrainer_recon", "dyntrainer_recon_base"), (None, "dyntrainer_strike_base")):
        b = mb.create("skirmish").pregame()
        s = Session.__new__(Session)
        s.b, s.n, s.seen = b, 0, []
        s.tick()
        first = s.of("commanders")
        assert len(first) == 1 and first[0]["open"] and "chosen" not in first[0], first
        assert [o["id"] for o in first[0]["options"]] == [
            "dyntrainer_assault", "dyntrainer_recon", "dyntrainer_strike", "dyntrainer_support"]
        assert not s.unit(101) and b.game()["phase"] == "pregame"
        assert all(o["def"] in b.catalog()["units"] for o in first[0]["options"])
        s.tick(3)
        assert len(s.of("commanders")) == 1 and b.frame == 0  # unveraendert: keine zweite Meldung
        if wanted:
            assert b.handle(choose(wanted)) is None
            s.tick()
            assert s.of("commanders")[-1]["chosen"] == wanted and len(s.of("commanders")) == 2
        assert b.start()["phase"] == "running"
        s.tick(1)
        assert s.of("commanders")[-1] == {"protocol_version": 8, "msg": "commanders", "open": False, "options": []}
        assert s.unit(101)["defid"] == base, s.unit(101)
        count = len(s.of("commanders"))
        assert b.handle(choose("dyntrainer_support"))["code"] == "no_choice"
        s.tick(1)
        assert len(s.of("commanders")) == count and s.unit(101)["defid"] == base
    for b in (mb.create("skirmish"), mb.create("skirmish", spectator=True).pregame()):
        assert b.commanders_change() == []  # nie eine offene Wahl: keine Meldung

def startpos(target, **change):
    m = {"protocol_version": 8, "msg": "startpos", "target": target, **change}
    return mb.line(m)

def pause(paused, **change):
    m = {"protocol_version": 8, "msg": "pause", "paused": paused, **change}
    return mb.line(m)

def refused(b, raw, code):
    before = (b.start_at, b.paused)
    r = b.handle(raw)
    assert r and r["msg"] == "error" and r["code"] == code and "command_id" not in r, (raw, code, r)
    assert not check(r, "mock") and (b.start_at, b.paused) == before, (raw, r)

def test_start_position():
    """Startposition: gemeldet bei Aenderung, ausserhalb der Flaeche still verworfen, danach geschlossen."""
    all_ = examples()
    b = mb.create("skirmish").pregame(startpos=True)
    s = Session.__new__(Session)
    s.b, s.n, s.seen = b, 0, []
    s.tick()
    first = s.of("startbox")
    assert len(first) == 1 and first[0]["open"] and "chosen" not in first[0], first
    assert first[0]["boxes"] == all_["startbox"]["boxes"] and first[0]["points"] == all_["startbox"]["points"]
    for target in ([-1, 0, 5], [5, 0, 4097], [6145, 0, 5], [5, 5], "x", None, [True, 0, 5]):
        refused(b, startpos(target), "bad_target")
    assert b.handle(startpos([3000, 0, 3000])) is None  # auf der Karte, ausserhalb der Flaeche
    s.tick()
    assert len(s.of("startbox")) == 1 and b.start_at is None
    assert b.handle(mb.line(all_["startpos"])) is None
    s.tick()
    assert s.of("startbox")[-1] == all_["startbox"], s.of("startbox")[-1]
    assert b.handle(mb.line(all_["startpos"])) is None  # Wiederholung: keine zweite Meldung
    s.tick(2)
    assert len(s.of("startbox")) == 2
    assert b.handle(startpos([800, 0, 2000])) is None  # neu waehlen
    s.tick()
    assert s.of("startbox")[-1]["chosen"] == [800, 50.0, 2000] and len(s.of("startbox")) == 3
    assert b.handle(choose("dyntrainer_recon")) is None  # beide Wahlen nebeneinander
    b.start()
    s.tick(2)
    assert s.of("startbox")[-1] == {"protocol_version": 8, "msg": "startbox", "open": False, "boxes": [], "points": []}
    assert len(s.of("startbox")) == 4 and s.unit(101)["pos"] == [800, 50.0, 2000], s.unit(101)
    refused(b, startpos([800, 0, 2000]), "no_choice")
    for other in (mb.create("skirmish"), mb.create("skirmish").pregame(),
                  mb.create("skirmish", spectator=True).pregame(startpos=True)):
        assert other.startbox_change() == []  # Partie verlangt keine bzw. nicht waehlbar: keine Meldung
        refused(other, startpos([800, 0, 2000]), "no_choice")
    refused(mb.create("skirmish"), startpos("x"), "no_choice")  # Reihenfolge: Wahl vor target

def test_start_phase():
    """game.start: reported on change before the match, gone with the match; invalid forms are rejected."""
    b = mb.create("skirmish").pregame()
    assert "start" not in b.game()
    waiting = [{"name": "anna", "state": "notready"}, {"name": "bert", "state": "missing"}]
    sent = []
    for args in (("choose", None, waiting), ("starting",), ("countdown", 12), ("countdown", 12), ("countdown", 0)):
        sent += b.announce(*args)
    assert [m["start"]["stage"] for m in sent] == ["choose", "starting", "countdown", "countdown"], sent
    assert sent[0]["start"]["waiting"] == waiting and sent[-1]["start"] == {"stage": "countdown", "countdown": 0}
    for m in sent:
        assert not check(m, "mock"), m
    assert "start" not in b.start() and "start" not in b.end("won")
    good = sent[2]
    for start in ({}, {"stage": "soon"}, {"stage": "countdown"}, {"stage": "countdown", "countdown": -1},
                  {"stage": "countdown", "countdown": 1.5}, {"stage": "waiting", "countdown": 3},
                  {"stage": "waiting", "waiting": []}, {"stage": "starting", "waiting": waiting},
                  {"stage": "choose", "waiting": [{"name": "anna", "state": "ready"}]},
                  {"stage": "waiting", "label": "x"}, "countdown"):
        assert check({**good, "start": start}, "bad") == ["bad: start"], start
    assert check({**good, "phase": "running"}, "bad") == ["bad: start"]

def test_start_phase_over_tcp():
    """--countdown: the mock reports choose or starting, counts down every second and then starts."""
    seen = []
    with socket.socket() as srv:
        srv.bind(("127.0.0.1", 0))
        srv.listen(1)
        srv.settimeout(10)
        t = threading.Thread(target=mb.run, daemon=True,
                             args=(srv.getsockname()[1], 60, 0.01),
                             kwargs={"scene": "skirmish", "pregame": 15, "countdown": 2})
        t.start()
        conn = srv.accept()[0]
        with conn, conn.makefile("rb") as f:
            conn.settimeout(10)
            for raw in f:
                m = json.loads(raw)
                if m["msg"] == "game":
                    assert not check(m, "tcp"), m
                    seen.append((m["phase"], m.get("start")))
                    if m["phase"] == "running": break
        t.join(10)
    count = lambda n: ("pregame", {"stage": "countdown", "countdown": n})
    assert seen == [("pregame", None), ("pregame", {"stage": "starting"}), count(2), count(1), count(0),
                    ("running", None)], seen

def test_pause():
    """Pause ist absolut, game bestaetigt sie, das Spiel steht, Befehle gelten weiter."""
    s = Session("skirmish")
    s.tick(1)
    frame, games = s.b.frame, len(s.of("game"))
    assert s.b.handle(mb.line(examples()["pause"])) is None
    s.tick(5)
    assert [g["paused"] for g in s.of("game")[games:]] == [True] and s.b.frame == frame
    assert s.b.handle(pause(True)) is None  # Wiederholung
    s.tick(2)
    assert len(s.of("game")) == games + 1
    assert s.ok("stop")["msg"] == "status"  # Befehle in der Pause
    for value in (1, 0, "true", None, []):
        refused(s.b, pause(value), "bad_param")
    assert s.b.handle(pause(False)) is None
    s.tick(3)
    assert [g["paused"] for g in s.of("game")[games:]] == [True, False] and s.b.frame > frame
    for b in (mb.create("skirmish").pregame(), mb.create("skirmish", spectator=True)):
        refused(b, pause(True), "not_running")
        refused(b, pause("x"), "not_running")  # Reihenfolge: Spielstand vor Wert
    over = mb.create("skirmish")
    over.end("won")
    refused(over, pause(True), "not_running")
    refused(mb.create("skirmish"), pause(True, protocol_version=3), "bad_version")

def say(channel, text, **change):
    return mb.line({"protocol_version": 8, "msg": "say", "channel": channel, "text": text, **change})

def test_say():
    """A chat line comes back as chat, in every phase; it never starts like a command and is one line."""
    for b in (mb.create("skirmish"), mb.create("skirmish").pregame(), mb.create("skirmish", spectator=True)):
        for channel in ("all", "allies"):
            echo = json.loads(mb.line(b.handle(say(channel, "hello [b]you[/b]"))))
            assert not check(echo, "say") and (echo["kind"], echo["text"]) == (channel, "hello [b]you[/b]"), echo
    b = mb.create("skirmish")
    assert b.handle(say("all", " //cheat\nquit\u202e "))["text"] == "cheat quit"
    for channel, text in (("team", "x"), (None, "x"), ("all", 1), ("all", None), ("all", ""), ("all", " / / "),
                          ("allies", "\n\t")):
        refused(b, say(channel, text), "bad_param")
    assert b.handle(say("all", "\u00e4" * 100))["text"] == "\u00e4" * 63
    refused(b, say("all", "x", protocol_version=6), "bad_version")
    for bad in ({"kind": "shout"}, {"text": "a\nb"}, {"text": ""}, {"name": "x", "kind": "all", "spectator": None}):
        m = {**examples()["chat"], **bad}
        if m.get("spectator") is None: del m["spectator"]
        assert check(m, "chat"), bad
    assert check({**examples()["say"], "channel": "x"}, "say")

def share(action, team=1, player=-1, **fields):
    return mb.line({"protocol_version": 8, "msg": "share", "action": action, "team": team, "player": player, **fields})

def test_share():
    """Only what the players row offers is done; rejected lines change nothing."""
    for b in (mb.create("skirmish").pregame(), mb.create("skirmish", spectator=True)):
        refused(b, share("metal", amount=5), "not_running")
    refused(mb.create("skirmish"), share("metal", amount=5), "bad_param")  # the AI is an enemy
    b = mb.create("skirmish")
    b.ally_ai = True
    for raw in (share("give", amount=5), share("metal"), share("metal", amount=0), share("metal", amount=1.5),
                share("metal", team=0, player=0, amount=5), share("metal", team="1", amount=5),
                share("kick"), share("invite")):
        refused(b, raw, "bad_param")
    for raw in (share("units"), share("units", units=[]), share("units", units=[205]), share("units", units=[101, 205])):
        refused(b, raw, "bad_units")
    assert b.economy["metal"]["current"] == 212.5 and b.units[101]["team"] == 0
    assert b.handle(share("metal", amount=100)) is None and b.economy["metal"]["current"] == 112.5
    assert b.handle(share("energy", amount=10000000)) is None and b.economy["energy"]["current"] == 0
    assert b.handle(mb.line(examples()["share"])) is None and b.units[101]["team"] == 1
    assert check({**examples()["share"], "action": "x"}, "share")
    assert check({**examples()["players"], "players": [{}]}, "players")

def test_id_and_seq_consumed():
    s = Session()
    assert s.b.handle(command("a", 5, "nix"))["code"] == "bad_type"
    assert s.b.handle(command("a", 6))["code"] == "duplicate_id"
    assert s.b.handle(command("b", 5))["code"] == "bad_seq"

def select(s, units, **change):
    m = {"protocol_version": 8, "msg": "select", "units": units, **change}
    r = s.b.handle(mb.line(m))
    assert not check(r, "mock"), (check(r, "mock"), r)
    return r

def test_select_and_catalog():
    s = Session()
    assert not s.of("command_descs")  # ohne Auswahl kein Katalog
    r = select(s, [101, 140, 205, 999])
    assert r["units"] == [101, 140], r
    byid = {c["id"]: c for c in r["commands"]}
    assert byid[34220]["units"] == [101, 140] and byid[13921]["units"] == [140]
    assert byid[10001]["source"] == "widget" and "states" not in byid[10001]
    assert (byid[34220]["value"], byid[34220]["mixed"]) == (1, False)
    s.tick()
    assert not s.of("command_descs")  # unveraendert: keine zweite Meldung
    reply = s.ok("cmd", [101], cmd=34220, params=[2])
    assert (reply["via"], reply["units"]) == ("engine", 1), reply
    s.tick()
    c = {c["id"]: c for c in s.of("command_descs")[-1]["commands"]}[34220]
    assert (c["value"], c["mixed"]) == (2, True), c
    s.ok("cmd", [101], cmd=34220, params=[2])  # absoluter Zielwert: wiederholt ohne Wirkung
    assert s.b.states[(101, 34220)] == 2
    for units in ("101", [101, 101], list(range(257)), None):
        r = select(s, units)
        assert r["code"] == "bad_units" and "command_id" not in r and s.b.selected == [101, 140], (units, r)
    assert select(s, [])["commands"] == [] and s.b.selected == []
    assert select(Session(spectator=True), [101])["code"] == "not_running"

def group(s, units, number, add=False, **change):
    m = {"protocol_version": 8, "msg": "group", "units": units, "group": number, "add": add, **change}
    r = s.b.handle(mb.line(m))
    assert r is None or not check(r, "mock"), (check(r, "mock"), r)
    return r

def members(s):
    s.tick()
    snap = s.of("snapshot")[-1]
    assert not check(snap, "mock"), check(snap, "mock")
    return {u["id"]: u["group"] for u in snap["units"] if "group" in u}

def test_control_groups():
    s = Session()
    assert members(s) == {}
    assert group(s, [101, 140, 205, 999], 1) is None  # Gegner und fehlende IDs werden uebergangen
    assert members(s) == {101: 1, 140: 1}
    assert group(s, [140], 2) is None and members(s) == {101: 1, 140: 2}  # eine Einheit, eine Gruppe
    assert group(s, [140], 1, True) is None and members(s) == {101: 1, 140: 1}  # anhaengen
    assert group(s, [140], 1) is None and members(s) == {140: 1}  # ersetzen: 101 verliert die Gruppe
    for raw, code in ((dict(units=[], number=1, add=True), "bad_units"), (dict(units=[], number=-1), "bad_units"),
                      (dict(units=[101, 101], number=1), "bad_units"), (dict(units="101", number=1), "bad_units"),
                      (dict(units=list(range(257)), number=1), "bad_units"),
                      (dict(units=[101], number=10), "bad_param"), (dict(units=[101], number=-2), "bad_param"),
                      (dict(units=[101], number=1.5), "bad_param"), (dict(units=[101], number="1"), "bad_param"),
                      (dict(units=[101], number=1, add=0), "bad_param")):
        r = group(s, raw["units"], raw["number"], raw.get("add", False))
        assert r and r["code"] == code and "command_id" not in r, (raw, r)
        assert members(s) == {140: 1}, raw  # abgelehnt: nichts veraendert
    assert group(s, [140], -1) is None and members(s) == {}  # aus der Gruppe nehmen
    assert group(s, [101], 0) is None and members(s) == {101: 0}
    assert group(s, [], 0) is None and members(s) == {}  # leer ersetzen: Gruppe loeschen
    assert group(Session(spectator=True), [101], 1)["code"] == "not_running"

def test_idle_field():
    s = Session()
    idle = lambda: {u["id"] for u in (s.tick(), s.of("snapshot")[-1])[1]["units"] if u.get("idle")}
    free = {101, 110, 312, 313, 318}  # nicht: Fabrik 140 mit Bauschlange, Baustelle 151, Gegner
    assert idle() == free, idle()
    s.ok("move", [101], target=[900, 0, 900])
    assert idle() == free - {101}
    s.ok("stop", [101])
    assert idle() == free

def test_widget_takeover():
    s = Session()
    r = s.ok("cmd", [101, 312, 205], cmd=10001, params=[1, 2, 3])
    assert (r["via"], r["offered"], r["skipped"]) == ("widget", 2, [205]) and "units" not in r, r
    r = s.ok("move", [312], mock_fail="widget_takes")
    assert (r["via"], r["offered"]) == ("widget", 1) and not s.b.orders.get(312), (r, s.b.orders)

def test_selection_skipped():
    s = Session()
    r = s.ok("move", [312, 205, 151, 999, 313])
    assert (r["units"], r["skipped"]) == (2, [205, 151, 999]), r

def test_move_queue_patrol_stop():
    s = Session()
    s.ok("move", [312], target=[1300, 50, 3100])
    s.ok("move", [312], target=[1300, 50, 3000], queue=True)
    s.tick(5)
    assert s.unit(312)["pos"] == [1300, 50, 3100], s.unit(312)
    s.tick(6)
    assert s.unit(312)["pos"] == [1300, 50, 3000], s.unit(312)
    s.ok("patrol", [313], target=[1340, 50, 3140])
    s.tick(5)
    assert s.unit(313)["pos"] == [1340, 50, 3140]
    s.tick(5)
    assert s.unit(313)["pos"] == [1240, 50, 3140]
    s.ok("stop", [313])
    s.tick(3)
    assert s.unit(313)["pos"] == [1240, 50, 3140]
    s.ok("fight", [318], target=[1160, 50, 3000])
    s.ok("move", [140])  # Fabrik: Sammelpunkt
    s.tick(4)
    assert s.unit(318)["pos"] == [1160, 50, 3000] and s.unit(140)["pos"] == [1008, 50, 3200]

def test_build_and_repair():
    s = Session()
    r = s.ok("build", [101, 110], **{"def": "energysolar", "target": [1501, 30, 2499], "facing": 1})
    assert (r["units"], r["pos"]) == (2, [1504, 30, 2496]), r
    s.tick()
    new = s.of("unit_created")[-1]["unit"]
    assert (new["defid"], new["build"], new["pos"]) == ("energysolar", 0, r["pos"]), new
    assert s.ask("build", [101], **{"def": "staticmex", "target": r["pos"]})["code"] == "build_blocked"
    s.tick(21)
    assert "build" not in s.unit(new["id"]) and s.unit(new["id"])["hp"] == 1
    assert s.unit(151)["build"] == 0.4  # ohne Bauer kein Fortschritt
    s.ok("repair", [110], target_unit=151)
    s.tick(20)
    assert "build" not in s.unit(151) and s.unit(151)["hp"] == 1

def test_factory():
    s = Session()
    queue = lambda: [(e["def"], e["count"]) for e in s.unit(140).get("queue", [])]
    def send(**kw):
        s.ok("factory", [140], **kw)
        s.tick()
    assert queue() == [("shieldcon", 1), ("shieldraid", 4)]
    send(**{"def": "shieldraid", "count": 5})
    assert queue() == [("shieldcon", 1), ("shieldraid", 9)]
    send(**{"def": "shieldraid", "count": 2, "remove": True})
    assert queue() == [("shieldcon", 1), ("shieldraid", 7)]
    send(**{"def": "shieldriot", "front": True})
    assert queue()[0] == ("shieldriot", 1) and s.unit(140)["producing"] == {"def": "shieldriot", "build": 0}
    send(**{"def": "shieldriot", "remove": True})
    send(**{"def": "shieldriot", "remove": True})  # nicht eingereiht: ohne Wirkung
    assert queue() == [("shieldcon", 1), ("shieldraid", 7)]
    s.tick(21)
    assert queue() == [("shieldraid", 7)]
    assert [m["unit"]["defid"] for m in s.of("unit_created")][-1] == "shieldcon"
    send(**{"def": "shieldraid", "count": 100, "remove": True})
    assert queue() == [] and "producing" not in s.unit(140)
    for name, count in (("shieldcon", 2), ("shieldraid", 1), ("shieldcon", 2)):
        send(**{"def": name, "count": count})
    send(**{"def": "shieldcon", "remove": True})  # von hinten
    assert queue() == [("shieldcon", 2), ("shieldraid", 1), ("shieldcon", 1)]
    send(**{"def": "shieldcon", "remove": True, "front": True})  # von vorn
    assert queue() == [("shieldcon", 1), ("shieldraid", 1), ("shieldcon", 1)]

def test_factory_behind():
    s = Session()
    queue = lambda uid=140: [(e["def"], e["count"]) for e in s.unit(uid).get("queue", [])]
    def send(units=(140,), **kw):
        reply = s.ok("factory", list(units), **kw)
        s.tick()
        return reply
    s.tick(5)
    before = s.unit(140)["producing"]["build"]
    assert queue() == [("shieldcon", 1), ("shieldraid", 4)] and before > 0
    # hinter den laufenden Bau, nicht ans Ende und nicht davor; der Baufortschritt bleibt
    send(**{"def": "shieldriot", "count": 2, "behind": True})
    s.tick(1)
    assert queue() == [("shieldcon", 1), ("shieldriot", 2), ("shieldraid", 4)]
    assert s.unit(140)["producing"]["def"] == "shieldcon" and s.unit(140)["producing"]["build"] > before
    send(**{"def": "shieldcon", "behind": True})  # gleich wie der laufende: ein Block
    assert queue() == [("shieldcon", 2), ("shieldriot", 2), ("shieldraid", 4)]
    send(**{"def": "shieldraid", "behind": True})  # mitten in den ersten Block
    assert queue() == [("shieldcon", 1), ("shieldraid", 1), ("shieldcon", 1), ("shieldriot", 2), ("shieldraid", 4)]
    send(**{"def": "shieldraid", "count": 100, "remove": True})
    send(**{"def": "shieldcon", "count": 100, "remove": True})
    send(**{"def": "shieldriot", "count": 100, "remove": True})
    assert queue() == []
    send(**{"def": "shieldriot", "behind": True})  # leere Schlange: einfach einreihen
    assert queue() == [("shieldriot", 1)] and s.unit(140)["producing"]["def"] == "shieldriot"
    # Mehrere Fabriken: nur die erste aus units, die anderen in skipped
    s.b.units[141] = {**copy.deepcopy(s.b.units[140]), "id": 141, "queue": [{"def": "shieldcon", "count": 1}]}
    s.tick(1)
    for first, other in ((141, 140), (140, 141)):
        untouched = queue(other)
        count = dict(queue(first)).get("shieldraid", 0)
        reply = send((101, first, other), **{"def": "shieldraid", "behind": True})
        assert (reply["units"], sorted(reply["skipped"])) == (1, sorted([101, other])), reply
        assert queue(other) == untouched and dict(queue(first))["shieldraid"] == count + 1
    # Dauerauftrag an der ersten Fabrik: Engine-Alt (vorn) fuer alle
    s.b.states[(140, mb.CMD_REPEAT)] = 1
    reply = send((140, 141), **{"def": "shieldraid", "count": 3, "behind": True})
    assert reply["units"] == 2 and "skipped" not in reply, reply
    assert queue(140)[0] == ("shieldraid", 3) and queue(141)[0] == ("shieldraid", 3)
    # Dauerauftrag nur an einer spaeteren Fabrik zaehlt nicht (ZK fragt die erste)
    reply = send((141, 140), **{"def": "shieldriot", "behind": True})
    assert (reply["units"], reply["skipped"]) == (1, [140]) and queue(141)[1] == ("shieldriot", 1), (reply, queue(141))

def test_attack_destroys():
    s = Session()
    s.ok("attack", [312, 313, 318], target_unit=205)
    s.tick(10)
    assert s.unit(205) is None
    assert s.of("unit_removed") == [{"protocol_version": 8, "msg": "unit_removed", "frame": s.of("unit_removed")[0]["frame"],
                                     "id": 205, "reason": "destroyed"}]
    shots = [e for m in s.of("events") for e in m["events"] if e.get("unit") == 312]
    assert {e["k"] for e in shots} == {"muzzle", "impact"}, shots
    s.ok("attack", [312, 313, 318], target_unit=233)  # Radar: zerstoert ohne Grund
    s.tick(20)
    assert s.unit(233) is None and "reason" not in s.of("unit_removed")[-1]
    s.seen.clear()
    s.ok("attack", [312], target=[1500, 0, 3000])
    s.tick(6)
    assert any(e["k"] == "impact" and e["pos"] == [1500, 0, 3000] for m in s.of("events") for e in m["events"])

def test_visibility_and_catalog():
    s = Session()
    snap = s.of("snapshot")[0]
    radar = [u for u in snap["units"] if u["visibility"] == "radar"]
    assert [u["defid"] for u in radar] == ["", "cloakraid"], radar
    assert {u["visibility"] for u in snap["units"]} == {"own", "enemy", "radar"}
    types = s.b.catalog()["units"]
    for scene in (None, "skirmish", "showcase"):
        b = mb.create(scene)
        types = b.catalog()["units"]
        assert {u["defid"] for u in b.units.values()} <= set(types), scene
        for t in types.values():
            assert set(t["build_options"]) <= set(types) and set(t["weapons"]) <= set(b.catalog()["weapons"])

def test_event_limit():
    b = mb.create("skirmish")
    b.events = [{"k": "muzzle"}] * 200 + [{"k": "impact"}] * 100
    m = b.event_message()
    assert (len(m["events"]), m["dropped"], sum(e["k"] == "impact" for e in m["events"])) == (256, 44, 100)
    b.events = [{"k": "impact"}] * 300
    m = b.event_message()
    assert (len(m["events"]), m["dropped"]) == (256, 44)

def test_afk():
    """Lebenszeichen: nie eine Antwort und keine Wirkung auf die Szene, auch vor Spielbeginn und als Zuschauer."""
    beat = json.dumps(examples()["afk"]).encode()
    for s in (Session(), Session(spectator=True)):
        before = json.dumps([s.b.units, s.b.orders, s.b.paused], sort_keys=True)
        assert s.b.handle(beat) is None and s.b.handle(beat) is None
        assert json.dumps([s.b.units, s.b.orders, s.b.paused], sort_keys=True) == before
    assert mb.create("skirmish").pregame().handle(beat) is None
    r = Session().b.handle(beat.replace(b'"protocol_version": 8', b'"protocol_version": 5'))
    assert r["code"] == "bad_version", r
    c = Client(30, 0.01)
    c.conn.sendall(beat + b"\n")
    c.drain(); c.close()
    assert not [m for m in c.seen if m["msg"] == "error"], c.seen

def test_game_over_and_spectator():
    for result, winners in (("won", [0]), ("lost", [1]), ("draw", [2])):
        s = Session()
        m = s.b.end(result)
        assert (m["phase"], m["result"], m["winners"]) == ("over", result, winners) and not check(m, "over")
        assert s.ask("stop")["code"] == "not_running"
    s = Session(spectator=True)
    assert s.b.hello()["my_team"] == -1 and "economy" not in s.of("snapshot")[0]
    assert not [u for u in s.of("snapshot")[0]["units"] if u["visibility"] == "own"]
    assert s.ask("stop")["code"] == "not_running"

# ---- ueber TCP

class Client:
    """Spielt den Anzeigeclient: lauscht, startet den Mock, liest und sendet Zeilen."""
    def __init__(self, frames, interval, *args):
        srv = socket.socket(); srv.bind(("127.0.0.1", 0)); srv.listen(1); srv.settimeout(10)
        self.p = subprocess.Popen([sys.executable, "-B", os.path.join(ROOT, "tests", "mock_bridge.py"),
                                   "--port", str(srv.getsockname()[1]), "--frames", str(frames),
                                   "--interval", str(interval), *args])
        self.conn, _ = srv.accept(); self.conn.settimeout(10); srv.close()
        self.file = self.conn.makefile("rb")
        self.seen = []

    def read(self):
        raw = self.file.readline()
        if not raw: return None
        m = json.loads(raw)
        assert not check(m, "mock"), (check(m, "mock"), m)
        self.seen.append(m)
        return m

    def ask(self, raw):
        self.conn.sendall(raw + b"\n")
        while True:
            m = self.read()
            assert m is not None, "keine Antwort"
            if m["msg"] == "error" or "command_id" in m: return m

    def drain(self):
        while self.read() is not None: pass

    def close(self):
        self.file.close(); self.conn.close(); self.p.wait(timeout=10)
        assert self.p.returncode == 0

def test_mock_stream():
    c = Client(6, 0.02)
    c.drain(); c.close()
    kinds = [m["msg"] for m in c.seen]
    assert kinds[:4] == ["hello", "catalog", "mex_spots", "game"], kinds
    assert kinds.index("unit_created") < kinds.index("snapshot")
    assert kinds.count("snapshot") == 6 and kinds.count("unit_removed") == 1, kinds
    assert [u["id"] for u in [m for m in c.seen if m["msg"] == "snapshot"][-1]["units"]] == [101]

def test_mock_scenes_stream():
    for scene in ("skirmish", "showcase"):
        c = Client(12, 0.01, "--scene", scene)
        c.drain(); c.close()
        kinds = [m["msg"] for m in c.seen]
        assert kinds.count("snapshot") == 12 and "unit_removed" not in kinds, (scene, kinds)
        assert ("events" in kinds) == (scene == "skirmish"), (scene, kinds)

def test_mock_command_moves_own_unit():
    c = Client(40, 0.02)
    r = c.ask(command("c1", 1, units=[101], target=[700.0, 30.0, 700.0]))
    assert (r["msg"], r["text"], r["command_id"]) == ("status", "accepted", "c1"), r
    c.drain(); c.close()
    last = [m for m in c.seen if m["msg"] == "snapshot"][-1]["units"][0]
    assert (last["id"], last["pos"]) == (101, [700.0, 30.0, 700.0]), last

def test_mock_game_over_switch():
    c = Client(40, 0.02, "--scene", "skirmish", "--end-after", "5", "--result", "lost")
    while True:
        m = c.read()
        if m["msg"] == "game" and m["phase"] == "over": break
    assert m["result"] == "lost" and sum(x["msg"] == "snapshot" for x in c.seen) == 5, m
    assert c.ask(command("late", 1))["code"] == "not_running"
    c.drain(); c.close()

def test_mock_sight_reconnect():
    """Jede neue Verbindung beginnt mit sight_grid und dem vollen Raster; ohne Szene sight kein Feld."""
    for _ in range(2):
        c = Client(12, 0.02, "--scene", "sight")
        grid, cells, full = None, {}, []
        while len(full) < 2:
            m = c.read()
            if m["msg"] == "hello": grid = m["sight_grid"]
            if "sight" in m:
                full.append(m["sight"]["full"])
                apply_sight(cells, m["sight"], grid["size"])
        assert full == [True, False], full
        c.drain(); c.close()
    for scene in ("skirmish", "showcase", "army", None):
        b = mb.create(scene)
        assert "sight_grid" not in b.hello() and all("sight" not in m for _ in range(4) for m in b.tick()), scene

def test_mock_line_limit():
    c = Client(100, 0.02, "--scene", "skirmish")
    ok = command("long", 1, "stop")
    ok = ok[:-1] + b" " * (4096 - len(ok)) + b"}"
    assert len(ok) == 4096 and c.ask(ok)["msg"] == "status"
    assert c.ask(b"x" * 5000)["code"] == "line_too_long"
    c.drain(); c.close()

if __name__ == "__main__":
    for n, f in list(globals().items()):
        if n.startswith("test_"):
            f()
            print("ok", n)
