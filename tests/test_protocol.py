#!/usr/bin/env python3
"""Prueft protocol/examples gegen die Pflichtfelder aus protocol/PROTOCOL.md und den Mock gegen einen TCP-Server."""
import json, os, shutil, socket, subprocess, sys, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
UNIT = {"id", "defid", "team", "pos", "dir", "visibility"}
REQUIRED = {  # aus PROTOCOL.md (zusaetzlich protocol_version und msg)
    "hello": {"protocol", "engine", "game", "map"},
    "snapshot": {"frame", "units"},
    "unit_created": {"frame", "unit"},
    "unit_removed": {"frame", "id"},
    "status": {"text"},
    "error": {"code", "text"},
    "command": {"id", "seq", "type", "unit", "target"},
}

def check(msg, name):
    errs = []
    if not isinstance(msg.get("protocol_version"), (int, float)): errs.append("%s: protocol_version" % name)
    kind = msg.get("msg")
    if kind not in REQUIRED: return errs + ["%s: unbekannte msg %r" % (name, kind)]
    for k in REQUIRED[kind] - msg.keys(): errs.append("%s: fehlt %s" % (name, k))
    units = msg.get("units", []) + ([msg["unit"]] if kind == "unit_created" and "unit" in msg else [])
    for u in units:
        if UNIT - u.keys(): errs.append("%s: Einheit unvollstaendig" % name)
        elif u["visibility"] not in ("own", "ally", "enemy", "radar") or len(u["pos"]) != 3:
            errs.append("%s: Einheit ungueltig" % name)
    if kind == "command" and "target" in msg and (msg.get("type") != "move" or len(msg["target"]) != 3):
        errs.append("%s: command" % name)
    return errs

def test_examples():
    d = os.path.join(ROOT, "protocol", "examples")
    files = sorted(f for f in os.listdir(d) if f.endswith(".json"))
    assert {f[:-5] for f in files} == set(REQUIRED), files
    for f in files:
        msg = json.loads(open(os.path.join(d, f), encoding="utf-8").read())
        assert msg["msg"] == f[:-5], f
        assert not check(msg, f), check(msg, f)

def test_check_rejects():  # Negativ: die Pruefung greift wirklich
    assert check({"protocol_version": 0, "msg": "hello", "engine": "x"}, "x")
    assert check({"msg": "status", "text": "a"}, "x")
    assert check({"protocol_version": 0, "msg": "snapshot", "frame": 1, "units": [{"id": 1}]}, "x")

class Client:
    """Spielt den Godot-Client: lauscht, startet den Mock, liest und sendet Zeilen."""
    def __init__(self, frames, interval):
        srv = socket.socket(); srv.bind(("127.0.0.1", 0)); srv.listen(1); srv.settimeout(10)
        self.p = subprocess.Popen([sys.executable, os.path.join(ROOT, "tests", "mock_bridge.py"),
                                   "--port", str(srv.getsockname()[1]), "--frames", str(frames),
                                   "--interval", str(interval)])
        self.conn, _ = srv.accept(); self.conn.settimeout(10); srv.close()
        self.file = self.conn.makefile("rb")
        self.seen = []

    def read(self):
        raw = self.file.readline()
        if not raw: return None
        m = json.loads(raw)
        assert not check(m, "mock"), check(m, "mock")
        self.seen.append(m)
        return m

    def ask(self, raw):
        self.conn.sendall(raw + b"\n")
        while True:
            m = self.read()
            assert m is not None, "keine Antwort"
            if m["msg"] == "error" or "command_id" in m: return m

    def close(self):
        self.file.close(); self.conn.close(); self.p.wait(timeout=10)
        assert self.p.returncode == 0

def command(cid, seq, **change):
    m = {"protocol_version": 0, "msg": "command", "id": cid, "seq": seq, "type": "move",
         "unit": 101, "target": [700.0, 30.0, 700.0]}
    m.update(change)
    return json.dumps(m).encode()

def test_mock_stream():
    c = Client(frames=6, interval=0.02)
    while c.read() is not None: pass
    c.close()
    kinds = [m["msg"] for m in c.seen]
    assert kinds[:3] == ["hello", "unit_created", "unit_created"], kinds
    assert kinds.count("snapshot") == 6 and kinds.count("unit_removed") == 1, kinds
    assert [u["id"] for u in [m for m in c.seen if m["msg"] == "snapshot"][-1]["units"]] == [101]

def test_mock_command_moves_own_unit():
    c = Client(frames=40, interval=0.02)
    r = c.ask(command("c1", 1))
    assert (r["msg"], r["text"], r["command_id"]) == ("status", "accepted", "c1"), r
    while c.read() is not None: pass
    c.close()
    last = [m for m in c.seen if m["msg"] == "snapshot"][-1]["units"][0]
    assert (last["id"], last["pos"]) == (101, [700.0, 30.0, 700.0]), last

def test_mock_command_rejects():
    c = Client(frames=100, interval=0.02)
    assert c.ask(command("ok", 5))["msg"] == "status"
    cases = [  # Erwartung aus PROTOCOL.md; jeder Fall verletzt genau eine Regel
        (command("a", 6, unit=205), "not_own_unit"),
        (command("b", 7, unit=999), "not_own_unit"),
        (command("ok", 8), "duplicate_id"),
        (command("c", 7), "bad_seq"),
        (command("d", 8.5), "bad_seq"),
        (command("e f", 9), "bad_id"),
        (command("g", 10, type="attack"), "bad_type"),
        (command("h", 11, unit=1.5), "bad_unit"),
        (command("i", 12, target=[1, 2]), "bad_target"),
        (command("j", 13, target=[-1, 0, 0]), "bad_target"),
        (command("k", 14, target=[0, 0, 8193]), "bad_target"),
        (command("l", 15, protocol_version=1), "bad_version"),
        (command("m", 16, msg="status"), "bad_message"),
        (b"{kaputt", "bad_json"),
    ]
    for raw, code in cases:
        r = c.ask(raw)
        assert r["msg"] == "error" and r["code"] == code, (raw, r)
    assert c.ask(b"x" * 5000)["code"] == "line_too_long"
    c.close()

def test_godot_move_against_mock():
    godot = os.environ.get("GODOT") or shutil.which("godot")
    if not godot:
        print("SKIP test_godot_move_against_mock: GODOT nicht gesetzt"); return False
    g = subprocess.Popen([godot, "--headless", "--path", os.path.join(ROOT, "client"), "--", "--test-move"],
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    m = None
    try:
        # Der Mock startet erst, wenn Godot lauscht.
        for _ in range(100):
            with open("/proc/net/tcp") as f:
                if any(":BAB8 " in l and l.split()[3] == "0A" for l in f): break
            time.sleep(0.1)
        m = subprocess.Popen([sys.executable, os.path.join(ROOT, "tests", "mock_bridge.py"), "--frames", "300"])
        out = g.communicate(timeout=60)[0]
    finally:
        for p in (g, m):
            if p and p.poll() is None: p.kill(); p.wait()
    print(out)
    assert g.returncode == 0 and "TEST OK" in out and "SCRIPT ERROR" not in out, out

if __name__ == "__main__":
    for n, f in list(globals().items()):
        if n.startswith("test_") and f() is not False: print("ok", n)
