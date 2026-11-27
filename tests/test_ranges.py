#!/usr/bin/env python3
"""Reichweitenringe (client/view/range_rings.gd, range_rings.gdshaderinc, client/host_test/ranges_run.gd).
test_logic: echter Client headless ohne Bridge, Nachrichten eingespeist: Wahl der Kreise, sensors aus Katalog und
Einheit, Einstellungen, Bauvorschau, Grenze 32. test_render: Gelaende- und Bodenshader mit Grafik (OpenGL, unter
Linux X11 ueber xvfb-run; ohne Anzeige uebersprungen). Godot: Umgebungsvariable GODOT oder `godot` im PATH.
ZKG_RANGE_SHOTS=<Ordner> speichert die Rasterbilder."""
import os, shutil, socket, subprocess, sys, tempfile, unittest

from test_client import GODOT, ROOT, user_env

CLIENT = os.path.join(ROOT, "client")
SCRIPT = [GODOT, "--path", CLIENT, "--script", "res://host_test/ranges_run.gd"]
BAD = ("SCRIPT ERROR", "SHADER ERROR", "RANGES FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked")

class Ranges(unittest.TestCase):
    def check(self, code, out):
        print("\n".join(l for l in out.splitlines() if l.startswith(("RANGES ", "SCRIPT", "SHADER", "ERROR", "   at"))))
        self.assertEqual(code, 0, "Ringe-Test endet mit Fehler")
        self.assertIn("RANGES OK:", out)
        for bad in BAD:
            self.assertNotIn(bad, out)

    def test_logic(self):
        self.assertTrue(GODOT, "Godot fehlt: GODOT=<Pfad> setzen")
        with socket.socket() as s:  # freier Port, damit keine laufende Bridge mitspielt
            s.bind(("127.0.0.1", 0))
            port = s.getsockname()[1]
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            env = user_env(home)
            probe = os.path.join(home, "userdir.gd")
            with open(probe, "w") as f:  # widgets.cfg des Tests liegt im eigenen HOME
                f.write('extends SceneTree\nfunc _init():\n\tprint("USERDIR ", OS.get_user_data_dir())\n\tquit()\n')
            where = subprocess.run([GODOT, "--headless", "--path", CLIENT, "--script", probe],
                                   capture_output=True, text=True, timeout=60, env=env).stdout
            user = next(l[8:] for l in where.splitlines() if l.startswith("USERDIR "))
            self.assertTrue(user.startswith(home), "Nutzerordner ausserhalb des Test-HOME: " + user)
            os.makedirs(user, exist_ok=True)
            run = subprocess.run(SCRIPT + ["--headless", "--", "--no-assets", "--port=%d" % port],
                                 capture_output=True, text=True, timeout=180, env=env)
        self.check(run.returncode, run.stdout + run.stderr)

    def test_render(self):
        self.assertTrue(GODOT, "Godot fehlt: GODOT=<Pfad> setzen")
        wrapper = shutil.which("xvfb-run")
        if not wrapper and sys.platform.startswith("linux") and not os.environ.get("DISPLAY"):
            self.skipTest("keine Grafik")
        command = ([wrapper, "-a"] if wrapper else []) + SCRIPT + \
            (["--display-driver", "x11"] if wrapper else []) + \
            ["--rendering-driver", "opengl3", "--audio-driver", "Dummy", "--", "--render"]
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run(command, capture_output=True, text=True, timeout=300, env=user_env(home))
        out = run.stdout + run.stderr
        if "Unable to create DisplayServer" in out:
            self.skipTest("keine Anzeige: " + " / ".join(l for l in out.splitlines() if l.startswith("ERROR"))[:300])
        self.check(run.returncode, out)

if __name__ == "__main__":
    unittest.main()
