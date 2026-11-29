#!/usr/bin/env python3
"""The macOS start file with a real headless engine on Linux (ZKG-131).

The start file runs as a copy with the fixed paths and ports replaced, with the Mac command fakes of
test_zkg_spiel.py. Real: the engine (Linux spring-headless behind a wrapper in place of the packaged macOS
program), base content, AI interface and CircuitAI read from a folder laid out like Zero-K.app (links), the game
data read from a folder laid out like the Zero-K data folder (links), the map and the bridge widget. A Python
stand-in takes the place of the Godot client. Shows nothing about macOS, the macOS engine or Godot.

  python3 tools/zkg_run.py --long -- python3 -B tests/zkg_spiel_run.py startpos|gameover \
      --engine <folder with spring-headless> --data <folder with maps/packages/pool/rapid> --out <new folder> \
      [--libs <LD_LIBRARY_PATH>] [--port 47932] [--hostport 8463]

startpos: tests/start_check.py (no start without a choice, start position choice, commander, pause); the client
ends by itself, so the start file has to end the engine. gameover: choice, game start, tests/zkg_testende.lua
destroys the own units, Zero-K's own Autoquit widget ends the engine about 10 s after game over, and the start
file has to report a normal end and end the client.
Prints CPU and memory of the engine. About 5 GB of memory, one run at a time."""
import argparse
import glob
import hashlib
import json
import os
import re
import shutil
import signal
import socket
import subprocess
import sys
import threading
import time
import unittest

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import test_zkg_spiel as T  # noqa: E402

AI = "1052188CircuitAINormal64"
CLIENT = r'''#!/usr/bin/python3 -B
import json, os, shutil, socket, sys, time
sys.path.insert(0, %(HERE)r)
assets = next(a for a in sys.argv if a.startswith("--assets="))[len("--assets="):]
w = os.path.join(os.path.dirname(os.path.dirname(assets)), "zk-write")
open(%(T)r + "/fake/ps_godot", "w").write("%%d tester %%s\n" %% (os.getpid(), sys.argv[0]))
if %(SCENARIO)r == "startpos":
    os.execv(sys.executable, [sys.executable, "-B", "-u", %(HERE)r + "/start_check.py",
                              "--port", "%(PORT)d", "--mode", "startpos"])
sys.stdout.reconfigure(line_buffering=True)
shutil.copy(%(HERE)r + "/zkg_testende.lua", w + "/LuaUI/Widgets/")
from e2e_driver import Bridge, results, verdict
from start_check import send
with socket.socket() as srv:
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("127.0.0.1", %(PORT)d))
    srv.listen(1)
    srv.settimeout(600)
    b = Bridge(srv)
offer = b.until(lambda m: m["msg"] == "startbox" and m["open"], 300)
if verdict("start box open", bool(offer), json.dumps(b.game)):
    x, z = offer["points"][0][0], offer["points"][0][1]
    send(b, "startpos", target=[x, 0, z])
    if verdict("game starts", bool(b.until(lambda m: m["msg"] == "game" and m["phase"] == "running", 120)),
               json.dumps(b.game)):
        b.sleep(45)
        own = [u for u in b.units.values() if u["visibility"] == "own"]
        verdict("own commander", bool(own), str(len(own)))
        open(w + "/zkg_ende.flag", "w").close()
        over = b.until(lambda m: m["msg"] == "game" and m["phase"] == "over", 120)
        if verdict("game over", bool(over), json.dumps(b.game)):
            open(%(T)r + "/fake/over", "w").close()
            start, gone = time.monotonic(), None
            try:
                b.sleep(60)
            except AssertionError as e:
                gone = str(e)
            verdict("engine quits by itself after game over", gone == "Bridge getrennt",
                    "%%.0f s, %%s" %% (time.monotonic() - start, gone))
failed = [n for n, s in results.items() if s == "FAIL"]
print("%%d PASS, %%d FAIL" %% (sum(s == "PASS" for s in results.values()), len(failed)))
while True:  # like the real window: stays open until the start file ends it
    time.sleep(1)
'''
A = None


def processes(exe, cwd_end):
    """Pids whose program is exe and whose working folder ends with cwd_end."""
    found = []
    for d in glob.glob("/proc/[0-9]*"):
        try:
            if os.readlink(d + "/exe") == exe and os.readlink(d + "/cwd").endswith(cwd_end):
                found.append(int(d[6:]))
        except OSError:
            pass
    return found


def usage(pid):
    with open("/proc/%d/stat" % pid) as f:
        v = f.read().rsplit(")", 1)[1].split()
    cpu = (int(v[11]) + int(v[12])) / os.sysconf("SC_CLK_TCK")
    return cpu, int(v[21]) * os.sysconf("SC_PAGE_SIZE") // 1048576


