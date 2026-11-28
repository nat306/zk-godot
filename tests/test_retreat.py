#!/usr/bin/env python3
"""Widgets retreat and behaviour headless (client/host_test/retreat_run.gd): placing a retreat zone through the tile,
zones from game.havens, options, double right click as attack move, the Shift press switch. Without a bridge.
Godot: environment variable GODOT or `godot` in PATH."""
import os, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env

SCRIPT = [GODOT, "--headless", "--path", os.path.join(ROOT, "client"), "--script", "res://host_test/retreat_run.gd"]
BAD = ("SCRIPT ERROR", "SHADER ERROR", "RETREAT FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked")

class Retreat(unittest.TestCase):
    def test_widgets(self):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run(SCRIPT, capture_output=True, text=True, timeout=150, env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("RETREAT", "SCRIPT", "SHADER", "ERROR", "   at"))))
        self.assertEqual(run.returncode, 0, "retreat test ends with an error")
        self.assertIn("RETREAT OK:", out)
        for bad in BAD:
            self.assertNotIn(bad, out)

if __name__ == "__main__":
    unittest.main()
