#!/usr/bin/env python3
"""Pre-selection, camera positions, camera smoothness, middle button scrolling and hidden interface headless
(client/host_test/view_controls_run.gd), one test per function. Without a bridge.
Godot: environment variable GODOT or `godot` in PATH."""
import os, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env

SCRIPT = [GODOT, "--headless", "--path", os.path.join(ROOT, "client"), "--script",
          "res://host_test/view_controls_run.gd"]
BAD = ("SCRIPT ERROR", "SHADER ERROR", "VIEWCTL FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked")

class ViewControls(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        assert GODOT, "Godot missing: set GODOT=<path>"
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            cls.run_ = subprocess.run(SCRIPT, capture_output=True, text=True, timeout=150, env=user_env(home))
        cls.out = cls.run_.stdout + cls.run_.stderr
        print("\n".join(l for l in cls.out.splitlines()
                        if l.startswith(("VIEWCTL", "SCRIPT", "SHADER", "ERROR", "WARNING", "   at"))))

    def part(self, name):
        self.assertIn("VIEWCTL PART %s OK:" % name, self.out)

    def test_preselection(self):
        self.part("preselection")

    def test_camera_positions(self):
        self.part("positions")

    def test_camera_smoothness(self):
        self.part("smooth")

    def test_middle_button_scrolling(self):
        self.part("scroll")

    def test_hide_interface(self):
        self.part("hide")

    def test_preselection_rules(self):
        self.part("rules")

    def test_preselection_cost(self):
        self.part("cost")

    def test_shots_without_marks(self):
        self.part("still")

    def test_run_clean(self):
        self.assertEqual(self.run_.returncode, 0, "run ends with an error")
        self.assertIn("VIEWCTL OK", self.out)
        for bad in BAD:
            self.assertNotIn(bad, self.out)

if __name__ == "__main__":
    unittest.main()
