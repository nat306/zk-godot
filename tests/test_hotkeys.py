#!/usr/bin/env python3
"""Zero-K hotkeys for commands and states headless (client/host_test/hotkeys_run.gd): real widgets, input and
key bindings, mock command catalog, no bridge. Godot: environment variable GODOT or `godot` in PATH."""
import os, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env

SCRIPT = [GODOT, "--headless", "--path", os.path.join(ROOT, "client"), "--script",
          "res://host_test/hotkeys_run.gd"]
BAD = ("SCRIPT ERROR", "SHADER ERROR", "HOTKEYS FAIL", "Parse Error", "ERROR: ", "WARNING: ",
       "ObjectDB instances leaked")

class Hotkeys(unittest.TestCase):
    outcome = None

    def output(self):
        """One run for all tests."""
        if type(self).outcome is None:
            type(self).outcome = self.run_script()
        return type(self).outcome

    def part(self, name):
        self.assertIn("HOTKEYS PART %s OK:" % name, self.output()[1])

    def test_default_bindings(self):
        self.part("bindings")

    def test_build_facing_insert_delete(self):
        self.part("facing")

    def test_instant_commands(self):
        self.part("instant")

    def test_area_commands(self):
        self.part("areas")

    def test_impulse_mode(self):
        self.part("states")

    def test_fire_state(self):
        self.part("fire_state")

    def test_clean_run(self):
        run, out = self.output()
        self.assertEqual(run.returncode, 0, "hotkey run ends with an error")
        self.assertIn("HOTKEYS OK:", out)
        for bad in BAD:
            self.assertNotIn(bad, out)

    def run_script(self):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run(SCRIPT, capture_output=True, text=True, timeout=120, env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("HOTKEYS", "SCRIPT", "SHADER", "ERROR", "WARNING"))
                        and not l.startswith("HOTKEYS ok")))
        return run, out

if __name__ == "__main__":
    unittest.main()
