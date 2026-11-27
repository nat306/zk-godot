#!/usr/bin/env python3
"""End-to-End gegen die echte Bridge (laufendes Match gegen eine Gegner-KI), Protokoll v6.
Spielt den Client auf 127.0.0.1:47800: jede Nachricht wird gegen den Vertrag und die Sichtregeln
geprueft; dazu Negativfaelle, jeder Befehlstyp, Befehlskatalog und Zustandsbefehle, Bauen (Fabrik, Solar,
Mex), abgebrochene Baustelle fortsetzen, Produktion, Angriff, Spielende und Reconnect. Zeilen PASS, FAIL und UNGEPRUEFT; Exit 0 nur ohne FAIL.

  python3 -B tests/e2e_driver.py [--factory factoryshield] [--end-wait 0] [--enemy-wait 240]
  python3 -B tests/e2e_driver.py --widgets <infolog.txt der Engine>

--widgets: nur der Befehlsweg ueber die ZK-Widgets (Keep Target, Formationslast auch mit 256 gewaehlten
Einheiten, gespiegelte Auswahl, Widgetfehler samt Teilausgabe, select bei vollem Sendepuffer). Braucht das Test-Widget
tests/zkg_probe.lua in der Engine (schaltet Cheats ein), also nur ueber couple_run.py widgets.

--end-wait: so viele Sekunden am Ende auf das Spielende warten (es muss von aussen eintreten).
Die Sichtpruefung kennt nur, was die Bridge meldet; die wahre Sichtlage der Engine kennt sie nicht."""
import argparse, collections, json, math, os, socket, sys, time

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_protocol import check

results = collections.OrderedDict()

def report(name, state, detail=""):
    results[name] = state
    print("%s %s%s" % (state, name, ": " + detail if detail else ""), flush=True)
    return state == "PASS"

def verdict(name, ok, detail=""):
    return report(name, "PASS" if ok else "FAIL", detail)

def unchecked(name, detail):
    report(name, "UNGEPRUEFT", detail)

def dist(a, b):
    return math.hypot(a[0] - b[0], a[2] - b[2])

class Bridge:
    """Eine Verbindung: Nachrichten lesen, Stand fuehren, Vertrag und Sicht mitpruefen."""
    violations, event_kinds = [], collections.Counter()
    event_weapons, removed_reasons = collections.Counter(), collections.Counter()
    next_id, unknown = 0, set()

    def __init__(self, srv):
        self.conn, _ = srv.accept()
        self.file = self.conn.makefile("rb")
        self.units, self.frame, self.count = {}, 0, collections.Counter()
        self.hello = self.catalog = self.mex = self.game = self.economy = None
        self.known, self.order, self.seq, self.events = set(), [], 0, []
        self.seen_visible = {}  # unit -> Frame, in dem sie zuletzt eigen, verbuendet oder in Sicht war
        self.max_catalog = 0
        self.descs = None  # letzte command_descs

    def violate(self, text):
        if text not in self.violations:
            self.violations.append(text)
            print("VERSTOSS", text, flush=True)

    def read(self, timeout=30):
        self.conn.settimeout(timeout)
        raw = self.file.readline()
        assert raw, "Bridge getrennt"
        m = json.loads(raw)
        kind = m.get("msg")
        self.count[kind] += 1
        self.order.append(kind) if len(self.order) < 50 else None
        for e in check(m, str(kind)):
            self.violate(e)
        if kind == "hello":
            self.hello = m
        elif kind == "catalog":
            self.catalog, self.max_catalog = m, len(raw)
        elif kind == "mex_spots":
            self.mex = m
        elif kind == "command_descs":
            self.descs = m
        elif kind == "game":
            self.game = m
        elif kind == "snapshot":
            if not self.catalog:
                self.violate("snapshot vor catalog")
            self.frame, self.economy = m["frame"], m.get("economy")
            self.units = {u["id"]: u for u in m["units"]}
            for u in m["units"]:
                self.check_sight(u)
            if set(self.units) != self.known:
                self.violate("snapshot passt nicht zu unit_created/unit_removed")
        elif kind == "unit_created":
            self.known.add(m["unit"]["id"])
            self.check_sight(m["unit"])
        elif kind == "unit_removed":
            if m["id"] not in self.known:
                self.violate("unit_removed fuer unbekannte Einheit")
            self.known.discard(m["id"])
            self.removed_reasons[m.get("reason", "-")] += 1
        elif kind == "events":
            for e in m["events"]:
                self.event_kinds[e["k"]] += 1
                self.event_weapons[e["weapon"]] += 1
                if "unit" in e:
                    # Der Urheber muss eigen, verbuendet oder in Sicht (nicht nur Radar) sein.
                    u = self.units.get(e["unit"])
                    if u and u["visibility"] == "radar" and m["frame"] - self.seen_visible.get(e["unit"], -999) > 30:
                        self.violate("Ereignis nennt Radarkontakt als Urheber")
                self.events.append((m["frame"], e))
        return m

    def check_sight(self, u):
        if self.catalog and u["defid"] and u["defid"] not in self.catalog["units"]:
            self.unknown.add(u["defid"])
        radar = u["visibility"] == "radar"
        if not radar:
            self.seen_visible[u["id"]] = self.frame
        if u["defid"] == "" and not radar:
            self.violate("defid leer ausserhalb von radar")
        if self.hello and u["visibility"] == "own" and u["team"] != self.hello["my_team"]:
            self.violate("own mit fremdem Team")
        if self.hello and u["visibility"] in ("enemy", "ally"):
            allies = {t["id"]: t["ally_team"] for t in self.hello["teams"]}
            mine = self.hello["my_ally_team"]
            if u["team"] in allies and (allies[u["team"]] == mine) != (u["visibility"] == "ally"):
                self.violate("visibility passt nicht zum ally_team")

    def until(self, cond, seconds):
        """Liest, bis cond(Nachricht) wahr ist; None nach Ablauf."""
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            m = self.read()
            if cond(m):
                return m
        return None

    def wait(self, cond, seconds):
        """Wartet auf einen Zustand nach einem Snapshot."""
        return self.until(lambda m: m["msg"] == "snapshot" and cond(), seconds) is not None

    def sleep(self, seconds):
        end = time.monotonic() + seconds
        self.until(lambda m: time.monotonic() >= end, seconds + 20)

    def raw(self, line):
        self.conn.sendall(line + b"\n")
        r = self.until(lambda m: m["msg"] == "error" or "command_id" in m, 20)
        assert r, "keine Antwort"
        return r

    def line(self, kind, units, **fields):
        self.seq += 1
        Bridge.next_id += 1
        m = {"protocol_version": 6, "msg": "command", "id": "e2e-%d" % Bridge.next_id, "seq": self.seq,
             "type": kind, "units": units}
        m.update(fields)
        return json.dumps({k: v for k, v in m.items() if v is not DROP}).encode()

    def command(self, kind, units, **fields):
        return self.raw(self.line(kind, units, **fields))

    def select(self, units, **change):
        """select senden; Antwort ist command_descs fuer genau diese Einheiten oder error."""
        m = {"protocol_version": 6, "msg": "select", "units": units}
        m.update(change)
        self.conn.sendall(json.dumps(m).encode() + b"\n")
        r = self.until(lambda m: m["msg"] == "error" and "command_id" not in m
                       or m["msg"] == "command_descs" and m["units"] == units, 20)
        assert r, "keine Antwort auf select"
        return r

    def desc(self, cid):
        return next((c for c in (self.descs or {}).get("commands", []) if c["id"] == cid), {})

    def desc_all(self):
        return (self.descs or {}).get("commands", [])

    def value(self, cid, want, seconds=8):
        """Wartet, bis der Katalog der Engine den Zustandswert meldet."""
        ok = lambda: self.desc(cid).get("value") == want
        return ok() or self.until(lambda m: ok(), seconds) is not None

    def of(self, vis=None, defid=None, built=None):
        return sorted((u for u in self.units.values()
                       if (vis is None or u["visibility"] == vis) and (defid is None or u["defid"] == defid)
                       and (built is None or ("build" not in u) == built)), key=lambda u: u["id"])

DROP = object()  # Feld aus dem Befehl weglassen

def groups(b, number):
    return sorted(u["id"] for u in b.of("own") if u.get("group") == number)

