#!/usr/bin/env python3
"""Bounded cost of the combat effects headless (client/host_test/effects_run.gd), without a bridge: node budget
under load, reuse, culling outside the view, staged pictures complete. Godot: environment variable GODOT or
`godot` in PATH."""
import os, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env

SCRIPT = [GODOT, "--headless", "--path", os.path.join(ROOT, "client"), "--script", "res://host_test/effects_run.gd"]
BAD = ("SCRIPT ERROR", "SHADER ERROR", "Parse Error", "EFFECTS FAIL", "ERROR: ", "ObjectDB instances leaked")

class Effects(unittest.TestCase):
    def test_bounded_cost(self):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run(SCRIPT, capture_output=True, text=True, timeout=120, env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("EFFECTS", "SCRIPT", "ERROR"))))
        for bad in BAD:
            self.assertEqual(out.count(bad), 0, "output contains '%s'" % bad)
        self.assertEqual(run.returncode, 0, "the test run fails")
        self.assertIn("EFFECTS OK:", out)

if __name__ == "__main__":
    unittest.main()
