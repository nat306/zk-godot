#!/usr/bin/env python3
"""Wrecks and debris headless (client/host_test/wrecks_run.gd), without a bridge: input checks of
snapshot.features, batching, fallbacks, every converted model. Godot: environment variable GODOT or `godot` in
PATH."""
import os, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env

SCRIPT = [GODOT, "--headless", "--path", os.path.join(ROOT, "client"), "--script", "res://host_test/wrecks_run.gd",
          "--", "--assets=" + os.path.join(ROOT, "assets-extern")]
BAD = ("SCRIPT ERROR", "SHADER ERROR", "Parse Error", "WRECKS FAIL", "ERROR: ", "ObjectDB instances leaked")

class Wrecks(unittest.TestCase):
    def test_wrecks(self):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run(SCRIPT, capture_output=True, text=True, timeout=120, env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("WRECKS", "SCRIPT", "ERROR"))))
        for bad in BAD:
            self.assertEqual(out.count(bad), 0, "output contains '%s'" % bad)
        self.assertEqual(run.returncode, 0, "the test run fails")
        self.assertIn("WRECKS OK:", out)

if __name__ == "__main__":
    unittest.main()
