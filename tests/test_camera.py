#!/usr/bin/env python3
"""Camera widget headless (client/host_test/camera_run.gd): turn at the match start, Flip tile, missing start data,
spectator, selection and orders with a turned camera, minimap. Without a bridge.
Godot: environment variable GODOT or `godot` in PATH."""
import os, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env

SCRIPT = [GODOT, "--headless", "--path", os.path.join(ROOT, "client"), "--script", "res://host_test/camera_run.gd"]
BAD = ("SCRIPT ERROR", "SHADER ERROR", "CAMERA FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked")

class Camera(unittest.TestCase):
    def test_widget(self):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run(SCRIPT, capture_output=True, text=True, timeout=150, env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("CAMERA", "SCRIPT", "SHADER", "ERROR", "   at"))))
        self.assertEqual(run.returncode, 0, "camera test ends with an error")
        self.assertIn("CAMERA OK:", out)
        for bad in BAD:
            self.assertNotIn(bad, out)

if __name__ == "__main__":
    unittest.main()
