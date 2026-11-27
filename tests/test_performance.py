#!/usr/bin/env python3
"""The shortcuts for large games headless (client/host_test/performance_run.gd), without a bridge: the building
site index answers like a full search, metal spots show and turn as before, and standing units look like units
that run the full update every frame. Godot: environment variable GODOT or `godot` in PATH."""
import os, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env

SCRIPT = [GODOT, "--headless", "--path", os.path.join(ROOT, "client"), "--script",
          "res://host_test/performance_run.gd"]
BAD = ("SCRIPT ERROR", "SHADER ERROR", "Parse Error", "PERF FAIL", "ERROR: ", "ObjectDB instances leaked")

class Performance(unittest.TestCase):
    def test_shortcuts(self):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run(SCRIPT, capture_output=True, text=True, timeout=120, env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("PERF", "SCRIPT", "ERROR"))))
        for bad in BAD:
            self.assertEqual(out.count(bad), 0, "output contains '%s'" % bad)
        self.assertEqual(run.returncode, 0, "the test run fails")
        self.assertIn("PERF OK:", out)

if __name__ == "__main__":
    unittest.main()
