#!/usr/bin/env python3
"""Ground texture layers headless (client/host_test/ground_layers_run.gd), without a bridge: the mean colour the
terrain shader divides by equals the linear mean over all pixels, and missing files give one warning each.
Godot: environment variable GODOT or `godot` in PATH."""
import os, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env

SCRIPT = [GODOT, "--headless", "--path", os.path.join(ROOT, "client"), "--script",
          "res://host_test/ground_layers_run.gd"]
BAD = ("SCRIPT ERROR", "SHADER ERROR", "Parse Error", "GROUND FAIL", "ERROR: ", "ObjectDB instances leaked")

class GroundLayers(unittest.TestCase):
    def test_mean_and_warning(self):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run(SCRIPT, capture_output=True, text=True, timeout=120, env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("GROUND", "SCRIPT", "ERROR", "WARNING"))))
        for bad in BAD:
            self.assertEqual(out.count(bad), 0, "output contains '%s'" % bad)
        self.assertEqual(run.returncode, 0, "the test run fails")
        self.assertIn("GROUND OK:", out)
        warnings = [l for l in out.splitlines() if l.startswith("WARNING: Ground layers")]
        self.assertEqual(len(warnings), 2, "one warning per broken folder: %s" % warnings)
        self.assertIn("Rock023/NormalGL.jpg", warnings[0])
        self.assertIn("Ground054/Color.jpg", warnings[1])

if __name__ == "__main__":
    unittest.main()