def set_group(b, units, number, add=False):
    b.conn.sendall(json.dumps({"protocol_version": 6, "msg": "group", "units": units, "group": number,
                               "add": add}).encode() + b"\n")

def group_tests(b, com, other):
    """Kontrollgruppen ueber die Engine; Rueckgelesen wird das Snapshot-Feld group. other: zweite eigene Einheit."""
    for name, args, one, two in (
            ("group setzen", ([com], 1), [com], []),
            ("group anhaengen", ([other], 1, True), sorted([com, other]), []),
            ("group ersetzen", ([other], 1), [other], []),
            ("group Wechsel", ([other], 2), [], [other]),
            ("group loesen", ([other], -1), [], [])):
        set_group(b, *args)
        ok = b.wait(lambda: groups(b, 1) == one and groups(b, 2) == two, 8)
        verdict(name + " wirkt", ok, "Gruppe 1 %s, Gruppe 2 %s" % (groups(b, 1), groups(b, 2)))
    set_group(b, [com], 0)
    verdict("group 0 wirkt", b.wait(lambda: groups(b, 0) == [com], 8), str(groups(b, 0)))
    set_group(b, [], 0)
    verdict("group leeren", b.wait(lambda: not groups(b, 0), 8), str(groups(b, 0)))
    set_group(b, [com], 4)
    b.wait(lambda: groups(b, 4) == [com], 8)
    for code, args in (("bad_param", ([com], 10)), ("bad_param", ([com], -2)),
                       ("bad_units", ([com, com], 4)), ("bad_units", ([], 4, True))):
        set_group(b, *args)
        r = b.until(lambda m: m["msg"] == "error" and "command_id" not in m, 8)
        b.sleep(1)
        verdict("group %s: %s ohne Wirkung" % (args, code), bool(r) and r["code"] == code and groups(b, 4) == [com],
                "%s, Gruppe 4 %s" % (json.dumps(r), groups(b, 4)))
    set_group(b, [31999, other], 4, True)
    ok = b.wait(lambda: groups(b, 4) == sorted([com, other]), 8)
    verdict("group uebergeht unbekannte Einheiten", ok, "Gruppe 4 %s" % groups(b, 4))
    set_group(b, [], 4)
    b.command("stop", [com])
    ok = b.wait(lambda: b.units[com].get("idle") is True, 15)
    verdict("idle ohne Befehl", ok, json.dumps(b.units[com]))
    here = b.units[com]["pos"]
    b.command("move", [com], target=[here[0] + 250, 0, here[2]])
    ok = b.wait(lambda: "idle" not in b.units[com], 8)
    verdict("idle faellt mit Befehl weg", ok, json.dumps(b.units[com]))
    b.command("stop", [com])
    b.wait(lambda: b.units[com].get("idle") is True, 8)

def accepted(name, r, units=None):
    # Uebernimmt ein Widget, nennt die Antwort offered statt units.
    ok = r.get("text") == "accepted" and (units is None or r.get("units", r.get("offered")) == units)
    return verdict(name, ok, json.dumps(r))

def negatives(b, com, enemy_start):
    here = b.units[com]["pos"]
    far = [here[0], here[1], here[2]]
    unknown = 31999
    cases = [
        ("bad_json", b"{kaputt"), ("bad_json", b"[1]"), ("bad_json", b"null"), ("bad_json", b"[" * 100),
        ("bad_version", b.line("move", [com], target=far, protocol_version=1)),
        # Nach Spielbeginn gibt es keine Commanderwahl mehr.
        ("no_choice", b'{"protocol_version":6,"msg":"commander","commander":"dyntrainer_recon"}'),
        ("bad_message", b.line("move", [com], target=far, msg="status")),
        ("bad_id", b.line("move", [com], target=far, id="a b")),
        ("bad_id", b.line("move", [com], target=far, id="x" * 65)),
        ("bad_seq", b.line("stop", [com], seq=0)),
        ("bad_seq", b'{"protocol_version":6,"msg":"command","id":"neg-inf","seq":1e999,"type":"stop"}'),
        ("bad_type", b.line("selfd", [com])),
        ("bad_units", b.line("stop", [])), ("bad_units", b.line("stop", [com, com])),
        ("bad_units", b.line("stop", [-1])), ("bad_units", b.line("stop", list(range(257)))),
        ("bad_units", b.line("stop", "1")), ("bad_units", b.line("stop", {"n": 1})),
        ("bad_units", b.line("stop", [None])),
        ("bad_target", b.line("move", [com], target=[1, 2])),
        ("bad_target", b.line("move", [com], target=[-5, 0, 10])),
        ("bad_target", b.line("move", [com])),
        ("bad_target", b.line("attack", [com])),
        ("bad_target", b.line("attack", [com], target=far, target_unit=com)),
        ("bad_target", b.line("build", [com], **{"def": "energysolar"})),
        ("bad_target_unit", b.line("attack", [com], target_unit=com)),
        ("bad_target_unit", b.line("attack", [com], target_unit=unknown)),
        ("bad_target_unit", b.line("repair", [com], target_unit=unknown)),
        ("bad_target_unit", b.line("repair", [com], target_unit=1e300)),
        ("bad_def", b.line("build", [com], target=far, **{"def": "gibtsnicht"})),
        ("bad_def", b.line("factory", [com])),
        ("bad_param", b.line("move", [com], target=far, queue=1)),
        ("bad_param", b.line("build", [com], target=far, facing=4, **{"def": "energysolar"})),
        ("bad_param", b.line("factory", [com], count=0, **{"def": "shieldraid"})),
        ("bad_param", b.line("factory", [com], count=101, **{"def": "shieldraid"})),
        ("bad_param", b.line("factory", [com], remove=None, **{"def": "shieldraid"})),
        ("bad_param", b.line("factory", [com], behind=1, **{"def": "shieldraid"})),
        ("bad_param", b.line("factory", [com], behind=True, front=True, **{"def": "shieldraid"})),
        ("bad_param", b.line("factory", [com], behind=True, remove=True, **{"def": "shieldraid"})),
        ("not_own_unit", b.line("stop", [unknown])),
        ("not_own_unit", b.line("move", [unknown], target=far)),
        ("not_capable", b.line("factory", [com], **{"def": "shieldraid"})),
        ("not_capable", b.line("build", [com], target=far, **{"def": "shieldraid"})),
        ("bad_param", b.line("move", [com], target=far, right=1)),
        ("bad_cmd", b.line("cmd", [com])), ("bad_cmd", b.line("cmd", [com], cmd=-5)),
        ("bad_cmd", b.line("cmd", [com], cmd="45")), ("bad_cmd", b.line("cmd", [com], cmd=45.5)),
        ("bad_param", b.line("cmd", [com], cmd=45, params=1)),
        ("bad_param", b.line("cmd", [com], cmd=45, params=["1"])),
        ("bad_param", b.line("cmd", [com], cmd=45, params=[0] * 9)),
        ("bad_param", b.line("cmd", [com], cmd=45, params=[1], right=1)),
        ("not_capable", b.line("cmd", [com], cmd=4711)),
        ("not_own_unit", b.line("cmd", [unknown], cmd=45, params=[1])),
        ("bad_value", b.line("cmd", [com], cmd=45)),
        ("bad_value", b.line("cmd", [com], cmd=45, params=[3])),
        ("bad_value", b.line("cmd", [com], cmd=45, params=[0.5])),
        ("bad_value", b.line("cmd", [com], cmd=45, params=[1], right=True)),
        ("bad_target_unit", b.line("cmd", [com], cmd=20, params=[unknown])),
    ]
    bad = []
    for code, line in cases:
        r = b.raw(line)
        if r.get("code") != code:
            bad.append("%s statt %s fuer %s" % (r.get("code", r.get("text")), code, line[:120]))
    first = b.line("stop", [com])
    b.raw(first)
    again = b.raw(first)
    if again.get("code") != "duplicate_id":
        bad.append("duplicate_id fehlt: %s" % again)
    old = b.raw(b.line("stop", [com], seq=1))
    if old.get("code") != "bad_seq":
        bad.append("bad_seq fehlt: %s" % old)
    verdict("negativfaelle", not bad, "%d Faelle; %s" % (len(cases) + 2, "; ".join(bad) or "alle Codes wie erwartet"))

