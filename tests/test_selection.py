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
    @classmethod
    def setUpClass(cls):
        cls.outcome = None

    def output(self):
        """One run for all tests."""
        if type(self).outcome is None:
            type(self).outcome = self.run_script()
        return type(self).outcome

    def part(self, name):
        self.assertIn("AUSWAHL PART %s OK:" % name, self.output()[1])

    def test_select_hotkeys(self):
        self.part("hotkeys")

    def test_click_leeway(self):
        self.part("leeway")

    def test_shift_adds_to_group(self):
        self.part("shift_adds")

    def test_auto_group(self):
        self.part("auto_group")

    def run_script(self):
        self.assertTrue(GODOT, "Godot fehlt: GODOT=<Pfad> setzen")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run(SCRIPT, capture_output=True, text=True, timeout=180, env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("AUSWAHL", "SCRIPT", "SHADER", "ERROR", "WARNING"))))
        return run, out

    def test_rules(self):
        run, out = self.output()
        self.assertEqual(run.returncode, 0, "Auswahltest endet mit Fehler")
        self.assertIn("AUSWAHL OK:", out)
        for bad in BAD:
            self.assertNotIn(bad, out)

if __name__ == "__main__":
    unittest.main()
