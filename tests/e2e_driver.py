#!/usr/bin/env python3
"""End-to-End gegen die echte Bridge (laufendes Match): spielt den Client auf 127.0.0.1:47800.
Negativfaelle, move einer eigenen Einheit, Reconnect. Fremde reale Einheit: Startskript mit
verbuendeter KI (sichtbar als `ally`). Exit 0 nur, wenn alle Pruefungen bestehen."""
import collections, json, math, socket, sys, time

class Bridge:
    def __init__(self, srv):
        self.conn, _ = srv.accept(); self.conn.settimeout(30)
        self.file = self.conn.makefile("rb")
        self.units, self.frame, self.count = {}, 0, collections.Counter()

    def read(self):
        raw = self.file.readline()
        assert raw, "Bridge getrennt"
        m = json.loads(raw)
        self.count[m["msg"]] += 1
        if m["msg"] == "snapshot":
            self.frame, self.units = m["frame"], {u["id"]: u for u in m["units"]}
        return m

    def until(self, cond, seconds):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            m = self.read()
            if cond(m): return m
        raise AssertionError("Zeit abgelaufen")

    def ask(self, raw):
        self.conn.sendall(raw + b"\n")
        return self.until(lambda m: m["msg"] == "error" or "command_id" in m, 20)

    def of(self, vis):
        return sorted((u for u in self.units.values() if u["visibility"] == vis), key=lambda u: u["id"])

def command(cid, seq, unit, target, **change):
    m = {"protocol_version": 0, "msg": "command", "id": cid, "seq": seq, "type": "move",
         "unit": unit, "target": target}
    m.update(change)
    return json.dumps(m).encode()

def dist(a, b):
    return math.hypot(a[0] - b[0], a[2] - b[2])

def main():
    srv = socket.socket(); srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("127.0.0.1", 47800)); srv.listen(1); srv.settimeout(240)
    print("warte auf Bridge", flush=True)
    b = Bridge(srv)
    print("hello:", json.dumps(b.read()))
    b.until(lambda m: m["msg"] == "snapshot" and b.frame >= 150 and b.of("own") and b.of("ally"), 150)
    t0, n0, f0 = time.monotonic(), b.count["snapshot"], b.frame
    b.until(lambda m: time.monotonic() - t0 >= 5, 20)
    dt = time.monotonic() - t0
    print("Rate: %.1f snapshot/s, %.1f Frames/s" % ((b.count["snapshot"] - n0) / dt, (b.frame - f0) / dt))
    print("Sicht:", dict(collections.Counter(u["visibility"] for u in b.units.values())),
          "unit_created:", b.count["unit_created"], "unit_removed:", b.count["unit_removed"])
    own, ally = b.of("own")[0], b.of("ally")[0]
    print("eigene:", json.dumps(own)); print("fremde (verbuendet):", json.dumps(ally))
    start, other = list(own["pos"]), list(ally["pos"])
    size = 3000.0
    target = [start[0] + (400 if start[0] < size else -400), start[1], start[2] + (400 if start[2] < size else -400)]
    cases = [
        ("fremde Einheit", command("n1", 1, ally["id"], target), "not_own_unit"),
        ("nicht vorhanden", command("n2", 2, 31999, target), "not_own_unit"),
        ("id doppelt", command("n1", 3, own["id"], target), "duplicate_id"),
        ("seq alt", command("n3", 2, own["id"], target), "bad_seq"),
        ("seq 1e999", b'{"protocol_version":0,"msg":"command","id":"n4","seq":1e999,"type":"move"}', "bad_seq"),
        ("id Zeichen", command("a b", 4, own["id"], target), "bad_id"),
        ("type", command("n5", 5, own["id"], target, type="attack"), "bad_type"),
        ("unit Text", command("n6", 6, "1", target), "bad_unit"),
        ("target kurz", command("n7", 7, own["id"], [1, 2]), "bad_target"),
        ("target ausserhalb", command("n8", 8, own["id"], [-5, 0, 10]), "bad_target"),
        ("version", command("n9", 9, own["id"], target, protocol_version=1), "bad_version"),
        ("msg", command("n10", 10, own["id"], target, msg="status"), "bad_message"),
        ("kein JSON", b"{kaputt", "bad_json"),
        ("tief", b"[" * 100, "bad_json"),
    ]
    failed = 0
    for name, raw, code in cases:
        r = b.ask(raw)
        ok = r["msg"] == "error" and r["code"] == code
        failed += not ok
        print("%s negativ %s: %s" % ("PASS" if ok else "FAIL", name, json.dumps(r)))
    t0 = time.monotonic()
    b.until(lambda m: time.monotonic() - t0 >= 3, 20)
    moved_ally = dist(b.units[ally["id"]]["pos"], other)
    moved_own = dist(b.units[own["id"]]["pos"], start)
    print("nach Ablehnungen: eigene bewegt %.1f, fremde bewegt %.1f (KI steuert sie selbst)" % (moved_own, moved_ally))
    failed += moved_own > 1
    start = list(b.units[own["id"]]["pos"])
    print("Start: unit=%d frame=%d pos=%s" % (own["id"], b.frame, start))
    r = b.ask(command("m1", 20, own["id"], target))
    print("gesendet target=%s Antwort: %s" % (target, json.dumps(r)))
    failed += r.get("text") != "accepted"
    t0 = last = time.monotonic()
    while time.monotonic() - t0 < 40:
        b.until(lambda m: m["msg"] == "snapshot", 20)
        pos = b.units[own["id"]]["pos"]
        if time.monotonic() - last >= 1 or dist(pos, target) < 40:
            last = time.monotonic()
            print("pos: frame=%d pos=%s rest=%.1f" % (b.frame, pos, dist(pos, target)))
        if dist(pos, target) < 40: break
    ok = dist(b.units[own["id"]]["pos"], target) < 80
    failed += not ok
    print("%s Ziel erreicht" % ("PASS" if ok else "FAIL"))
    r = b.ask(b"x" * 5000)
    ok = r["code"] == "line_too_long" and b.file.read() is not None
    failed += not ok
    print("%s ueberlange Zeile: %s, danach getrennt" % ("PASS" if ok else "FAIL", r["code"]))
    b.file.close(); b.conn.close()
    b = Bridge(srv)
    first = b.read()
    b.until(lambda m: m["msg"] == "snapshot", 20)
    r = b.ask(command("m1", 1, own["id"], target))
    ok = first["msg"] == "hello" and b.count["unit_created"] >= len(b.units) and r.get("text") == "accepted"
    failed += not ok
    print("%s Reconnect: hello, unit_created=%d, Einheiten=%d, seq 1 wieder angenommen" %
          ("PASS" if ok else "FAIL", b.count["unit_created"], len(b.units)))
    b.file.close(); b.conn.close(); srv.close()
    print("ERGEBNIS:", "PASS" if not failed else "FAIL (%d)" % failed)
    return 1 if failed else 0

if __name__ == "__main__":
    sys.exit(main())