def ring(center, radii, step=16):
    for r in radii:
        for k in range(16):
            a = k * math.pi / 8
            yield [round((center[0] + r * math.cos(a)) / step) * step, center[1],
                   round((center[2] + r * math.sin(a)) / step) * step]

def build(b, name, com, defid, spots, facing=0, queue=False, seconds=150):
    """Baut defid an der ersten angenommenen Stelle und wartet, bis es fertig ist."""
    before = {u["id"] for u in b.of("own", defid)}
    reply = None
    for spot in spots:
        if not (0 < spot[0] < b.hello["map_size"][0] and 0 < spot[2] < b.hello["map_size"][1]):
            continue
        reply = b.command("build", [com], target=spot, facing=facing, queue=queue, **{"def": defid})
        if reply.get("code") != "build_blocked":
            break
    if not accepted(name + " angenommen", reply, 1):
        return None
    pos = reply["pos"]
    new = lambda: [u for u in b.of("own", defid) if u["id"] not in before and dist(u["pos"], pos) < 24]
    if not verdict(name + " erscheint an status.pos", b.wait(lambda: bool(new()), 90),
                   "pos=%s %s" % (pos, new()[:1])):
        return None
    uid = new()[0]["id"]
    progress = new()[0].get("build")
    done = b.wait(lambda: uid in b.units and "build" not in b.units[uid], seconds)
    verdict(name + " wird fertig", done, "erster build=%s Stand=%s" % (progress, b.units.get(uid)))
    return uid if done else None

def queue_of(b, fac):
    return [(e["def"], e["count"]) for e in b.units.get(fac, {}).get("queue", [])]

def expect_queue(b, name, fac, want):
    ok = b.wait(lambda: queue_of(b, fac) == want, 8)
    verdict(name, ok, "queue=%s erwartet=%s" % (queue_of(b, fac), want))

def factory_tests(b, com, fac, options):
    con, raider = options[0], "shieldraid" if "shieldraid" in options else options[1]
    other = "shieldriot" if "shieldriot" in options else options[2]
    r = b.command("factory", [fac], count=7, **{"def": raider})
    accepted("factory count 7", r, 1)
    expect_queue(b, "factory Warteschlange 7", fac, [(raider, 7)])
    ok = b.wait(lambda: b.units.get(fac, {}).get("producing", {}).get("def") == raider, 10)
    verdict("factory producing", ok, str(b.units.get(fac, {}).get("producing")))
    accepted("factory remove 2", b.command("factory", [fac], count=2, remove=True, **{"def": raider}), 1)
    expect_queue(b, "factory remove 2 wirkt", fac, [(raider, 5)])
    accepted("factory 27 (20+5+1+1)", b.command("factory", [fac], count=27, **{"def": other}), 1)
    expect_queue(b, "factory 27 wirkt", fac, [(raider, 5), (other, 27)])
    accepted("factory remove 27", b.command("factory", [fac], count=27, remove=True, **{"def": other}), 1)
    expect_queue(b, "factory remove 27 wirkt", fac, [(raider, 5)])
    # behind (Alt wie ZK): hinter den laufenden Bau, weder davor noch ans Ende; der Fortschritt bleibt.
    progress = lambda: b.units.get(fac, {}).get("producing", {}).get("build", 0)
    b.wait(lambda: 0.05 < progress() < 0.5, 30)
    start = progress()
    r = b.command("factory", [fac], count=7, behind=True, **{"def": other})
    accepted("factory behind 7", r, 1)
    verdict("factory behind geht an die Engine", r.get("via") == "engine", json.dumps(r))
    expect_queue(b, "factory behind wirkt hinter dem laufenden Bau", fac, [(raider, 1), (other, 7), (raider, 4)])
    b.sleep(1)
    verdict("factory behind: laufender Bau behaelt Fortschritt",
            b.units[fac].get("producing", {}).get("def") == raider and 0.05 < start < progress(),
            "build %s -> %s" % (start, b.units[fac].get("producing")))
    accepted("factory behind Rueckbau", b.command("factory", [fac], count=7, remove=True, **{"def": other}), 1)
    expect_queue(b, "factory behind Rueckbau wirkt", fac, [(raider, 5)])
    accepted("factory front", b.command("factory", [fac], front=True, **{"def": con}), 1)
    ok = b.wait(lambda: queue_of(b, fac)[:1] == [(con, 1)], 8)
    verdict("factory front wirkt", ok, "queue=%s" % queue_of(b, fac))
    accepted("factory Sammelpunkt move",
             b.command("move", [fac], target=[b.units[fac]["pos"][0], 0, b.units[fac]["pos"][2] - 300]), 1)
    ok = b.wait(lambda: len(b.of("own", raider, True)) >= 2, 150)
    verdict("factory produziert", ok, "fertige %s: %d, fertige %s: %d, queue=%s" % (
        raider, len(b.of("own", raider, True)), con, len(b.of("own", con, True)), queue_of(b, fac)))
    return raider

FIRE_STATE, REPEAT, RETREAT, PRIORITY, REPAIR, RETREAT_ZONE = 45, 115, 34223, 34220, 40, 10001

def factory_behind(b, com, fac, options, factory_type):
    """behind mit leerer Schlange, mit Dauerauftrag (Engine-Alt, vorn) und mit zwei Fabriken (nur die erste)."""
    con, raider = options[0], "shieldraid" if "shieldraid" in options else options[1]
    other = "shieldriot" if "shieldriot" in options else options[2]
    def clear(f):
        for name in (con, raider, other):
            b.command("factory", [f], count=100, remove=True, **{"def": name})
        expect_queue(b, "behind: Schlange %d leer" % f, f, [])
    def put(f, name, count=1):
        b.command("factory", [f], count=count, **{"def": name})
        expect_queue(b, "behind: Ausgang %d %s" % (f, name), f, [(name, count)])
    def repeat(f, value):
        accepted("behind: Dauerauftrag %d an %d" % (value, f), b.command("cmd", [f], cmd=REPEAT, params=[value]), 1)
        b.sleep(1)
    clear(fac)
    accepted("behind bei leerer Schlange", b.command("factory", [fac], behind=True, **{"def": raider}), 1)
    expect_queue(b, "behind bei leerer Schlange reiht ein", fac, [(raider, 1)])
    ok = b.wait(lambda: b.units[fac].get("producing", {}).get("def") == raider, 10)
    verdict("behind bei leerer Schlange baut", ok, str(b.units[fac].get("producing")))
    clear(fac)
    put(fac, raider, 3)
    repeat(fac, 1)
    r = b.command("factory", [fac], behind=True, **{"def": con})
    accepted("behind mit Dauerauftrag", r, 1)
    expect_queue(b, "behind mit Dauerauftrag reiht vorn ein (Engine-Alt)", fac, [(con, 1), (raider, 3)])
    repeat(fac, 0)
    clear(fac)
    here = b.units[com]["pos"]
    second = build(b, "build zweite Fabrik", com, factory_type, ring(here, (150, 230, 320, 420)))
    if not second:
        return
    put(fac, raider, 3)
    put(second, raider, 3)
    r = b.command("factory", [second, fac], behind=True, **{"def": other})
    accepted("behind zwei Fabriken: nur die erste", r, 1)
    verdict("behind zwei Fabriken: zweite uebersprungen", r.get("skipped") == [fac], json.dumps(r))
    expect_queue(b, "behind: erste Fabrik bekommt den Auftrag", second, [(raider, 1), (other, 1), (raider, 2)])
    expect_queue(b, "behind: andere Fabrik unveraendert", fac, [(raider, 3)])
    repeat(second, 1)
    r = b.command("factory", [fac, second], behind=True, **{"def": con})
    accepted("behind: Dauerauftrag nur an der zweiten zaehlt nicht", r, 1)
    expect_queue(b, "behind: erste ohne Dauerauftrag bekommt ihn allein", fac, [(raider, 1), (con, 1), (raider, 2)])
    r = b.command("factory", [second, fac], behind=True, **{"def": con})
    accepted("behind: erste mit Dauerauftrag, alle Fabriken", r, 2)
    ok = b.wait(lambda: all(queue_of(b, f)[:1] == [(con, 1)] for f in (fac, second)), 8)
    verdict("behind: Dauerauftrag der ersten: beide vorn", ok,
            "%s / %s" % (queue_of(b, second), queue_of(b, fac)))
    repeat(second, 0)
    clear(second)
    clear(fac)

