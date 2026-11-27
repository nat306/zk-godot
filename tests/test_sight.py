#!/usr/bin/env python3
"""Sichtraster im Client (client/state/sight.gd, client/host_test/sight_run.gd).
test_state: Pruefungen headless. test_mock: der echte Client (main.tscn) gegen die Mock-Bridge (Szene sight) mit
Differenzen, Reconnects, Allianzwechsel und neuem Spiel; die Erwartung rechnet dieser Test aus den gesendeten
Nachrichten (Dekodierung: test_protocol.apply_sight). test_render: globale Shader-Parameter mit Grafik (OpenGL,
unter Linux X11 ueber xvfb-run; ohne Anzeige uebersprungen. Fehlen libXcursor/libXinerama im System:
LD_LIBRARY_PATH).
Godot: Umgebungsvariable GODOT oder `godot` im PATH. test_mock nimmt einen freien Port."""
import base64, json, os, shutil, socket, subprocess, sys, tempfile, time, unittest

import mock_bridge
from test_client import GODOT, ROOT, user_env
from test_protocol import apply_sight

SCRIPT = [GODOT, "--path", os.path.join(ROOT, "client"), "--script", "res://host_test/sight_run.gd"]
BAD = ("SCRIPT ERROR", "SHADER ERROR", "SIGHT FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked")

class Connection:
    """Eine Verbindung der Bridge zum Client; fuehrt Abdeckung und "erkundet" als Erwartung mit."""
    def __init__(self, test, bridge, port, expected):
        self.test, self.bridge, self.expected, self.cells = test, bridge, expected, {}
        bridge.sight_sent, bridge.sight_age, bridge.known = None, mock_bridge.SIGHT_TICKS, set()
        self.sock = mock_bridge.connect(port, 60)
        hello = bridge.hello()
        self.size = hello["sight_grid"]["size"]
        for m in (hello, bridge.catalog(), bridge.mex_spots(), bridge.game()):
            self.sock.sendall(mock_bridge.line(m))

    def image(self, explored):
        cols, rows = self.size
        out = bytearray()
        for row in range(rows):
            for col in range(cols):
                bits = self.cells[row][col] if self.cells else 0
                out += bytes(255 if on else 0 for on in (bits & 1, bits & 2, bits & 4, (row, col) in explored))
        return bytes(out)

    def play(self, explored, reports, forget=False):
        """Takte senden, bis reports Sichtmeldungen raus sind. forget: die erste verwirft "erkundet"."""
        sent = 0
        for _ in range(400):
            for m in self.bridge.tick():
                self.sock.sendall(mock_bridge.line(m))
                if "sight" not in m: continue
                before = self.image(explored) if self.cells and not m["sight"]["full"] else None
                if forget and not sent: explored.clear()
                apply_sight(self.cells, m["sight"], self.size)
                explored |= {(r, c) for r, row in self.cells.items() for c, v in enumerate(row) if v & 1}
                now = self.image(explored)
                # (bekannt, jetzt, vorher); ohne Ueberblendung ist vorher = jetzt
                self.expected.append((True, now, before or now))
                sent += 1
            self.bridge.step(400.0)
            time.sleep(0.02)
            if sent >= reports: return
        self.test.fail("Mock liefert keine %d Sichtmeldungen" % reports)

    def close(self, explored):
        time.sleep(0.5)  # der Client liest alles, bevor er die Trennung sieht
        self.sock.close()
        self.cells = {}
        blank = self.image(explored)
        self.expected.append((False, blank, blank))
        time.sleep(0.3)

