#!/usr/bin/env python3
"""Range and aim previews (client/view/reach_overlay.gd, client/state/reach.gd) in the real client headless
without a bridge (client/host_test/reach_run.gd). One test per part. Godot: environment variable GODOT or
`godot` in PATH."""
import os, shutil, socket, subprocess, sys, tempfile, unittest

from test_client import GODOT, ROOT, user_env

CLIENT = os.path.join(ROOT, "client")
BAD = ("SCRIPT ERROR", "SHADER ERROR", "REACH FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked")

class Reach(unittest.TestCase):
    def part(self, name, command=(), engine=("--headless",)):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with socket.socket() as s:  # a free port: no running bridge joins in
            s.bind(("127.0.0.1", 0))
            port = s.getsockname()[1]
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run(list(command) + [GODOT, *engine, "--path", CLIENT, "--script", "res://host_test/reach_run.gd",
                                  "--", "--no-assets", "--port=%d" % port, "--part=" + name],
                                 capture_output=True, text=True, timeout=120, env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("REACH ", "SCRIPT", "SHADER", "ERROR", "   at"))))
        self.assertEqual(run.returncode, 0, "the test run fails")
        self.assertIn("REACH PART OK %s:" % name, out)
        if name == "render":  # the GL renderer reports textures of the client's own effects at exit
            out = "\n".join(l for l in out.splitlines() if not l.startswith("ERROR: Texture with GL ID"))
        for bad in BAD:
            self.assertNotIn(bad, out)

    def test_defence_rings(self):
        self.part("defence")

    def test_defence_memory(self):
        self.part("memory")

    def test_selected_weapon_ranges(self):
        self.part("selection")

    def test_decloak_radius(self):
        self.part("decloak")

    def test_blast_radius_at_build_site(self):
        self.part("blast")

    def test_attack_preview(self):
        self.part("aim")

    def test_cost_of_many_rings(self):
        self.part("cost")

    def test_render(self):
        wrapper = shutil.which("xvfb-run")
        if not wrapper and sys.platform.startswith("linux") and not os.environ.get("DISPLAY"):
            self.skipTest("no graphics")
        self.part("render", [wrapper, "-a"] if wrapper else [], (["--display-driver", "x11"] if wrapper else [])
                  + ["--rendering-driver", "opengl3", "--audio-driver", "Dummy"])

if __name__ == "__main__":
    unittest.main()