class Lauf(T.Base):
    def install_copy(self, dest, manifest_sum):
        super().install_copy(dest, manifest_sum)
        with open(dest) as f:
            text = f.read()
        for k, v in (("HOSTPORT", A.hostport), ("PORT", A.port), ("WARTE", 90), ("NACHLAUF", 15),
                     ("GEDULD", 300)):
            text, n = re.subn(r"(?m)^%s=.*$" % k, "%s=%s" % (k, v), text)
            self.assertEqual(n, 1, k)
        os.chmod(dest, 0o700)
        T.write(dest, text, 0o500)

    def prepare(self):
        engine, data = os.path.abspath(A.engine), os.path.abspath(A.data)
        self.real = engine + "/spring-headless"
        # engine folder: wrapper in place of the macOS program
        wrapper = '#!/bin/sh\n%sexec "%s" "$@"\n' % (
            'LD_LIBRARY_PATH="%s" ' % A.libs if A.libs else "", self.real)
        shutil.rmtree(self.engine)
        # real data here, so the real match file instead of the test values
        with open(T.REPO + "/launcher/content.json", encoding="utf-8") as f:
            text = f.read()
        self.match = json.loads(text)
        self.save_match(text)
        source = "engine, version %s, test\n" % self.match["engine"]["version"]
        self.enginefiles = {"spring-headless": wrapper.encode(), "SOURCE.txt": source.encode()}
        self.enginefiles["engine.sha256"] = T.paket.liste(self.enginefiles)
        for rel, content in self.enginefiles.items():
            T.write(self.engine + "/" + rel, content.decode(), 0o700 if rel == "spring-headless" else 0o600)
        # Zero-K.app: base content, fonts, AI interface and CircuitAI
        d = self.app + "/Contents/Resources/data"
        shutil.rmtree(d)
        os.makedirs(d + "/AI/Interfaces")
        for rel in ("base", "fonts", "AI/Interfaces/C"):
            os.symlink(engine + "/" + rel, d + "/" + rel)
        ai = d + "/AI/Skirmish/%s/stable" % AI
        shutil.copytree(engine + "/AI/Skirmish/CircuitAI/stable", ai)
        with open(ai + "/AIInfo.lua") as f:
            info, n = re.subn(r"value  = 'CircuitAI', -- AI name", "value  = '%s', -- AI name" % AI, f.read())
        self.assertEqual(n, 1)
        T.write(ai + "/AIInfo.lua", info)
        T.write(ai + "/libSkirmishAI.dylib", "marker for the start file; the Linux engine loads the .so")
        # Zero-K data folder: the game
        shutil.rmtree(self.zk)
        os.makedirs(self.zk)
        for rel in ("packages", "pool", "rapid"):
            os.symlink(data + "/" + rel, self.zk + "/" + rel)
        # test setup (root owned on the Mac): real map, stand-in client; program folder: real bridge and list
        name = self.match["map"]["archive"].split("/")[1]
        card = self.share + "/assets-extern/original/maps/%s/%s" % (os.path.splitext(name)[0], name)
        os.makedirs(os.path.dirname(card), exist_ok=True)
        shutil.copyfile(data + "/maps/" + name, card)
        os.chmod(card, 0o644)  # the start file rejects a group writable test setup
        with open(T.REPO + "/bridge/recoil/zkg_bridge.lua") as f:
            bridge = f.read()
        self.assertEqual(bridge.count("local PORT = 47800"), 1)
        bridge = bridge.replace("local PORT = 47800", "local PORT = %d" % A.port)
        self.programm["bridge/recoil/zkg_bridge.lua"] = bridge.encode()
        daten = {}
        for root in (self.share, self.prog):
            for sub in ("abgeleitet", "original"):
                for rel in T.tree(root + "/assets-extern/" + sub):
                    with open("%s/assets-extern/%s/%s" % (root, sub, rel), "rb") as f:
                        daten[sub + "/" + rel] = f.read()
        self.programm["daten.sha256"] = T.paket.liste(daten)
        del self.programm["paket.sha256"]
        self.programm["paket.sha256"] = T.paket.liste(self.programm)
        for rel in ("bridge/recoil/zkg_bridge.lua", "daten.sha256", "paket.sha256"):
            T.write(self.prog + "/" + rel, self.programm[rel].decode(), 0o600)
        T.write(self.godot, CLIENT % {"HERE": HERE, "T": self.T, "PORT": A.port, "SCENARIO": A.scenario}, 0o755)
        listed = sorted(T.tree(self.share).items())
        T.write(self.share + "/zkg-manifest.sha256",
                "".join("%s  %s\n" % (s, rel) for rel, s in listed if rel != "zkg-manifest.sha256"))
        os.chmod(self.script, 0o700)
        self.install_copy(self.script, T.sha(self.share + "/zkg-manifest.sha256"))

    def sample(self, p, rows):
        start, last = time.monotonic(), None
        while p.poll() is None:
            for pid in processes(self.real, "/zk-write"):
                try:
                    cpu, rss = usage(pid)
                except OSError:
                    continue
                now = time.monotonic()
                if last and last[0] == pid:
                    over = os.path.exists(self.T + "/fake/over")
                    rows.append((now - start, 100 * (cpu - last[2]) / (now - last[1]), rss, over))
                last = (pid, now, cpu)
            time.sleep(5)

    def test_run(self):
        self.prepare()
        out = os.path.abspath(A.out)
        os.makedirs(out)
        p = self.popen()
        lines, rows = [], []

        def read():
            with open(out + "/start-output.txt", "w") as f:
                for line in p.stdout:
                    lines.append(line)
                    f.write(line)
                    f.flush()
        reader = threading.Thread(target=read, daemon=True)
        reader.start()
        sampler = threading.Thread(target=self.sample, args=(p, rows), daemon=True)
        sampler.start()
        end = time.monotonic() + A.timeout
        try:
            p.wait(timeout=max(1, end - time.monotonic()))
        finally:
            if p.poll() is None:
                p.send_signal(signal.SIGTERM)
                p.wait(60)
            reader.join(30)
            sampler.join(10)
            left = processes(self.real, "/zk-write")
            for pid in left:  # started by this run: same program, working folder inside this run's folder
                if os.readlink("/proc/%d/cwd" % pid).startswith(os.path.realpath(self.T)):
                    os.kill(pid, signal.SIGKILL)
            for d in glob.glob(self.daten + "/logs/*"):
                shutil.copytree(d, out + "/logs", ignore=shutil.ignore_patterns("zero-k-ordner*"))
            with open(out + "/cpu-ram.txt", "w") as f:
                for t, cpu, rss, over in rows:
                    f.write("t=%.0f cpu_percent=%.0f rss_MB=%d game_over=%s\n" % (t, cpu, rss, over))
        sys.stdout.write("".join(lines))
        client = open(out + "/logs/godot.log", errors="replace").read()
        sys.stdout.write("--- client\n" + client[-6000:])
        info = open(out + "/logs/infolog.txt", errors="replace").read()
        for label, after in (("running", False), ("after game over", True)):
            part = [r for r in rows if r[3] == after and r[0] > 60]
            if part:
                print("engine %s: CPU mean %.0f %% max %.0f %% of one core, memory max %d MB (%d samples)" % (
                    label, sum(r[1] for r in part) / len(part), max(r[1] for r in part),
                    max(r[2] for r in part), len(part)))
        print("engine memory peak %d MB" % max([r[2] for r in rows] or [0]))
        self.assertEqual(left, [], "engine left behind")
        self.assertIn("ZKG Bridge: verbunden", info)
        self.assertIn(AI, info)
        self.assertIn("Zero-K content OK: %s (" % self.match["game"]["name"], "".join(lines))
        self.assertRegex(client, r"\n[1-9]\d* PASS, 0 FAIL")
        text = "".join(lines)
        for line in ("Starte die Zero-K-Simulation ohne Fenster", "Spiel und 3D-Fenster sind verbunden.",
                     "Beende das 3D-Fenster" if A.scenario == "gameover" else "Beende die Zero-K-Simulation",
                     "Verbindung Spiel und 3D-Fenster in diesem Lauf: ja", "Fertig."):
            self.assertIn(line, text)
        self.assertNotIn("FEHLER", text)
        self.assertNotIn("hart beendet", text)
        if A.scenario == "gameover":
            self.assertIn("<autoquit> Autoquit sending quit command", info)
            self.assertIn("Das Spiel ist vorbei", text)
        self.assertEqual(p.returncode, 0)


def main():
    global A
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("scenario", choices=("startpos", "gameover"))
    p.add_argument("--engine", required=True)
    p.add_argument("--data", required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--libs", default="")
    p.add_argument("--port", type=int, default=47932)
    p.add_argument("--hostport", type=int, default=8463)
    p.add_argument("--timeout", type=int, default=900)
    A = p.parse_args()
    with socket.socket() as s:
        s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        s.bind(("127.0.0.1", A.port))  # taken: stop before anything starts
    with open("/proc/meminfo") as f:
        free = next(int(line.split()[1]) // 1024 for line in f if line.startswith("MemAvailable:"))
    if free < 4500:
        sys.exit("not enough memory: %d MB available" % free)
    result = unittest.TextTestRunner(verbosity=2, stream=sys.stdout).run(Lauf("test_run"))
    return 0 if result.wasSuccessful() else 1


if __name__ == "__main__":
    sys.exit(main())
