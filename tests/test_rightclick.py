#!/usr/bin/env python3
"""Rechtsklick-Regeln wie Zero-K headless (client/host_test/rightclick_run.gd): Bewachen, Zurueckgewinnen,
Metallextraktor, Ziehen; in Welt und Minimap. Ohne Bridge.
Godot: Umgebungsvariable GODOT oder `godot` im PATH."""
import os, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env

SCRIPT = [GODOT, "--headless", "--path", os.path.join(ROOT, "client"), "--script",
          "res://host_test/rightclick_run.gd"]
BAD = ("SCRIPT ERROR", "SHADER ERROR", "RECHTS FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked")

class RightClick(unittest.TestCase):
    def test_rules(self):
        self.assertTrue(GODOT, "Godot fehlt: GODOT=<Pfad> setzen")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run(SCRIPT, capture_output=True, text=True, timeout=180, env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("RECHTS", "SCRIPT", "SHADER", "ERROR"))))
        self.assertEqual(run.returncode, 0, "Rechtsklick-Test endet mit Fehler")
        self.assertIn("RECHTS OK:", out)
        for bad in BAD:
            self.assertNotIn(bad, out)

if __name__ == "__main__":
    unittest.main()
