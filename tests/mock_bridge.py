#!/usr/bin/env python3
"""Mock der Bridge: verbindet zu 127.0.0.1:PORT, sendet hello, status, Einheitenmeldungen und
Snapshots und beantwortet command (move) nach protocol/PROTOCOL.md (Zeilen-JSON)."""
import argparse, json, math, re, select, socket, time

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
                and 0 <= t[0] <= MAP[0] and 0 <= t[2] <= MAP[1]):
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

def run(port, frames, interval, speed=20.0):
    """frames Snapshots im Abstand interval; endet frueher, wenn der Client trennt."""
    bridge, buf = Bridge(), b""
    with socket.create_connection(("127.0.0.1", port), timeout=5) as s:
        try:
            s.sendall(line(msg("hello", protocol=0, engine="Recoil-mock", game="Zero-K",
                               map="Mock Map", map_size=list(MAP))))
            for u in bridge.units.values():
                s.sendall(line(msg("unit_created", frame=0, unit=u)))
            for f in range(frames):
                if f % 10 == 0:
                    s.sendall(line(msg("status", text="frame %d" % (f * 3), frame=f * 3)))
                if f == frames // 2 and ENEMY in bridge.units:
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
    a = ap.parse_args()
    run(a.port, a.frames, a.interval)
