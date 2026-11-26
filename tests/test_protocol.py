#!/usr/bin/env python3
"""Prueft protocol/examples gegen die Pflichtfelder aus protocol/PROTOCOL.md und den Mock gegen einen TCP-Server."""
import json, os, socket, subprocess, sys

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

def test_mock_against_server():
    srv = socket.socket(); srv.bind(("127.0.0.1", 0)); srv.listen(1)
    port = srv.getsockname()[1]
    p = subprocess.Popen([sys.executable, os.path.join(ROOT, "tests", "mock_bridge.py"),
                          "--port", str(port), "--frames", "3", "--interval", "0.05"])
    srv.settimeout(10)
    conn, _ = srv.accept(); conn.settimeout(10)
    data = b""
    while data.count(b"\n") < 4:
        c = conn.recv(4096)
        if not c: break
        data += c
    p.wait(timeout=10)
    assert p.returncode == 0
    lines = [json.loads(l) for l in data.decode().splitlines()]
    print("Mock-Ausgabe:")
    for l in lines: print(" ", l)
    assert [l["msg"] for l in lines] == ["hello", "status", "status", "status"]
    for l in lines: assert not check(l, "mock"), check(l, "mock")
    assert [l["frame"] for l in lines[1:]] == [0, 30, 60]

if __name__ == "__main__":
    for n, f in list(globals().items()):
        if n.startswith("test_"): f(); print("ok", n)
