#!/usr/bin/env python3
"""Menu bar, Esc menu, "confine mouse", "minimap right" and quitting (client/host_test/menu_run.gd), without a
bridge. Quitting: one run per way; the process ends by itself with exit 0 and no errors or leaks.
test_render: pointer mode with a display (xvfb-run, skipped without a display); ZKG_SHOTS=<folder> keeps the
screenshots. Godot: environment variable GODOT or `godot` in PATH."""
import os, shutil, subprocess, sys, tempfile, unittest

from test_client import GODOT, ROOT, user_env
from test_minimap import WORLD_LEAK

SCRIPT = [GODOT, "--path", os.path.join(ROOT, "client"), "--script", "res://host_test/menu_run.gd"]
BAD = ("SCRIPT ERROR", "SHADER ERROR", "MENU FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked",
       "resources still in use")

class Menu(unittest.TestCase):
    def run_godot(self, command):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            return subprocess.run(command, capture_output=True, text=True, timeout=120, env=user_env(home))

    def check(self, run, known=None):
        out = run.stdout + run.stderr
        if known:
            out = known.sub("", out)
        print("\n".join(l for l in out.splitlines() if l.startswith(("MENU", "SCRIPT", "SHADER", "ERROR", "WARNING"))))
        self.assertEqual(run.returncode, 0, "menu test ended with an error")
        for bad in BAD:
            self.assertNotIn(bad, out)
        return out

    def test_widget(self):
        self.assertIn("MENU OK:", self.check(self.run_godot(SCRIPT + ["--headless"])))

    def test_quit(self):
        for way in ("confirm", "force", "force_tab", "end"):
            with self.subTest(way):
                out = self.check(self.run_godot(SCRIPT + ["--headless", "--", "--quit=" + way]))
                self.assertIn("MENU quitting\n", out)
                self.assertIn("MENU end", out.split("MENU quitting\n")[1])

    def test_render(self):
        wrapper = shutil.which("xvfb-run")
        if not wrapper and sys.platform.startswith("linux") and not os.environ.get("DISPLAY"):
            self.skipTest("no graphics")
        with tempfile.TemporaryDirectory(prefix="zkg-shots-") as temp:
            folder = os.environ.get("ZKG_SHOTS") or temp
            command = ([wrapper, "-a"] if wrapper else []) + SCRIPT + \
                (["--display-driver", "x11"] if wrapper else []) + \
                ["--rendering-driver", "opengl3", "--audio-driver", "Dummy", "--resolution", "1280x720", "--",
                 "--render=" + folder]
            run = self.run_godot(command)
            if "Unable to create DisplayServer" in run.stdout + run.stderr:
                self.skipTest("no display")
            self.assertIn("MENU OK:", self.check(run, WORLD_LEAK))

if __name__ == "__main__":
    unittest.main()
