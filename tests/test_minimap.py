#!/usr/bin/env python3
"""Minimap-Widget headless (client/host_test/minimap_run.gd): Kamera, Kamerarahmen, Befehle, Platzierung,
Kartenbild, Nebel und sein Schalter. Ohne Bridge. test_render: Pixel des Nebels mit Grafik (OpenGL, unter
Linux X11 ueber xvfb-run; ohne Anzeige uebersprungen, Bibliotheken wie in test_sight.py).
Godot: Umgebungsvariable GODOT oder `godot` im PATH."""
import os, re, shutil, subprocess, sys, tempfile, unittest

from test_client import GODOT, ROOT, user_env

SCRIPT = [GODOT, "--path", os.path.join(ROOT, "client"), "--script", "res://host_test/minimap_run.gd"]
BAD = ("SCRIPT ERROR", "SHADER ERROR", "MINIMAP FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked")
# OpenGL meldet beim Beenden zwei Texturen (256 x 256) des Weltbilds, auch ohne Host und Widgets; nur diese
# Zeile samt Ort zaehlt im Rendertest nicht.
WORLD_LEAK = re.compile(r"^ERROR: Texture with GL ID of \d+: leaked 349524 bytes\.\n(   at: .*\n)?", re.M)

class Minimap(unittest.TestCase):
    def run_godot(self, command):
        self.assertTrue(GODOT, "Godot fehlt: GODOT=<Pfad> setzen")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            return subprocess.run(command, capture_output=True, text=True, timeout=180, env=user_env(home))

    def check(self, run, known=None):
        out = run.stdout + run.stderr
        if known:
            out = known.sub("", out)
        print("\n".join(l for l in out.splitlines() if l.startswith(("MINIMAP", "SCRIPT", "SHADER", "ERROR"))))
        self.assertEqual(run.returncode, 0, "Minimap-Test endet mit Fehler")
        self.assertIn("MINIMAP OK:", out)
        for bad in BAD:
            self.assertNotIn(bad, out)

    def test_widget(self):
        self.check(self.run_godot(SCRIPT + ["--headless", "--", os.path.join(ROOT, "assets-extern")]))

    def test_render(self):
        wrapper = shutil.which("xvfb-run")
        if not wrapper and sys.platform.startswith("linux") and not os.environ.get("DISPLAY"):
            self.skipTest("keine Grafik")
        command = ([wrapper, "-a"] if wrapper else []) + SCRIPT + \
            (["--display-driver", "x11"] if wrapper else []) + \
            ["--rendering-driver", "opengl3", "--audio-driver", "Dummy", "--resolution", "1280x720", "--",
             "--render"]
        run = self.run_godot(command)
        if "Unable to create DisplayServer" in run.stdout + run.stderr:
            self.skipTest("keine Anzeige")
        self.check(run, WORLD_LEAK)

if __name__ == "__main__":
    unittest.main()