class Sight(unittest.TestCase):
    def check(self, code, out):
        print("\n".join(l for l in out.splitlines() if l.startswith(("SIGHT ", "SCRIPT", "SHADER", "ERROR"))))
        self.assertEqual(code, 0, "Sicht-Test endet mit Fehler")
        self.assertIn("SIGHT OK:", out)
        # Erwartete Warnungen zu ungueltigen Rastern beginnen mit "WARNING: " und zaehlen nicht.
        for bad in BAD:
            self.assertNotIn(bad, out)
        return out

    def test_state(self):
        self.assertTrue(GODOT, "Godot fehlt: GODOT=<Pfad> setzen")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run(SCRIPT + ["--headless"], capture_output=True, text=True, timeout=180,
                                 env=user_env(home))
        self.check(run.returncode, run.stdout + run.stderr)

    def test_mock(self):
        self.assertTrue(GODOT, "Godot fehlt: GODOT=<Pfad> setzen")
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            port = s.getsockname()[1]
        expected, explored = [], set()
        with tempfile.TemporaryFile("w+") as log, tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            client = subprocess.Popen(SCRIPT + ["--headless", "--", "--live=4", "--no-assets", "--port=%d" % port],
                                      stdout=log, stderr=subprocess.STDOUT, env=user_env(home))
            try:
                bridge = mock_bridge.create("sight")
                # 1: volles Raster, dann Differenzen (der Bauer laeuft)
                one = Connection(self, bridge, port, expected)
                one.play(explored, 4)
                one.close(explored)
                first = set(explored)
                # 2: dasselbe Spiel ohne Radar und Stoersender: volles Raster, "erkundet" bleibt.
                for uid in (160, 161, 140): del bridge.units[uid]
                two = Connection(self, bridge, port, expected)
                two.play(explored, 2)
                self.assertTrue(first <= explored)
                # Allianzwechsel in derselben Verbindung: zweites volles Raster, andere Einheiten.
                del bridge.units[101]
                bridge.sight_sent = None
                two.play(explored, 2, forget=True)
                after_switch = set(explored)
                self.assertFalse(first <= after_switch, "Szene trennt die Faelle nicht")
                two.close(explored)
                # 3: nach dem Wechsel verfaellt "erkundet" auch mit der naechsten Verbindung.
                for u in bridge.units.values(): u["pos"][0] += 900.0
                three = Connection(self, bridge, port, expected)
                three.play(explored, 2, forget=True)
                self.assertFalse(after_switch <= explored, "Szene trennt die Faelle nicht")
                three.close(explored)
                # 4: neues Spiel (frischer Mock, Frame beginnt vorn)
                fresh = mock_bridge.create("sight")
                self.assertLess(fresh.frame, bridge.frame)
                old = set(explored)
                four = Connection(self, fresh, port, expected)
                four.play(explored, 2, forget=True)
                self.assertFalse(old <= explored, "Szene trennt die Faelle nicht")
                four.close(explored)
                code = client.wait(timeout=120)
            finally:
                if client.poll() is None:
                    client.kill()
                    client.wait()
                log.seek(0)
                out = log.read()
            self.check(code, out)
        got = [json.loads(l[len("SIGHTLOG "):]) for l in out.splitlines() if l.startswith("SIGHTLOG ")]
        self.assertEqual(len(got), len(expected))
        for index, (seen, (known, now, before)) in enumerate(zip(got, expected)):
            self.assertEqual(seen["known"], known, index)
            self.assertEqual(base64.b64decode(seen["rgba"]), now, "Bild nach Meldung %d" % index)
            self.assertEqual(base64.b64decode(seen["prev"]), before, "vorher nach Meldung %d" % index)
            self.assertEqual(seen["blend"], 0.0 if now != before else seen["blend"], index)
        print("SIGHT Mock: %d Meldungen und Trennungen bytegenau" % len(got))

    def test_render(self):
        self.assertTrue(GODOT, "Godot fehlt: GODOT=<Pfad> setzen")
        wrapper = shutil.which("xvfb-run")
        if not wrapper and sys.platform.startswith("linux") and not os.environ.get("DISPLAY"):
            self.skipTest("keine Grafik")
        command = ([wrapper, "-a"] if wrapper else []) + SCRIPT + \
            (["--display-driver", "x11"] if wrapper else []) + \
            ["--rendering-driver", "opengl3", "--audio-driver", "Dummy", "--", "--render"]
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run(command, capture_output=True, text=True, timeout=180, env=user_env(home))
        out = run.stdout + run.stderr
        if "Unable to create DisplayServer" in out:
            self.skipTest("keine Anzeige: " + " / ".join(l for l in out.splitlines() if l.startswith("ERROR"))[:300])
        self.check(run.returncode, out)

if __name__ == "__main__":
    unittest.main()
