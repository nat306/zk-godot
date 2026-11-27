#!/usr/bin/env python3
"""Minimap-Widget headless (client/host_test/minimap_run.gd): Kamera, Kamerarahmen, Befehle, Platzierung,
Kartenbild. Ohne Bridge. Godot: Umgebungsvariable GODOT oder `godot` im PATH."""
import os, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env

class Minimap(unittest.TestCase):
    def test_widget(self):
        self.assertTrue(GODOT, "Godot fehlt: GODOT=<Pfad> setzen")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run([GODOT, "--headless", "--path", os.path.join(ROOT, "client"),
                                  "--script", "res://host_test/minimap_run.gd", "--",
                                  os.path.join(ROOT, "assets-extern")], capture_output=True, text=True, timeout=120,
                                 env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("MINIMAP", "SCRIPT", "ERROR"))))
        self.assertEqual(run.returncode, 0, "Minimap-Test endet mit Fehler")
        self.assertIn("MINIMAP OK:", out)
        for bad in ("SCRIPT ERROR", "MINIMAP FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked"):
            self.assertNotIn(bad, out)

if __name__ == "__main__":
    unittest.main()
