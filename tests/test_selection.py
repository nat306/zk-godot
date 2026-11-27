#!/usr/bin/env python3
"""Auswahl und Kontrollgruppen wie Zero-K headless (client/host_test/selection_run.gd): Klick, Rahmen,
Doppelklick mit Zusatztasten, Rangfilter, Auswahltasten, Gruppen 0-9, Ctrl-Klick am Mac. Ohne Bridge.
Godot: Umgebungsvariable GODOT oder `godot` im PATH."""
import os, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env

SCRIPT = [GODOT, "--headless", "--path", os.path.join(ROOT, "client"), "--script",
          "res://host_test/selection_run.gd"]
BAD = ("SCRIPT ERROR", "SHADER ERROR", "AUSWAHL FAIL", "Parse Error", "ERROR: ", "WARNING: ",
       "ObjectDB instances leaked")

class Selection(unittest.TestCase):
    def test_rules(self):
        self.assertTrue(GODOT, "Godot fehlt: GODOT=<Pfad> setzen")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run(SCRIPT, capture_output=True, text=True, timeout=180, env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("AUSWAHL", "SCRIPT", "SHADER", "ERROR", "WARNING"))))
        self.assertEqual(run.returncode, 0, "Auswahltest endet mit Fehler")
        self.assertIn("AUSWAHL OK:", out)
        for bad in BAD:
            self.assertNotIn(bad, out)

if __name__ == "__main__":
    unittest.main()