def catalog_tests(b, com):
    """Befehlskatalog der Auswahl und Zustandsbefehle; Rueckgelesen wird ueber command_descs aus der Engine."""
    r = b.select([com])
    states = [c for c in r.get("commands", []) if "states" in c]
    print("Katalog Commander: %d Befehle, davon %d Zustaende" % (len(r.get("commands", [])), len(states)))
    for c in r.get("commands", []):
        print("befehl", json.dumps({k: c[k] for k in c if k not in ("tooltip", "units")}))
    have = {c["id"] for c in states}
    if not verdict("Katalog: Zustandsbefehle aus der Engine", {FIRE_STATE, REPEAT, RETREAT, PRIORITY} <= have,
                   "IDs %s" % sorted(have)):
        return
    for name, cid, values in (("Feuerzustand", FIRE_STATE, (0, 2)), ("Wiederholen", REPEAT, (1, 0)),
                              ("Prioritaet", PRIORITY, (2, 0)), ("Rueckzug", RETREAT, (2, 0))):
        before = b.desc(cid)["value"]
        for want in values:
            reply = b.command("cmd", [com], cmd=cid, params=[want])
            ok = reply.get("text") == "accepted" and b.value(cid, want)
            b.sleep(1)
            verdict("cmd %s setzt %d" % (name, want), ok and b.desc(cid)["value"] == want,
                    "vorher %s, Antwort %s, Stand %s" % (before, json.dumps(reply), b.desc(cid).get("value")))
        # Schnell hintereinander: ZK darf nicht weiterzaehlen, der letzte Zielwert gilt.
        replies = [b.command("cmd", [com], cmd=cid, params=[v]) for v in (values[0], values[0], values[1], values[1])]
        b.sleep(2)
        verdict("cmd %s schnell wiederholt bleibt absolut" % name,
                all(x.get("text") == "accepted" for x in replies) and b.desc(cid)["value"] == values[1],
                "Stand %s erwartet %d" % (b.desc(cid).get("value"), values[1]))
        b.command("cmd", [com], cmd=cid, params=[before])
        b.value(cid, before)
    value = b.desc(FIRE_STATE)["value"]
    r = b.command("cmd", [com], cmd=FIRE_STATE, params=[7])
    b.sleep(1)
    verdict("cmd ungueltiger Wert: bad_value ohne Wirkung", r.get("code") == "bad_value"
            and b.desc(FIRE_STATE)["value"] == value, json.dumps(r))
    widget = [c for c in b.desc_all() if c["source"] == "widget"]
    print("widgeteigene Befehle:", [(c["id"], c["name"]) for c in widget])
    if verdict("Katalog: widgeteigener Rueckzugsbereich", any(c["id"] == RETREAT_ZONE for c in widget), ""):
        p = b.units[com]["pos"]
        r = b.command("cmd", [com], cmd=RETREAT_ZONE, params=[p[0], p[1], p[2]])
        verdict("cmd widgeteigen: Widget uebernimmt", r.get("via") == "widget" and r.get("offered") == 1
                and "units" not in r, json.dumps(r))
    for units in ([com, com], [-1], "x"):
        r = b.select(units)
        verdict("select %s: bad_units" % (units,), r.get("code") == "bad_units", json.dumps(r))
    r = b.select([])
    verdict("select leer: leerer Katalog", r.get("commands") == [], json.dumps(r)[:200])
    accepted("cmd mit leeren params (Stop)", b.command("cmd", [com], cmd=0, params=[]))

def resume(b, com):
    """Abgebrochene Baustelle (Nutzertest 26.11.): Bau beginnen, halten, mit repair und cmd 40 fortsetzen."""
    here = b.units[com]["pos"]
    before = {u["id"] for u in b.of("own", "energyfusion")}
    reply = {}
    for spot in ring(here, (130, 180, 240, 320)):
        reply = b.command("build", [com], target=spot, **{"def": "energyfusion"})
        if reply.get("code") != "build_blocked":
            break
    if not accepted("Baustelle angenommen", reply, 1):
        return
    new = lambda: [u for u in b.of("own", "energyfusion") if u["id"] not in before]
    if not verdict("Baustelle waechst", b.wait(lambda: bool(new()) and new()[0].get("build", 0) >= 0.03, 90),
                   str(new()[:1])):
        return
    uid = new()[0]["id"]
    share = lambda: b.units.get(uid, {}).get("build", 1.0)
    for name, send in (("repair", lambda: b.command("repair", [com], target_unit=uid)),
                       ("cmd 40", lambda: b.command("cmd", [com], cmd=REPAIR, params=[uid]))):
        b.command("stop", [com])
        b.sleep(2)
        a = share()
        b.sleep(3)
        verdict("Baustelle steht nach Halt (vor %s)" % name, share() <= a, "%s -> %s" % (a, share()))
        a = share()
        accepted("Baustelle fortsetzen mit %s angenommen" % name, send(), 1)
        grew = b.wait(lambda: share() >= a + 0.03, 40)
        verdict("Baustelle waechst weiter nach %s" % name, grew, "%s -> %s" % (a, share()))
        if name == "repair":
            # Rechtsklick auf die Baustelle, an der schon gebaut wird: NoDuplicateOrders faengt ihn ab.
            a = share()
            r = b.command("repair", [com], target_unit=uid, right=True)
            verdict("right erreicht die Widgets: doppelter Rechtsklick wird abgefangen",
                    r.get("via") == "widget", json.dumps(r))
            verdict("Baustelle waechst nach doppeltem Rechtsklick weiter",
                    b.wait(lambda: share() >= a + 0.03, 40), "%s -> %s" % (a, share()))
    b.command("stop", [com])

def orders(b, com):
    start = list(b.units[com]["pos"])
    size = b.hello["map_size"]
    sx, sz = (1 if start[0] < size[0] / 2 else -1), (1 if start[2] < size[1] / 2 else -1)
    target = [start[0] + 350 * sx, 0, start[2] + 200 * sz]
    for kind in ("move", "fight", "patrol"):
        begin, hp = list(b.units[com]["pos"]), b.units[com].get("hp", 1)
        accepted(kind + " angenommen", b.command(kind, [com, 31999], target=target), 1)
        ok = b.wait(lambda: dist(b.units[com]["pos"], target) < 90, 30)
        detail = "von %s nach %s Ziel %s" % (begin, b.units[com]["pos"], target)
        # fight und patrol greifen Gegner unterwegs an: dann beweist ein ausbleibendes Ankommen nichts.
        if not ok and kind != "move" and (b.of("enemy") or b.units[com].get("hp", 1) < hp):
            unchecked(kind + " wirkt", "Gegner greift ein; " + detail)
        else:
            verdict(kind + " wirkt", ok, detail)
        if kind == "move":
            second = [target[0], 0, target[2] + 200 * sz]
            accepted("move queue", b.command("move", [com], target=start, queue=False), 1)
            accepted("move queue angehaengt", b.command("move", [com], target=second, queue=True), 1)
            ok = b.wait(lambda: dist(b.units[com]["pos"], start) < 90, 30)
            ok2 = ok and b.wait(lambda: dist(b.units[com]["pos"], second) < 90, 30)
            verdict("queue wirkt (beide Ziele nacheinander)", ok2, "pos=%s" % b.units[com]["pos"])
        target = [start[0] + 50 * sx, 0, start[2] + 350 * sz] if kind == "move" else [start[0], 0, start[2]]
    b.command("move", [com], target=[start[0] + 600 * sx, 0, start[2]])
    b.sleep(1)
    accepted("stop angenommen", b.command("stop", [com]), 1)
    b.sleep(2)
    p = list(b.units[com]["pos"])
    b.sleep(3)
    verdict("stop wirkt", dist(p, b.units[com]["pos"]) < 3, "Bewegung danach %.1f" % dist(p, b.units[com]["pos"]))

