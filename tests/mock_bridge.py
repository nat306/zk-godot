#!/usr/bin/env python3
"""Mock der Bridge: verbindet zu 127.0.0.1:PORT, sendet hello, status, Einheitenmeldungen und
Snapshots und beantwortet command (move) nach protocol/PROTOCOL.md (Zeilen-JSON)."""
import argparse, json, math, os, re, select, socket, struct, time

OWN, ENEMY = 101, 205
MAP = (8192, 8192)
MAX_LINE = 4096

def line(obj):
    return (json.dumps(obj, separators=(",", ":")) + "\n").encode()

def msg(kind, **fields):
    return {"protocol_version": 0, "msg": kind, **fields}

def is_number(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v)

def is_integer(v):
    return is_number(v) and v == int(v)

class Bridge:
    MAP = MAP

    def __init__(self):
        self.units = {
            OWN: {"id": OWN, "defid": "armcom", "team": 0, "pos": [512.0, 30.0, 640.0], "dir": 0.0, "visibility": "own"},
            ENEMY: {"id": ENEMY, "defid": "corcom", "team": 1, "pos": [2048.0, 30.0, 1900.0], "dir": 0.0, "visibility": "enemy"},
        }
        self.targets, self.ids, self.last_seq = {}, set(), 0

    def handle(self, raw):
        """Antwort auf eine Client-Zeile; Reihenfolge der Pruefungen wie im Widget."""
        def error(code, cid=None):
            return msg("error", code=code, text=code, **({"command_id": cid} if cid else {}))
        try:
            m = json.loads(raw)
            assert isinstance(m, dict)
        except Exception:
            return error("bad_json")
        if m.get("protocol_version") != 0: return error("bad_version")
        if m.get("msg") != "command": return error("bad_message")
        cid = m.get("id")
        if not isinstance(cid, str) or not re.fullmatch(r"[A-Za-z0-9_.:-]{1,64}", cid): return error("bad_id")
        if cid in self.ids: return error("duplicate_id", cid)
        seq = m.get("seq")
        if not is_integer(seq) or not self.last_seq < seq <= 2 ** 53: return error("bad_seq", cid)
        self.last_seq = seq
        self.ids.add(cid)
        if m.get("type") != "move": return error("bad_type", cid)
        unit = m.get("unit")
        if not is_integer(unit) or unit < 0: return error("bad_unit", cid)
        t = m.get("target")
        if not (isinstance(t, list) and len(t) == 3 and all(map(is_number, t))
                and 0 <= t[0] <= self.MAP[0] and 0 <= t[2] <= self.MAP[1]):
            return error("bad_target", cid)
        if unit not in self.units or self.units[unit]["visibility"] != "own": return error("not_own_unit", cid)
        self.targets[unit] = t
        return msg("status", text="accepted", command_id=cid)

    def step(self, dist):
        for uid, t in list(self.targets.items()):
            p = self.units[uid]["pos"]
            dx, dz = t[0] - p[0], t[2] - p[2]
            d = math.hypot(dx, dz)
            if d > 0: self.units[uid]["dir"] = round(math.atan2(dx, dz), 3)
            if d <= dist:
                p[0], p[2] = t[0], t[2]
                del self.targets[uid]
            else:
                p[0] += dx / d * dist
                p[2] += dz / d * dist

