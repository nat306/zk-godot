#!/usr/bin/env python3
"""Widgets ferry and firezone headless (client/host_test/ferry_run.gd): tiles, placing a ferry route and dragging a
firezone through the window, state from game.ferry and game.firezones, ground lines. Without a bridge.
Godot: environment variable GODOT or `godot` in PATH."""
import os, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env

SCRIPT = [GODOT, "--headless", "--path", os.path.join(ROOT, "client"), "--script", "res://host_test/ferry_run.gd"]
BAD = ("SCRIPT ERROR", "SHADER ERROR", "FERRY FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked")

class FerryFirezone(unittest.TestCase):
    def test_widgets(self):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run(SCRIPT, capture_output=True, text=True, timeout=150, env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("FERRY", "SCRIPT", "SHADER", "ERROR", "   at"))))
        self.assertEqual(run.returncode, 0, "ferry test ends with an error")
        self.assertIn("FERRY OK:", out)
        for bad in BAD:
            self.assertNotIn(bad, out)

if __name__ == "__main__":
    unittest.main()