def ground_attack(b, com):
    p = b.units[com]["pos"]
    mark = len(b.events)
    accepted("attack Boden angenommen", b.command("attack", [com], target=[p[0] + 120, 0, p[2] - 60]), 1)
    own = lambda k: [e for _, e in b.events[mark:] if e.get("unit") == com and e["k"] == k]
    b.wait(lambda: own("muzzle") and own("impact"), 25)
    verdict("events muzzle vom eigenen Commander", bool(own("muzzle")), str(own("muzzle")[:1]))
    if own("impact"):
        verdict("events impact vom eigenen Commander", True, str(own("impact")[:1]))
    else:  # das Zero-K-Gadget meldet Einschlaege nur fuer Waffen mit Einschlageffekt
        unchecked("events impact vom eigenen Commander", "kein Einschlag fuer %s" % sorted(
            {e["weapon"] for e in own("muzzle")}))
    b.command("stop", [com])

def enemies(b, army, enemy_start, seconds):
    """Schickt die Armee zum Gegner, greift den ersten gemeldeten Gegner an."""
    seen = lambda: b.of("enemy") + b.of("radar")
    if not army:
        unchecked("attack target_unit", "keine eigene Kampfeinheit")
        return
    accepted("fight zum Gegner", b.command("fight", army, target=enemy_start))
    if not b.wait(lambda: bool(seen()), seconds):
        unchecked("attack target_unit", "kein Gegner in %d s gesehen" % seconds)
        return
    radar = len(b.of("radar"))
    target = (b.of("enemy") or seen())[0]
    mark = len(b.events)
    alive = [i for i in army if i in b.units]
    r = b.command("attack", alive, target_unit=target["id"])
    if r.get("code") == "bad_target_unit":  # zwischen Snapshot und Befehl verschwunden
        b.wait(lambda: bool(b.of("enemy")), 30)
        target, alive = (b.of("enemy") or [target])[0], [i for i in army if i in b.units]
        r = b.command("attack", alive, target_unit=target["id"])
    accepted("attack target_unit angenommen", r)
    print("Gegner:", json.dumps(target), "Radarkontakte:", radar)
    end = time.monotonic() + 90
    fight = lambda: any(f > start and e.get("unit") in army for f, e in b.events[mark:])
    start = b.frame
    while time.monotonic() < end and not fight():
        b.sleep(2)
        alive = [i for i in army if i in b.units]
        if seen() and alive:
            b.command("attack", alive, target_unit=(b.of("enemy") or seen())[0]["id"])
    events = [e for _, e in b.events[mark:]]
    own = [e for e in events if e.get("unit") in army]
    print("Ereignisse seit dem Angriff: %d, von der Armee: %d, ohne Urheber: %d" % (
        len(events), len(own), sum("unit" not in e for e in events)))
    if own:
        verdict("attack Wirkung (die Armee feuert)", True, str(own[:2]))
    else:
        unchecked("attack Wirkung (die Armee feuert)", "kein Schuss der Armee in 90 s, noch %d Einheiten" %
                  len([i for i in army if i in b.units]))

def repair(b, com, fac):
    hurt = [u for u in b.of("own") + b.of("ally") if u["id"] != com and u.get("hp", 1) < 1]
    target = hurt[0]["id"] if hurt else fac
    if target is None:
        unchecked("repair", "kein Ziel")
        return
    before = b.units[target].get("hp")
    accepted("repair angenommen", b.command("repair", [com], target_unit=target), 1)
    if not hurt:
        unchecked("repair Wirkung", "keine beschaedigte eigene Einheit")
        return
    ok = b.wait(lambda: target in b.units and b.units[target].get("hp", 0) > before, 40)
    verdict("repair wirkt", ok, "hp %s -> %s" % (before, b.units.get(target, {}).get("hp")))

def first_messages(b, name):
    b.until(lambda m: m["msg"] == "snapshot", 120)
    kinds = [k for k in b.order if k != "status"]
    ok = kinds[0] == "hello" and "game" in kinds and "catalog" in kinds[:kinds.index("snapshot")]
    verdict(name, ok, str(kinds[:6]))

RAIDERS = 300
# Entfernt Zero-K in jedem Headless-Lauf selbst, auch mit der Bridge ohne W12 (ZKG-66, ZKG-78).
KNOWN_REMOVED = ("Distortion GL4", "Deferred rendering GL4", "Stop Self-D")
CMD_ATTACK = "20"
MOVING = ("10", "31109")  # CMD.MOVE; Zero-K macht daraus CMD_RAW_MOVE (cmd_raw_move.lua)

def probe(path):
    """Letzter Stand aus den ZKGP-Zeilen des Test-Widgets zkg_probe.lua."""
    state = {"com": {}, "units": {}, "count": {"notify": "0", "selection": "0"}, "selected": None, "log": ""}
    with open(path, errors="replace") as f:
        state["log"] = f.read()
    for line in state["log"].split("\n")[:-1]:  # die letzte Zeile kann noch unvollstaendig sein
        words = line.partition("ZKGP ")[2].split()
        if not words:
            continue
        if words[0] == "com":
            state["com"] = dict(w.split("=") for w in words[1:])
        elif words[0] == "u":
            for w in words[1:]:
                unit, cmd, x, z = w.split(":")
                state["units"].setdefault(int(unit), set()).add((cmd, int(x), int(z)))
        elif words[0] == "sel":
            state["selected"] = sorted(int(w) for w in words[1:])
        elif words[0] == "count":
            state["count"] = dict(w.split("=") for w in words[1:])
    return state

def keep_target(b, log, com, enemy):
    """Keep Target (cmd_keep_target.lua) merkt sich bei einem Bewegungsbefehl das laufende Angriffsziel."""
    show = lambda: json.dumps(probe(log)["com"])
    has_target = lambda: probe(log)["com"].get("tid") == str(enemy)
    untargeted = lambda c: c.get("tid") == "none"  # ohne Daten des Test-Widgets kein PASS
    verdict("W12 Ausgang: Commander ohne gesetztes Ziel", untargeted(probe(log)["com"]), show())
    # Mit queue setzt Keep Target beim Angriff selbst kein Ziel: so bleibt nur der Weg ueber die Bewegung.
    accepted("W12 attack (queue) angenommen", b.command("attack", [com], target_unit=enemy, queue=True), 1)
    b.sleep(2)
    c = probe(log)["com"]
    verdict("W12 Angriff laeuft, noch kein Ziel gesetzt", c.get("cmd") == CMD_ATTACK and untargeted(c), show())
    here = b.units[com]["pos"]
    size = b.hello["map_size"]
    away = [here[0] + (-250 if here[0] > size[0] / 2 else 250), 0, here[2]]
    accepted("W12 move angenommen", b.command("move", [com], target=away), 1)
    b.sleep(2)
    c = probe(log)["com"]
    verdict("W12 Keep Target wirkt: Bewegung laeuft, Angriffsziel bleibt gesetzt",
            c.get("cmd") in MOVING and has_target(), show() + " Gegner=%d" % enemy)
    accepted("W12 stop angenommen", b.command("stop", [com]), 1)
    b.sleep(2)
    # Nur mit Bridge-Weg aussagekraeftig: ohne ihn wurde nie ein Ziel gesetzt.
    verdict("W12 Keep Target wirkt: stop loescht das Ziel", untargeted(probe(log)["com"]), show())

