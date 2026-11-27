#!/usr/bin/env python3
"""Gegenstelle fuer tests/couple_run.py sight: prueft das Sichtraster der echten Bridge und misst die Datenmenge.
Prueft Form und Reihenfolge (hello mit sight_grid, erst volles Raster, dann nur geaenderte Zeilen, neu nach
Reconnect, genau einmal neu nach dem Wechsel des Zuschauers in die andere Allianz) und die Obergrenze der
Sichtregel: jedes gesetzte Bit liegt in Reichweite einer Einheit der gerade eigenen
Allianz (Katalog sensors oder der hoehere Laufzeitwert laut Sichtprobe, Spielraum MARGIN). Prueft ausserdem die
Rueckgabewerte von Spring.GetPositionLosState aus dem infolog. Prueft das Einheitenfeld sensors (nie fuer Gegner,
nur Abweichungen vom Katalog, Werte wie in der Sichtprobe, beim Commander spaetestens nach SENSOR_WAIT) und
misst seine Bytes. Endet mit der Zeile "ZKGS fertig" der Sichtprobe."""
import argparse, json, os, re, socket, statistics, sys, time

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_protocol as tp

MARGIN = 128       # Elmos: Zellraster der Engine, halbe Zelle, Bewegung
HISTORY = 2.0      # Sekunden, in denen eine Einheit ein Bit noch erklaert (Alter eines Durchgangs)
RECONNECT = 15.0   # Sekunden nach dem ersten vollen Raster wird einmal getrennt
NAMES = (("los", 1), ("radar", 2), ("jammer", 4))
SENSOR_NAMES = ("los", "radar", "jammer", "sonar")
SENSOR_WAIT = 3.0  # Sekunden, nach denen eine eigene Einheit abgefragt sein muss

def infolog(path):
    try:
        with open(path, errors="replace") as f:
            return f.read()
    except OSError:
        return ""

