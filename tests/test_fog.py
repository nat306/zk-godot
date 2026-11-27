#!/usr/bin/env python3
"""Darstellung des Nebels (client/view/fog.gdshaderinc, fog_control.gd, client/host_test/fog_run.gd).
test_render: Gelaende-, Boden- und Gesteinsshader mit Grafik (OpenGL, unter Linux X11 ueber xvfb-run; ohne Anzeige
uebersprungen. Fehlen libXcursor/libXinerama im System: LD_LIBRARY_PATH). test_keys: Ctrl+L im echten Client,
headless und ohne Bridge. Godot: Umgebungsvariable GODOT oder `godot` im PATH. ZKG_FOG_SHOTS=<Ordner> speichert die
Rasterbilder."""
import os, shutil, socket, subprocess, sys, tempfile, unittest

from test_client import GODOT, ROOT, user_env

SCRIPT = [GODOT, "--path", os.path.join(ROOT, "client"), "--script", "res://host_test/fog_run.gd"]
BAD = ("SCRIPT ERROR", "SHADER ERROR", "FOG FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked")

class Fog(unittest.TestCase):
    def check(self, code, out):
        print("\n".join(l for l in out.splitlines() if l.startswith(("FOG ", "SCRIPT", "SHADER", "ERROR"))))
        self.assertEqual(code, 0, "Nebel-Test endet mit Fehler")
        self.assertIn("FOG OK:", out)
        for bad in BAD:
            self.assertNotIn(bad, out)

    def test_keys(self):
        self.assertTrue(GODOT, "Godot fehlt: GODOT=<Pfad> setzen")
        with socket.socket() as s:  # freier Port, damit keine laufende Bridge mitspielt
            s.bind(("127.0.0.1", 0))
            port = s.getsockname()[1]
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run(SCRIPT + ["--headless", "--", "--keys", "--no-assets", "--port=%d" % port],
                                 capture_output=True, text=True, timeout=180, env=user_env(home))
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