def formation_load(b, log, units, name="W12 Formationslast", shift=0):
    """Ein Befehl je Einheit im Sendetakt des Clients (state/commands.gd: 32 Zeilen, 8000 Bytes, 50 ms).
    shift versetzt die Ziele, damit ein zweiter Durchgang eigene Ziele hat. Gemessen werden Dauer bis zur
    letzten Antwort, Spielframes in dieser Zeit und die groesste Luecke zwischen zwei Snapshots."""
    size = b.hello["map_size"]
    first = b.units[units[0]]["pos"]
    cx = int(first[0] + (-1200 if first[0] > size[0] / 2 else 1200))
    cz = int(min(max(first[2], 600), size[1] - 600))
    targets = {u: (cx + 32 * (i % 20) - 320 + shift, cz + 32 * (i // 20) - 240 + shift) for i, u in enumerate(units)}
    lines, ids = [], set()
    for u in units:
        lines.append(b.line("move", [u], target=[targets[u][0], 0, targets[u][1]]))
        ids.add(json.loads(lines[-1])["id"])
    replies, snapshots = {}, [time.monotonic()]
    def collect(m):
        if m["msg"] == "snapshot":
            snapshots.append(time.monotonic())
        if m.get("command_id") in ids:
            replies[m["command_id"]] = m
        return False
    bursts, rest, began, frame = 0, list(lines), time.monotonic(), b.frame
    while rest:
        burst, size_bytes = [], 0
        while rest and len(burst) < 32 and size_bytes + len(rest[0]) + 1 <= 8000:
            size_bytes += len(rest[0]) + 1
            burst.append(rest.pop(0))
        b.conn.sendall(b"".join(line + b"\n" for line in burst))
        bursts += 1
        end = time.monotonic() + 0.05
        b.until(lambda m: collect(m) or time.monotonic() >= end, 5)
    b.until(lambda m: collect(m) or len(replies) == len(ids), 30)
    took = time.monotonic() - began
    snapshots.append(time.monotonic())
    gap = max(late - early for early, late in zip(snapshots, snapshots[1:]))
    ok = sum(r.get("text") == "accepted" and r.get("units") == 1 for r in replies.values())
    verdict(name + ": alle Befehle angenommen", ok == len(units),
            "%d von %d in %d Paketen, %.1f s, %d Bytes, %d Frames, groesste Snapshot-Luecke %.2f s" % (
                ok, len(units), bursts, took, sum(len(line) + 1 for line in lines), b.frame - frame, gap))
    def arrived():
        seen = probe(log)["units"]
        return [u for u in units if any((x, z) == targets[u] for _, x, z in seen.get(u, ()))]
    end = time.monotonic() + 15
    while len(arrived()) < len(units) and time.monotonic() < end:
        b.sleep(1)
    got, seen = arrived(), probe(log)["units"]
    kinds = collections.Counter(c for u in got for c, x, z in seen[u] if (x, z) == targets[u])
    verdict(name + ": jede Einheit hat ihr Ziel in der Engine", len(got) == len(units),
            "%d von %d, Befehls-IDs %s" % (len(got), len(units), dict(kinds)))

def mirror(b, log, com, army):
    """Auswahlspiegelung (ADR 0011 W12): select erscheint in der Engine, Befehle an andere stellen sie nicht um."""
    chosen = sorted(army[:3])
    def engine(want, seconds=10):
        end = time.monotonic() + seconds
        while probe(log)["selected"] != want and time.monotonic() < end:
            b.sleep(0.5)
        return probe(log)["selected"] == want
    b.select(chosen)
    verdict("Spiegelung: select steht als Auswahl in der Engine", engine(chosen), str(probe(log)["selected"]))
    accepted("Spiegelung: Befehl an andere Einheit", b.command("stop", [com]), 1)
    b.sleep(2)
    verdict("Spiegelung: Auswahl nach dem Befehl wie vorher", probe(log)["selected"] == chosen,
            str(probe(log)["selected"]))
    r = b.select([])
    verdict("Spiegelung: leere Auswahl", r["msg"] == "command_descs" and engine([]),
            "%s %s" % (r["msg"], probe(log)["selected"]))

def wanted_speed(b, com, army):
    """Zero-K wanted speed (38825) over the bridge: a raider capped to the commander's speed drives slower;
    the cap also collects units of an earlier message marked "more"; without ctrl it is cleared again."""
    unit = next(u for u in army if u in b.units)
    size = b.hello["map_size"]
    def pace(name):
        here = list(b.units[unit]["pos"])
        step = -1100 if here[0] > size[0] / 2 else 1100
        accepted(name + ": move", b.command("move", [unit], target=[here[0] + step, 0, here[2]]), 1)
        b.sleep(2)
        start, frame = list(b.units[unit]["pos"]), b.frame
        b.sleep(3)
        speed = dist(start, b.units[unit]["pos"]) * 30 / max(b.frame - frame, 1)
        b.command("stop", [unit])
        b.sleep(2)
        return speed
    free = pace("Speed free")
    accepted("Speed: cap of raider and commander", b.command("cmd", [unit, com], cmd=38825, params=[], ctrl=True), 2)
    capped = pace("Speed capped")
    verdict("Speed: the raider drives at the commander's pace", 0 < capped < free * 0.75,
            "free %.1f, capped %.1f elmos/s" % (free, capped))
    accepted("Speed: clear", b.command("cmd", [unit], cmd=38825, params=[]), 1)
    cleared = pace("Speed cleared")
    verdict("Speed: cleared cap", cleared > free * 0.85, "free %.1f, cleared %.1f elmos/s" % (free, cleared))
    accepted("Speed: first part", b.command("cmd", [com], cmd=38825, params=[], ctrl=True, more=True), 1)
    accepted("Speed: second part", b.command("cmd", [unit], cmd=38825, params=[], ctrl=True), 1)
    parts = pace("Speed over two messages")
    verdict("Speed: units of a message marked more count", 0 < parts < free * 0.75,
            "free %.1f, capped %.1f elmos/s" % (free, parts))
    accepted("Speed: explicit value", b.command("cmd", [unit], cmd=38825, params=[-1]), 1)

def widget_error(b, log, com):
    """Befund B3 aus ZKG-78: scheitert widgetHandler:CommandNotify, gibt die Bridge nicht selbst aus."""
    flag = os.path.join(os.path.dirname(os.path.abspath(log)), "zkg_fehler.flag")
    here, size = list(b.units[com]["pos"]), b.hello["map_size"]
    goal = [here[0] + (-300 if here[0] > size[0] / 2 else 300), 0, here[2]]
    open(flag, "w").close()
    b.sleep(1)
    r = b.command("move", [com], target=goal)
    b.sleep(3)
    verdict("B3: Fehler in CommandNotify ergibt widget_error", r.get("code") == "widget_error", json.dumps(r))
    verdict("B3: keine eigene Ausgabe der Bridge", dist(here, b.units[com]["pos"]) < 5,
            "%s -> %s" % (here, b.units[com]["pos"]))
    os.remove(flag)
    b.sleep(1)
    accepted("B3 Gegenprobe: ohne Fehler angenommen", b.command("move", [com], target=goal), 1)
    verdict("B3 Gegenprobe: Einheit faehrt", b.wait(lambda: dist(here, b.units[com]["pos"]) > 40, 15),
            "%s -> %s" % (here, b.units[com]["pos"]))
    b.command("stop", [com])

def selected_load(b, log, army):
    """Dieselbe Last, waehrend die groesste Auswahl gespiegelt ist: je Befehl stellt die Bridge sie wieder her."""
    chosen = sorted(army[:256])
    b.select(chosen)
    b.sleep(2)
    before = int(probe(log)["count"]["selection"])
    formation_load(b, log, chosen, "Last mit 256 gewaehlten Einheiten", 16)
    b.sleep(2)
    state = probe(log)
    verdict("Last mit 256 gewaehlten Einheiten: Auswahl danach unveraendert", state["selected"] == chosen,
            "%d gewaehlt, SelectionChanged %d -> %s" % (len(state["selected"] or []), before,
                                                       state["count"]["selection"]))

def factory_error(b, log):
    """factory in Schritten (20, 5, 1): scheitert CommandNotify nach dem ersten, nennt widget_error die Teilausgabe."""
    flag = os.path.join(os.path.dirname(os.path.abspath(log)), "zkg_fehler_spaet.flag")
    factory = b.of("own", "factoryshield", True)[0]["id"]
    queued = lambda: sum(q["count"] for q in b.units[factory].get("queue", []) if q["def"] == "shieldraid")
    verdict("Teilausgabe Ausgang: Warteschlange leer", queued() == 0, str(queued()))
    open(flag, "w").close()
    b.sleep(1)
    r = b.command("factory", [factory], count=26, **{"def": "shieldraid"})
    b.sleep(2)
    verdict("Teilausgabe: widget_error nennt den ausgegebenen Teil",
            r.get("code") == "widget_error" and "Teil schon ausgegeben" in r.get("text", ""), json.dumps(r))
    verdict("Teilausgabe: genau der erste Schritt steht in der Warteschlange", queued() == 20, str(queued()))
    os.remove(flag)
    b.sleep(1)
    accepted("Teilausgabe: Aufraeumen angenommen", b.command("factory", [factory], count=20, remove=True,
                                                             **{"def": "shieldraid"}), 1)

def factory_repair(b, com):
    """ZKG-78 B2: cmd_guard_remove uebernimmt repair auf Einheiten aus Fabriken und gibt Fabriken nichts; die
    Bridge darf eine Fabrik deshalb nicht als erreicht zaehlen."""
    factory = b.of("own", "factoryshield", True)[0]["id"]
    verdict("B2 Katalog: Fabrik ohne repair, Commander mit", "repair" not in b.catalog["units"]["factoryshield"]["orders"]
            and "repair" in b.catalog["units"][b.units[com]["defid"]]["orders"],
            str(b.catalog["units"]["factoryshield"]["orders"]))
    old = {u["id"] for u in b.of("own", "shieldraid")}
    b.command("factory", [factory], **{"def": "shieldraid"})
    new = lambda: [u["id"] for u in b.of("own", "shieldraid", True) if u["id"] not in old]
    if not verdict("B2 Ausgang: Einheit aus der Fabrik", b.wait(new, 90), str(new())):
        return
    target = new()[0]
    r = b.command("repair", [factory], target_unit=target)
    verdict("B2 repair nur an die Fabrik: not_capable", r.get("code") == "not_capable", json.dumps(r))
    r = b.command("repair", [factory, com], target_unit=target)
    verdict("B2 gemischt: Fabrik uebergangen, ein Bauer angeboten", r.get("text") == "accepted"
            and r.get("skipped") == [factory] and r.get("units", r.get("offered")) == 1, json.dumps(r))
    b.command("stop", [com])

def stalled_select(b, units, seconds=60):
    """Voller Sendepuffer: der Client liest nicht; ein unveraendertes select bekommt trotzdem seine Antwort."""
    b.select(units)
    b.sleep(1)
    before = b.frame
    b.conn.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 65536)
    time.sleep(seconds)
    b.conn.sendall(json.dumps({"protocol_version": 6, "msg": "select", "units": units}).encode() + b"\n")
    frames = [before]
    def reply(m):
        if m["msg"] == "snapshot":
            frames.append(m["frame"])
        # Aeltere Meldungen aus dem Rueckstau zaehlen nicht.
        return m["msg"] == "command_descs" and m["units"] == units and m["frame"] >= before + 300
    r = b.until(reply, 30)
    b.until(lambda m: reply(m) and False, 5)  # die Snapshots nach dem Stau stehen hinter der Antwort
    gap = max([late - early for early, late in zip(frames, frames[1:])] or [0])
    verdict("Stau erreicht: Snapshots ausgelassen", gap >= 150, "groesste Luecke %d Frames" % gap)
    verdict("Stau: select bekommt command_descs", r is not None, "Frame %s, vor dem Stau %d" % (
        r and r["frame"], before))

def paused_command(b, log, com):
    """Befehl waehrend der Pause: ohne ZK-Fenster muss die Bridge weiter senden und annehmen."""
    flag = os.path.join(os.path.dirname(os.path.abspath(log)), "zkg_pause.flag")
    open(flag, "w").close()
    ok = b.until(lambda m: m["msg"] == "game" and m["paused"], 20) is not None
    if verdict("headless: Pause kommt als game an", ok, json.dumps(b.game)):
        frame, before = b.frame, b.count["snapshot"]
        b.sleep(3)
        verdict("headless: Bridge sendet in der Pause weiter", b.count["snapshot"] - before >= 5,
                "%d Snapshots in 3 s, Frame %d -> %d" % (b.count["snapshot"] - before, frame, b.frame))
        here = b.units[com]["pos"]
        size = b.hello["map_size"]
        goal = [here[0], 0, here[2] + (-300 if here[2] > size[1] / 2 else 300)]
        accepted("headless: Befehl in der Pause angenommen", b.command("move", [com], target=goal), 1)
    os.remove(flag)
    ok = b.until(lambda m: m["msg"] == "game" and not m["paused"], 20) is not None
    verdict("headless: Pause endet", ok, json.dumps(b.game))
    start = list(b.units[com]["pos"])
    verdict("headless: Befehl aus der Pause wirkt", b.wait(lambda: dist(b.units[com]["pos"], start) > 40, 15),
            "%s -> %s" % (start, b.units[com]["pos"]))

def widgets(args, srv):
    print("warte auf Bridge", flush=True)
    b = Bridge(srv)
    first_messages(b, "Anfang: hello zuerst, catalog vor snapshot")
    b.until(lambda m: b.game and b.game["phase"] == "running", 150)
    verdict("game running", bool(b.game) and b.game["phase"] == "running", json.dumps(b.game))
    ready = lambda: (bool(b.of("enemy", "energyfusion")) and len(b.of("own", "cloakraid", True)) >= RAIDERS
                     and bool(b.of("own", "factoryshield", True)) and any(u["defid"].startswith("dyn") for u in b.of("own")))
    if not verdict("Testaufbau: Commander, sichtbarer Gegner, %d Einheiten" % RAIDERS, b.wait(ready, 120),
                   "Gegner=%d Raider=%d" % (len(b.of("enemy", "energyfusion")), len(b.of("own", "cloakraid")))):
        return
    com = next(u["id"] for u in b.of("own") if u["defid"].startswith("dyn"))
    b.sleep(2)
    state = probe(args.widgets)
    for text in ("ZKG Bridge: Befehlsweg ueber widgetHandler:CommandNotify aktiv",):
        verdict("geladene Bridge meldet den Befehlsweg", text in state["log"], text)
    selections = int(state["count"]["selection"])
    keep_target(b, args.widgets, com, b.of("enemy", "energyfusion")[0]["id"])
    army = [u["id"] for u in b.of("own", "cloakraid", True)][:RAIDERS]
    formation_load(b, args.widgets, army)
    b.sleep(2)
    count = probe(args.widgets)["count"]
    verdict("W12 CommandNotify erreicht andere Widgets", int(count["notify"]) >= len(army) + 3,
            "%s Aufrufe beim Test-Widget" % count["notify"])
    verdict("W12 gespiegelte Auswahl erreicht SelectionChanged", int(count["selection"]) > selections,
            "%d Aufrufe vor den Befehlen, %s danach" % (selections, count["selection"]))
    selected_load(b, args.widgets, army)
    mirror(b, args.widgets, com, army)
    wanted_speed(b, com, army)
    widget_error(b, args.widgets, com)
    factory_error(b, args.widgets)
    stalled_select(b, sorted(army[:3]))
    paused_command(b, args.widgets, com)
    factory_repair(b, com)  # zuletzt: wartet auf die Fabrik, solange kann die Armee fuer stalled_select fallen
    b.sleep(1)
    state = probe(args.widgets)
    print("headless: Zaehler im Test-Widget:", json.dumps(state["count"]))
    removed = [line.partition("Removed widget: ")[2].strip() for line in state["log"].split("\n")
               if "Removed widget: " in line]
    print("von ZK entfernte Widgets:", removed)
    errors = [name for name in removed if name not in KNOWN_REMOVED] + [
        line for line in state["log"].split("\n")
        if "CommandNotify-Fehler" in line and "ZKG Testfehler" not in line
        or "Befehlsfehler" in line or "Error in CommandNotify" in line]
    verdict("keine Widget- oder Befehlsfehler im infolog", not errors, "; ".join(errors[:5]))
    print("Uebernahmen durch Widgets:", state["log"].count("von einem Widget uebernommen"))
    b.file.close(); b.conn.close()

def run(args, srv):
    print("warte auf Bridge", flush=True)
    b = Bridge(srv)
    first_messages(b, "Anfang: hello zuerst, catalog vor snapshot")
    print("hello:", json.dumps(b.hello))
    verdict("hello", b.hello["protocol_version"] == 6 and not b.hello["spectator"], "")
    types = b.catalog["units"]
    com_types = [n for n in types if n.startswith("dyn")]
    print("catalog: %d Bytes, %d Typen (%d dyn*), %d Waffen, %d Menueplaetze" % (
        b.max_catalog, len(types), len(com_types), len(b.catalog["weapons"]), len(b.catalog.get("menu", {}))))
    verdict("Ganzzahlen ohne Nachkommastelle", all(type(v) is int for v in (
        b.hello["protocol_version"], b.hello["my_team"], b.hello["map_size"][0])), str(b.hello["map_size"]))
    verdict("catalog Groesse unter 256 KiB", b.max_catalog < 256 * 1024, "%d Bytes" % b.max_catalog)
    menu = b.catalog.get("menu", {})
    sample = {n: menu.get(n) for n in ("staticmex", "energysolar", "factoryshield", "shieldraid", "striderhub",
                                        "turretlaser", "striderfunnelweb", "athena")}
    commander = types[com_types[0]] if com_types else {}
    verdict("catalog Auswahlfelder", types["staticmex"].get("rank") == 1 and types["shieldraid"].get("rank") == 3
            and types["shieldcon"].get("rank") == 2 and types[args.factory].get("rank") == 2
            and commander.get("commander") is True and commander.get("rank") == 3
            and types["planescout"].get("aircraft") is True and types["gunshiptrans"].get("transport") is True,
            json.dumps({n: {k: types.get(n, {}).get(k) for k in ("rank", "commander", "aircraft", "transport")}
                        for n in ("staticmex", "shieldraid", "shieldcon", args.factory, "planescout",
                                  "gunshiptrans")}))
    verdict("catalog menu", all(menu.get(n) for n in ("staticmex", "energysolar", args.factory)), json.dumps(sample))
    for n in ("staticmex", "energysolar", args.factory, "shieldcon", "shieldraid"):
        print("typ", n, json.dumps(types.get(n)))
    verdict("catalog build_options vollstaendig",
            all(set(t["build_options"]) <= set(types) and set(t["weapons"]) <= set(b.catalog["weapons"])
                for t in types.values()))
    b.until(lambda m: b.game and b.game["phase"] == "running" and b.mex is not None, 150)
    verdict("game running", bool(b.game) and b.game["phase"] == "running", json.dumps(b.game))
    verdict("mex_spots", bool(b.mex and b.mex["spots"]), "%d Punkte" % len(b.mex["spots"] if b.mex else []))
    b.wait(lambda: b.frame > 60 and any(u["defid"].startswith("dyn") for u in b.of("own")), 90)
    com = next(u["id"] for u in b.of("own") if u["defid"].startswith("dyn"))
    verdict("Commander im Katalog", b.units[com]["defid"] in types, json.dumps(b.units[com]))
    verdict("Start: kein Gegner ohne Sicht", not b.of("enemy") and not b.of("radar"),
            "enemy=%d radar=%d" % (len(b.of("enemy")), len(b.of("radar"))))
    print("economy:", json.dumps(b.economy))
    verdict("economy", bool(b.economy) and 0 <= b.economy["metal"]["storage"] < 5000, json.dumps(b.economy))
    t0, n0, f0 = time.monotonic(), b.count["snapshot"], b.frame
    b.sleep(5)
    dt = time.monotonic() - t0
    rate = (b.count["snapshot"] - n0) / dt
    verdict("Takt", 3 <= rate <= 12, "%.1f snapshot/s, %.1f Frames/s" % (rate, (b.frame - f0) / dt))
    start = list(b.units[com]["pos"])
    size = b.hello["map_size"]
    enemy_start = [size[0] - start[0], 0, size[1] - start[2]]
    negatives(b, com, enemy_start)
    b.sleep(1)
    verdict("Ablehnungen ohne Wirkung", dist(start, b.units[com]["pos"]) < 3, "")

    toward = 1 if start[2] < size[1] / 2 else -1
    fac = build(b, "build Fabrik", com, args.factory,
                ring([start[0], start[1], start[2] + 130 * toward], (0, 64, 128, 200)),
                facing=0 if toward > 0 else 2)
    raider = None
    if fac:
        ok = b.wait(lambda: b.units.get(fac, {}).get("idle") is True, 15)
        verdict("idle: Fabrik mit leerer Schlange", ok, json.dumps(b.units.get(fac)))
        group_tests(b, com, fac)
        set_group(b, [fac], 3)
        b.wait(lambda: groups(b, 3) == [fac], 8)
        raider = factory_tests(b, com, fac, types[args.factory]["build_options"])
        r = b.command("build", [com], target=b.units[fac]["pos"], **{"def": "energysolar"})
        verdict("build_blocked auf der Fabrik", r.get("code") == "build_blocked", json.dumps(r))
    if raider:
        # Zero-K "Inherit Factory Control Group" steht ab Werk aus (unit_start_state.lua:1212-1230).
        verdict("group: Fabrik behaelt ihre Gruppe, neue Einheiten erben sie nicht", groups(b, 3) == [fac]
                and bool(b.of("own", raider, True)), "Gruppe 3 %s" % groups(b, 3))
        set_group(b, [], 3)
    spots = sorted(b.mex["spots"], key=lambda s: dist(s, b.units[com]["pos"]))
    mex = build(b, "build Mex auf Metallpunkt", com, "staticmex", [s[:3] for s in spots[:3]])
    if mex:
        d = min(dist(b.units[mex]["pos"], s) for s in spots)
        verdict("Mex steht auf dem Punkt", d < 24, "Abstand %.1f" % d)
    here = b.units[com]["pos"]
    solar = build(b, "build Solar (queue)", com, "energysolar", ring(here, (110, 160, 230, 300)), queue=True)
    if mex and solar:
        print("economy nach Bau:", json.dumps(b.economy))
    b.command("stop", [com])
    catalog_tests(b, com)
    orders(b, com)
    ground_attack(b, com)
    resume(b, com)  # zuletzt: eine liegende Baustelle wuerde einen Bauer auf Patrouille festhalten
    repair(b, com, fac)
    if fac:  # nach den Gefechtsproben: baut eine zweite Fabrik und versetzt den Commander
        factory_behind(b, com, fac, types[args.factory]["build_options"], args.factory)
    army = [u["id"] for u in b.of("own", raider, True)] if raider else []
    enemies(b, army, enemy_start, args.enemy_wait)
    print("Sicht am Ende:", dict(collections.Counter(u["visibility"] for u in b.units.values())),
          "unit_removed:", dict(b.removed_reasons))

    r = b.raw(b"x" * 5000)
    rest = b.file.read()
    verdict("line_too_long mit Trennung", r.get("code") == "line_too_long" and rest is not None, json.dumps(r))
    b.file.close(); b.conn.close()
    old = b
    b = Bridge(srv)
    first_messages(b, "Reconnect: hello zuerst, catalog vor snapshot")
    b.until(lambda m: b.mex is not None and b.count["snapshot"] >= 2, 20)
    ok = b.mex is not None and b.count["unit_created"] >= len(b.units) > 0
    verdict("Reconnect: Stand neu", ok, "unit_created=%d Einheiten=%d" % (b.count["unit_created"], len(b.units)))
    accepted("Reconnect: id und seq neu", b.raw(old.line("stop", [com], id="e2e-1", seq=1)), 1)
    b.seq = 1
    if args.end_wait:
        print("warte auf Spielende", flush=True)
        if b.until(lambda m: m["msg"] == "game" and m["phase"] == "over", args.end_wait):
            verdict("game over", "result" in b.game and "winners" in b.game, json.dumps(b.game))
            r = b.command("stop", [com])
            verdict("nach Spielende not_running", r.get("code") == "not_running", json.dumps(r))
        else:
            unchecked("game over", "kein Spielende in %d s" % args.end_wait)
    else:
        unchecked("game over", "--end-wait 0")
    print("Ereignisse:", dict(Bridge.event_kinds), "Waffen:", dict(Bridge.event_weapons.most_common(12)))
    b.file.close(); b.conn.close()
    print("gemeldete Typen ohne Katalogeintrag:", sorted(Bridge.unknown))

def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--factory", default="factoryshield")
    p.add_argument("--end-wait", type=int, default=0)
    p.add_argument("--enemy-wait", type=int, default=240)
    p.add_argument("--widgets", default="", help="infolog.txt der Engine")
    p.add_argument("--port", type=int, default=47800)
    args = p.parse_args()
    srv = socket.socket()
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("127.0.0.1", args.port))
    srv.listen(1)
    srv.settimeout(300)
    try:
        (widgets if args.widgets else run)(args, srv)
    except Exception as e:  # Abbruch zaehlt als Fehler, die bisherigen Ergebnisse bleiben sichtbar
        verdict("Ablauf", False, "%s: %s" % (type(e).__name__, e))
    finally:
        srv.close()
    verdict("Vertrag und Sicht in allen Nachrichten", not Bridge.violations, "; ".join(Bridge.violations[:10]))
    tally = collections.Counter(results.values())
    print("ERGEBNIS: %s (%s)" % ("FAIL" if tally["FAIL"] else "PASS",
                                 ", ".join("%s %d" % (k, v) for k, v in sorted(tally.items()))))
    return 1 if tally["FAIL"] else 0

if __name__ == "__main__":
    sys.exit(main())
