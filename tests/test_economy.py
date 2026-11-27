#!/usr/bin/env python3
"""Wirtschaftsleiste (client/host_test/economy_run.gd): Warnschwellen, Blinken, kein Lager, Tooltip; ohne Bridge.
Godot: Umgebungsvariable GODOT oder `godot` im PATH. Der Lauf bekommt ein leeres HOME."""
import os, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env

class Economy(unittest.TestCase):
    def test_economy(self):
        self.assertTrue(GODOT, "Godot fehlt: GODOT=<Pfad> setzen")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run([GODOT, "--headless", "--path", os.path.join(ROOT, "client"),
                                  "--script", "res://host_test/economy_run.gd"], capture_output=True, text=True,
                                 timeout=120, env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("ECONOMY", "SCRIPT", "ERROR"))))
        self.assertEqual(run.returncode, 0, "Test endet mit Fehler")
        self.assertIn("ECONOMY OK:", out)
        for bad in ("SCRIPT ERROR", "ECONOMY FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked"):
            self.assertNotIn(bad, out)

if __name__ == "__main__":
    unittest.main()
