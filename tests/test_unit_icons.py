#!/usr/bin/env python3
"""Einheitensymbole am Bildrand und knapp vor der Kameraebene headless (client/host_test/unit_icons_run.gd),
ohne Bridge: keine Meldung "triangulation failed", sichtbare Symbole bleiben, unsichtbare werden nicht gezeichnet.
Godot: Umgebungsvariable GODOT oder `godot` im PATH."""
import os, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env

SCRIPT = [GODOT, "--headless", "--path", os.path.join(ROOT, "client"), "--script",
          "res://host_test/unit_icons_run.gd"]
BAD = ("triangulation failed", "SCRIPT ERROR", "SHADER ERROR", "Parse Error", "SYMBOLE FAIL", "ERROR: ",
       "ObjectDB instances leaked")

class UnitIcons(unittest.TestCase):
    def test_edges(self):
        self.assertTrue(GODOT, "Godot fehlt: GODOT=<Pfad> setzen")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run(SCRIPT, capture_output=True, text=True, timeout=120, env=user_env(home))
        out = run.stdout + run.stderr
        lines = out.splitlines()
        print("\n".join(l for l in lines if l.startswith("SYMBOLE")))
        errors = [l for l in lines if l.startswith(("SCRIPT", "SHADER", "ERROR"))]
        print("%d Fehlerzeilen, davon 'triangulation failed': %d" % (len(errors), out.count("triangulation failed")))
        print("\n".join(errors[:5]))
        for bad in BAD:
            self.assertEqual(out.count(bad), 0, "Ausgabe enthaelt '%s'" % bad)
        self.assertEqual(run.returncode, 0, "Symbol-Test endet mit Fehler")
        self.assertIn("SYMBOLE OK:", out)

if __name__ == "__main__":
    unittest.main()