class Check:
    def __init__(self):
        self.failures, self.sensors, self.seen = [], {}, []  # seen: (Zeit, x, z, Typ, Allianz)
        self.open = []  # Bits ueber den Katalogwerten: (Name, Spalte, Zeile, x, z, eigene Einheiten)
        self.bits = {1: 0, 2: 0, 4: 0}
        self.messages = []  # (Zeit, Verbindung, full, Zeilen, Bytes des Felds, Bytes der Zeile)
        self.spectating = 0  # Rastermeldungen nach dem Wechsel zum Zuschauer
        self.ally, self.teams = 0, {}  # Allianz des Rasters; Team -> Allianz laut hello
        self.switches, self.new_bits = 0, {1: 0, 2: 0, 4: 0}  # volle Raster nach Allianzwechsel; Bits danach
        self.first = {}       # (Verbindung, Einheit, Allianz) -> erstmals als eigene Allianz gesehen
        self.reported = {}    # (Allianz, Typ, Feld) -> Eintraege mit diesem Feld
        self.commanders = []  # (Allianz, Typ, sensors) eigener Commander nach SENSOR_WAIT
        self.enemies = {}     # (Allianz, Typ) -> Eintraege gegnerischer Einheiten in Sicht
        self.field_bytes = []      # (Felder, Bytes der Felder, Bytes der Snapshotzeile)

    def unit(self, u, connection, now):
        """Einheitenfeld sensors; dass Gegner es nie tragen, prueft zusaetzlich tp.check je Meldung."""
        name, values = u["defid"], u.get("sensors")
        if u["visibility"] not in ("own", "ally"):
            if values is not None: self.fail("sensors beim Gegner: %s" % u)
            if u["visibility"] == "enemy":
                key = self.teams.get(u["team"]), name
                self.enemies[key] = self.enemies.get(key, 0) + 1
            return
        ally = self.teams.get(u["team"])
        first = self.first.setdefault((connection, u["id"], ally), now)
        if name.startswith("dyn") and now - first > SENSOR_WAIT: self.commanders.append((ally, name, values))
        for key, value in (values or {}).items():
            if abs(value - self.sensors.get(name, {}).get(key, 0)) < 1:
                self.fail("sensors %s ohne Abweichung: %s=%s" % (name, key, value))
        if values:
            entry = ally, name, tuple(sorted(values.items()))
            self.reported[entry] = self.reported.get(entry, 0) + 1

    def sensor_report(self, text):
        """Gemeldete Felder gegen die Abweichungen, die sich aus den Zeilen der Sichtprobe selbst ergeben."""
        possible = {}  # (Allianz, Typ) -> je Probenzeile das Feld, das dazu gehoert (leer: keine Abweichung)
        for ally, typ, *found in re.findall(
                r"ZKGS sensor ally=(\d+) typ=(\w+) los=(\d+) radar=(\d+) jammer=(\d+) sonar=(\d+)", text):
            data = self.sensors.get(typ, {})
            possible.setdefault((int(ally), typ), []).append(
                {k: v for k, v in zip(SENSOR_NAMES, map(int, found)) if abs(v - data.get(k, 0)) >= 1})
        for (ally, typ, field), count in sorted(self.reported.items()):
            print("gemeldet: ally %d %s %s (Katalog %s) in %d Eintraegen" % (
                ally, typ, dict(field), self.sensors.get(typ), count))
            if dict(field) not in possible.get((ally, typ), []):
                self.fail("Feld passt zu keiner Zeile der Sichtprobe: ally %d %s %s (%s)" % (
                    ally, typ, dict(field), possible.get((ally, typ))))
        for ally, typ, values in self.commanders:
            if (values or {}) not in possible.get((ally, typ), []):
                self.fail("Commander %s ally %d: sensors %s statt %s" % (typ, ally, values, possible.get((ally, typ))))
        deviating = sorted({ally for ally, _, values in self.commanders if values})
        if deviating != [0, 1]: self.fail("abweichender Commander nicht in beiden Allianzen gemeldet: %s" % deviating)
        allies = sorted({entry[0] for entry in self.commanders})
        # Gegner in Sicht, deren Werte laut jeder Probenzeile abweichen: nur an ihnen greift die Sichtregel.
        hidden = {key: n for key, n in self.enemies.items() if possible.get(key) and all(possible[key])}
        print("Commandereintraege geprueft %d (Allianzen %s), abweichende Gegner in Sicht %s" % (
            len(self.commanders), allies, hidden))
        if allies != [0, 1]: self.fail("Commander nicht in beiden Allianzen geprueft: %s" % allies)
        if not hidden: self.fail("nie ein abweichender Gegner in Sicht: Sichtregel ungeprueft")
        if not self.field_bytes: return
        counts, sizes, lines = (sorted(column) for column in zip(*self.field_bytes))
        print("sensors je Snapshot (%d Snapshots): Felder Median %d, max %d; Bytes Median %d, max %d; "
              "Anteil an allen Snapshotbytes %.2f %% (Snapshotzeile Median %d Bytes)" % (
                  len(sizes), statistics.median(counts), counts[-1], statistics.median(sizes), sizes[-1],
                  100 * sum(sizes) / sum(lines), statistics.median(lines)))

    def fail(self, text):
        if len(self.failures) < 20: print("FAIL", text)
        self.failures.append(text)

    def rule(self, cells, rows, cell, now):
        self.seen = [s for s in self.seen if now - s[0] <= HISTORY]
        own = [s for s in self.seen if s[4] == self.ally]
        for row in rows:
            z = (row + 0.5) * cell
            for name, bit in NAMES:
                near = [(s[1], (self.sensors.get(s[3], {})[name] + MARGIN) ** 2 - (z - s[2]) ** 2)
                        for s in own if name in self.sensors.get(s[3], {})]
                near = [n for n in near if n[1] >= 0]
                for col, value in enumerate(cells[row]):
                    if not value & bit: continue
                    self.bits[bit] += 1
                    if self.switches: self.new_bits[bit] += 1
                    x = (col + 0.5) * cell
                    if not any((x - ux) ** 2 <= left for ux, left in near):
                        self.open.append((name, col, row, x, z, own))

    def runtime(self, text):
        """Nachpruefung der offenen Bits mit den Laufzeitwerten der Sichtprobe."""
        values, higher = {}, []
        for ally, typ, *found in re.findall(
                r"ZKGS sensor ally=(\d+) typ=(\w+) los=(\d+) radar=(\d+) jammer=(\d+)", text):
            for (name, _), value in zip(NAMES, map(int, found)):
                key = int(ally), typ, name
                values[key] = max(value, values.get(key, 0))
        for (ally, typ, name), value in sorted(values.items()):
            data = self.sensors.get(typ, {}).get(name, 0)
            if value > data: higher.append("ally %d %s %s Katalog %d, Laufzeit %d" % (ally, typ, name, data, value))
        print("Laufzeit ueber Katalog:", "; ".join(higher) or "nichts")
        explained = 0
        for name, col, row, x, z, seen in self.open:
            if any((x - s[1]) ** 2 + (z - s[2]) ** 2 <= (values.get((s[4], s[3], name), 0) + MARGIN) ** 2
                   for s in seen if values.get((s[4], s[3], name))):
                explained += 1
            else:
                self.fail("Bit %s ohne eigene Quelle: Zelle %d,%d (x=%d z=%d)" % (name, col, row, x, z))
        print("Bits ueber den Katalogwerten: %d, davon durch Laufzeitwerte erklaert %d" % (len(self.open), explained))

    def engine(self, text):
        """Erwartete Rueckgabewerte: (inLos oder inRadar, inLos, inRadar, inJammer)."""
        found = {(who, point, ally): (ok == "true", values) for who, point, ally, ok, values in re.findall(
            r"ZKGS (\w+) punkt=(\w+) x=\d+ z=\d+ ally=(\w+) ok=(\w+) werte=(.*)", text)}
        none, seen = "false,false,false,false", len(found)
        if seen != 42: self.fail("Sichtprobe: %d statt 42 Punktwerte" % seen)
        def want(who, point, ally, index, value):
            ok, values = found.get((who, point, ally), (False, ""))
            if not ok or values.split(",")[index:index + 1] != [value]:
                self.fail("GetPositionLosState %s %s ally=%s: Wert %d ist nicht %s (%s)" % (
                    who, point, ally, index + 1, value, values))
        for (who, point, ally), (ok, values) in found.items():
            if who == "spieler" and ally == "1" and (ok or "Invalid allyTeam" not in values):
                self.fail("Spieler darf fremdes Ally-Team abfragen: %s %s" % (point, values))
            if who == "spieler" and ally == "ohne" and found.get((who, point, "0")) != (ok, values):
                self.fail("Spieler: ohne Argument weicht ab: %s" % point)
            if who == "zuschauer" and ally == "ohne" and values != "true,true,true,true":
                self.fail("Zuschauer ohne Argument: %s %s" % (point, values))
        for who in ("spieler", "zuschauer"):
            want(who, "eigener_jammer", "0", 3, "true")
            want(who, "radar_mit_gegnerjammer", "0", 2, "true")
            want(who, "radar_mit_gegnerjammer", "0", 3, "false")  # Gegner-Stoersender bleibt unsichtbar
            for point in ("gegner_radar", "gegner_jammer", "nirgends"):
                if found.get((who, point, "0"), (False, ""))[1] != none:
                    self.fail("%s: Gegnerabdeckung bei %s sichtbar" % (who, point))
        want("zuschauer", "gegner_radar", "1", 2, "true")      # Gegenprobe: die Gegnersensoren arbeiten
        want("zuschauer", "gegner_jammer", "1", 3, "true")
        want("zuschauer", "radar_mit_gegnerjammer", "1", 3, "true")