class Showcase(Bridge):
    """Szene fuer Bildvergleiche auf Red Comet (6144 x 4096): Bandit-Trupp, Aspis mit Schild, Fabrik,
    Gebaeude, Verbuendete, Gegner, Radarpunkt. Hoehen aus assets-extern, sonst 0. Einheiten laufen Schleifen."""
    MAP = (6144, 4096)

    def __init__(self, assets=None):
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
        def u(i, defid, vis, x, z, d=0.0, team=0):
            return {"id": i, "defid": defid, "team": team, "pos": [x, self.y(x, z), z], "dir": d, "visibility": vis}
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
                  {"id": 150, "defid": "", "team": -1, "pos": [2100.0, 0.0, 2500.0], "dir": 0.0, "visibility": "radar"}]
        self.units = {x["id"]: x for x in units}
        self.home = {x["id"]: list(x["pos"]) for x in units}
        self.targets, self.ids, self.last_seq = {}, set(), 0
        # Patrouillen: Trupp und Gegner laufen zwischen Heimat und Ziel hin und her.
        self.patrol = {i: [self.home[i][0] + 260, 0, self.home[i][2] - 330] for i in range(102, 108)}
        self.patrol.update({i: [self.home[i][0] - 300, 0, self.home[i][2] + 260] for i in (140, 141, 142)})
        self.patrol[130] = [1300, 0, 3250]
        self.patrol[131] = [1350, 0, 3300]

    def y(self, x, z):
        if not self.heights: return 0.0
        w, hs = self.heights
        fx, fz = min(max(x / 8, 0), w - 1.001), min(max(z / 8, 0), len(hs) // w - 1.001)
        ix, iz = int(fx), int(fz); tx, tz = fx - ix, fz - iz; i = iz * w + ix
        a = hs[i] + (hs[i + 1] - hs[i]) * tx; b = hs[i + w] + (hs[i + w + 1] - hs[i + w]) * tx
        return round(a + (b - a) * tz, 2)

    def step(self, dist):
        for uid, goal in self.patrol.items():
            if uid not in self.targets and uid in self.units:
                p = self.units[uid]["pos"]
                home = self.home[uid]
                at_home = math.hypot(p[0] - home[0], p[2] - home[2]) < 1
                self.targets[uid] = list(goal) if at_home else list(home)
        super().step(dist)
        for x in self.units.values():
            if x["visibility"] != "radar":
                x["pos"][1] = self.y(x["pos"][0], x["pos"][2])

def connect(port, wait):
    """Verbindet zum lauschenden Client; versucht es bis zu wait Sekunden erneut."""
    deadline = time.monotonic() + wait
    while True:
        try:
            return socket.create_connection(("127.0.0.1", port), timeout=5)
        except ConnectionRefusedError:
            if time.monotonic() >= deadline: raise
            time.sleep(0.1)

def run(port, frames, interval, speed=20.0, scene=None, assets=None, wait=0.0):
    """frames Snapshots im Abstand interval; endet frueher, wenn der Client trennt."""
    bridge, buf = (Showcase(assets) if scene == "showcase" else Bridge()), b""
    mapname = "Red Comet" if scene == "showcase" else "Mock Map"
    with connect(port, wait) as s:
        try:
            s.sendall(line(msg("hello", protocol=0, engine="Recoil-mock", game="Zero-K",
                               map=mapname, map_size=list(bridge.MAP))))
            for u in bridge.units.values():
                s.sendall(line(msg("unit_created", frame=0, unit=u)))
            for f in range(frames):
                if f % 10 == 0:
                    s.sendall(line(msg("status", text="frame %d" % (f * 3), frame=f * 3)))
                if f == frames // 2 and ENEMY in bridge.units and scene is None:
                    del bridge.units[ENEMY]
                    s.sendall(line(msg("unit_removed", frame=f * 3, id=ENEMY)))
                s.sendall(line(msg("snapshot", frame=f * 3, units=list(bridge.units.values()))))
                end = time.monotonic() + interval
                while (left := end - time.monotonic()) > 0:
                    if not select.select([s], [], [], left)[0]: break
                    chunk = s.recv(4096)
                    if not chunk: return
                    buf += chunk
                    while b"\n" in buf and buf.index(b"\n") <= MAX_LINE:
                        raw, buf = buf.split(b"\n", 1)
                        s.sendall(line(bridge.handle(raw)))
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
    ap.add_argument("--scene", choices=["showcase"], help="Bildszene auf Red Comet statt der Testszene")
    ap.add_argument("--assets", help="assets-extern fuer Gelaendehoehen der Szene")
    ap.add_argument("--speed", type=float, default=20.0, help="Elmos je Snapshot")
    ap.add_argument("--wait", type=float, default=0.0, help="Sekunden auf den lauschenden Client warten")
    a = ap.parse_args()
    run(a.port, a.frames, a.interval, a.speed, a.scene, a.assets, a.wait)
