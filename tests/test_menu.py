#!/usr/bin/env python3
"""Menueleiste, Esc-Menue, "Maus festhalten", "Minimap rechts" und Beenden (client/host_test/menu_run.gd),
ohne Bridge. Beenden: je Weg ein Lauf, der Prozess endet selbst mit Exit 0 ohne Fehler und Lecks.
test_render: Zeigermodus mit Anzeige (xvfb-run, ohne Anzeige uebersprungen); ZKG_BILDER=<Ordner> behaelt
die Bilder. Godot: Umgebungsvariable GODOT oder `godot` im PATH."""
import os, shutil, subprocess, sys, tempfile, unittest

from test_client import GODOT, ROOT, user_env
from test_minimap import WORLD_LEAK

SCRIPT = [GODOT, "--path", os.path.join(ROOT, "client"), "--script", "res://host_test/menu_run.gd"]
BAD = ("SCRIPT ERROR", "SHADER ERROR", "MENU FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked",
       "resources still in use")

class Menu(unittest.TestCase):
    def run_godot(self, command):
        self.assertTrue(GODOT, "Godot fehlt: GODOT=<Pfad> setzen")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            return subprocess.run(command, capture_output=True, text=True, timeout=120, env=user_env(home))

    def check(self, run, known=None):
        out = run.stdout + run.stderr
        if known:
            out = known.sub("", out)
        print("\n".join(l for l in out.splitlines() if l.startswith(("MENU", "SCRIPT", "SHADER", "ERROR", "WARNING"))))
        self.assertEqual(run.returncode, 0, "Menue-Test endet mit Fehler")
        for bad in BAD:
            self.assertNotIn(bad, out)
        return out

    def test_widget(self):
        self.assertIn("MENU OK:", self.check(self.run_godot(SCRIPT + ["--headless"])))

    def test_quit(self):
        for way in ("confirm", "force", "force_tab", "end"):
            with self.subTest(way):
                out = self.check(self.run_godot(SCRIPT + ["--headless", "--", "--quit=" + way]))
                self.assertIn("MENU beende\n", out)
                self.assertIn("MENU Ende", out.split("MENU beende\n")[1])

    def test_render(self):
        wrapper = shutil.which("xvfb-run")
        if not wrapper and sys.platform.startswith("linux") and not os.environ.get("DISPLAY"):
            self.skipTest("keine Grafik")
        with tempfile.TemporaryDirectory(prefix="zkg-bilder-") as temp:
            folder = os.environ.get("ZKG_BILDER") or temp
            command = ([wrapper, "-a"] if wrapper else []) + SCRIPT + \
                (["--display-driver", "x11"] if wrapper else []) + \
                ["--rendering-driver", "opengl3", "--audio-driver", "Dummy", "--resolution", "1280x720", "--",
                 "--render=" + folder]
            run = self.run_godot(command)
            if "Unable to create DisplayServer" in run.stdout + run.stderr:
                self.skipTest("keine Anzeige")
            self.assertIn("MENU OK:", self.check(run, WORLD_LEAK))

if __name__ == "__main__":
    unittest.main()