def run(port, log, timeout):
    c = Check()
    server = socket.socket()
    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    server.bind(("127.0.0.1", port))
    server.listen(1)
    end = time.monotonic() + timeout
    connection, reconnected, done, watching = 0, False, False, False
    while not done and time.monotonic() < end:
        server.settimeout(max(1.0, end - time.monotonic()))
        conn, _ = server.accept()
        connection += 1
        print("Verbindung", connection)
        grid, cells, buf, first, snapshots = None, {}, b"", None, 0
        conn.settimeout(30)
        with conn:
            while not done and time.monotonic() < end:
                chunk = conn.recv(65536)
                if not chunk:
                    c.fail("Bridge hat getrennt")
                    break
                buf += chunk
                *lines, buf = buf.split(b"\n")
                now = time.monotonic()
                for raw in lines:
                    m = json.loads(raw)
                    errors = tp.check(m, m.get("msg"))
                    if errors: c.fail("%s" % errors)
                    if m["msg"] == "hello":
                        grid = m.get("sight_grid")
                        print("hello sight_grid", grid, "map_size", m["map_size"])
                        c.teams = {t["id"]: t["ally_team"] for t in m["teams"]}
                        if not grid: c.fail("hello ohne sight_grid")
                    elif m["msg"] == "catalog":
                        c.sensors = {k: v.get("sensors", {}) for k, v in m["units"].items()}
                        for name in ("dyntrainer_strike_base",):
                            print(" sensors", name, c.sensors.get(name))
                        print("catalog %d Bytes, %d von %d Typen mit sensors" % (
                            len(raw) + 1, sum(1 for v in c.sensors.values() if v), len(c.sensors)))
                        for name in ("shieldraid", "staticradar", "staticjammer", "cloakraid"):
                            print(" sensors", name, c.sensors.get(name))
                        if len(raw) + 1 >= 256 * 1024: c.fail("catalog zu gross")
                    elif m["msg"] == "snapshot":
                        snapshots += 1
                        found = re.findall(rb',"sensors":\{[^}]*\}', raw)
                        c.field_bytes.append((len(found), sum(map(len, found)), len(raw) + 1))
                        for u in m["units"]: c.unit(u, connection, now)
                        for u in m["units"]:
                            if u["visibility"] in ("own", "ally"):
                                c.seen.append((now, u["pos"][0], u["pos"][2], u["defid"], c.teams.get(u["team"])))
                        sight = m.get("sight")
                        if not sight: continue
                        if first is None:
                            first = now
                            if not sight["full"]: c.fail("erstes Raster nicht voll")
                        elif sight["full"]:
                            if not c.switches and "ZKGS allianzwechsel" in infolog(log):
                                c.switches, c.ally = 1, 1
                                print("volles Raster nach Allianzwechsel in Verbindung %d" % connection)
                            else:
                                c.fail("weiteres volles Raster in Verbindung %d" % connection)
                        before = {k: list(v) for k, v in cells.items()}
                        try:
                            tp.apply_sight(cells, sight, grid["size"])
                        except AssertionError as error:
                            c.fail("Raster: %s" % error)
                            continue
                        if not sight["full"] and any(before[r] == cells[r] for r, _ in sight["rows"]):
                            c.fail("unveraenderte Zeile gesendet")
                        c.rule(cells, [r for r, _ in sight["rows"]], grid["cell"], now)
                        c.messages.append((now, connection, sight["full"], len(sight["rows"]),
                                           len(json.dumps(sight, separators=(",", ":"))) + 9, len(raw) + 1))
                        if watching: c.spectating += 1
                if first and not reconnected and now - first > RECONNECT:
                    reconnected = True
                    break
                text = infolog(log)
                done, watching = "ZKGS fertig" in text, "ZKGS zuschauer zustand" in text
        if connection == 1 and not reconnected: break
    # Nach dem Ende der Probe: alle Zeilen des letzten Stands noch einmal gegen die letzten Einheiten
    text = infolog(log)
    for line in text.splitlines():
        if "ZKGS" in line or "ZKG Bridge: Sichtgitter" in line or "ZKG Bridge: catalog" in line \
                or "ZKG Bridge: Sensoren" in line:
            print(line)
    if not done: c.fail("Sichtprobe nicht fertig")
    c.runtime(text)
    c.sensor_report(text)
    c.engine(text)
    if not re.search(r"ZKGS wechsel zustand spectator=true fullview=true myAllyTeam=1\b", text):
        c.fail("Zuschauer ist nicht mit Vollsicht in Allianz 1")
    print("volle Raster nach Allianzwechsel:", c.switches)
    if c.switches != 1: c.fail("Allianzwechsel: %d statt 1 volles Raster" % c.switches)
    if not all(c.new_bits.values()): c.fail("nach dem Allianzwechsel kam ein Bit nie vor: %s" % c.new_bits)
    print("gesetzte Bits nach dem Allianzwechsel", c.new_bits)
    print("Rastermeldungen als Zuschauer mit Vollsicht:", c.spectating)
    if not c.spectating: c.fail("kein Raster als Zuschauer geprueft")
    if connection < 2: c.fail("kein Reconnect geprueft")
    if not all(c.bits.values()): c.fail("ein Bit kam nie vor: %s" % c.bits)
    full = [m for m in c.messages if m[2]]
    diff = [m for m in c.messages if not m[2]]
    print("Rastermeldungen %d (voll %d, Differenz %d), geprueft gesetzte Bits %s" % (
        len(c.messages), len(full), len(diff), c.bits))
    for m in full: print("voll: Zeilen %d, Feld sight %d Bytes, Snapshotzeile %d Bytes" % (m[3], m[4], m[5]))
    if diff:
        sizes = sorted(m[4] for m in diff)
        print("Differenz: Feld sight Bytes Median %d, p95 %d, max %d; Zeilen Median %d, max %d" % (
            statistics.median(sizes), sizes[int(0.95 * (len(sizes) - 1))], sizes[-1],
            statistics.median(m[3] for m in diff), max(m[3] for m in diff)))
        for number in sorted({m[1] for m in c.messages}):
            part = [m for m in c.messages if m[1] == number]
            if len(part) < 3: continue
            span = part[-1][0] - part[0][0]
            gaps = [b[0] - a[0] for a, b in zip(part, part[1:])]
            rate = [sum(n[4] for n in part if 0 <= n[0] - m[0] < 1.0) for m in part[1:]]
            print("Verbindung %d: %.1f s, %.2f Rastermeldungen/s, sight %.0f Bytes/s im Mittel, "
                  "hoechstens %d Bytes in 1 s, Abstand min %.3f / Median %.3f s" % (
                      number, span, (len(part) - 1) / span, sum(m[4] for m in part[1:]) / span, max(rate),
                      min(gaps), statistics.median(gaps)))
    print("FAILURES %d" % len(c.failures))
    return 1 if c.failures else 0

if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--port", type=int, default=47800)
    ap.add_argument("--infolog", required=True)
    ap.add_argument("--timeout", type=float, default=600)
    a = ap.parse_args()
    sys.exit(run(a.port, a.infolog, a.timeout))
