#!/usr/bin/env python3
"""Metal highlight (G6-024), reclaim totals (G5-007) and unit hover highlight (G6-036): the widgets with the
real host, input and world view (client/host_test/reclaim_run.gd, headless, without a bridge), one test per
function, and the features block of the bridge with plain Lua 5.1 (tests/feature_bridge.lua, stubbed engine).
Expected values come from the Zero-K widgets (see the widget READMEs).
Godot: environment variable GODOT or `godot` in PATH. Lua: environment variable LUA, `lua5.1` in PATH or the
test host's copy; a missing interpreter fails."""
import os, re, shutil, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env

LUA = os.environ.get("LUA") or shutil.which("lua5.1") or "/home/teamkit/zk-godot-test/lua51/usr/bin/lua5.1"
SCRIPT = [GODOT, "--headless", "--path", os.path.join(ROOT, "client"), "--script", "res://host_test/reclaim_run.gd"]
BAD = ("SCRIPT ERROR", "SHADER ERROR", "RECLAIM FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked",
       "resources still in use")

class Bridge(unittest.TestCase):
    def test_features_of_the_bridge(self):
        self.assertTrue(os.path.isfile(LUA), "no Lua 5.1: set LUA=<path>")
        run = subprocess.run([LUA, os.path.join(ROOT, "tests", "feature_bridge.lua"),
                              os.path.join(ROOT, "bridge", "recoil", "zkg_bridge.lua")],
                             capture_output=True, text=True, timeout=90)
        print(run.stdout + run.stderr)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertIn("FEATURES OK:", run.stdout)

class Widgets(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        assert GODOT, "Godot missing: set GODOT=<path>"
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            cls.run_ = subprocess.run(SCRIPT, capture_output=True, text=True, timeout=150, env=user_env(home))
        cls.out = cls.run_.stdout + cls.run_.stderr
        print("\n".join(l for l in cls.out.splitlines()
                        if l.startswith(("RECLAIM", "SCRIPT", "SHADER", "ERROR", "WARNING", "   at"))))

    def part(self, name):
        self.assertIn("RECLAIM PART %s OK:" % name, self.out)

    def test_feature_resources(self):
        self.part("state")

    def test_metal_highlight(self):
        self.part("highlight")

    def test_reclaim_totals(self):
        self.part("sum")

    def test_unit_hover(self):
        self.part("hover")

    def test_overlays_add_light(self):
        """ZK gfx_highlight_api_gl4.lua draws with gl.Blending(GL.SRC_ALPHA, GL.ONE): the overlay only adds
        light. Pixels need a renderer, so this reads the shader sources."""
        def code(path):
            with open(os.path.join(ROOT, "client", path), encoding="utf-8") as f:
                return re.sub(r"//[^\n]*", "", f.read())

        modes = re.search(r"render_mode([^;]*);", code("widgets/unit_highlight/highlight.gdshader")).group(1)
        self.assertIn("blend_add", [m.strip() for m in modes.split(",")])
        block = re.search(r"if \(highlight &&[^{]*\{([^{}]*)\}", code("view/wreck.gdshader")).group(1)
        written = re.findall(r"\b([A-Z_]+)\s*([-+*/]?)=(?!=)", block)
        self.assertEqual(written, [("EMISSION", "+")], "the metal highlight may only add to the lit colour")

    def test_cost(self):
        self.part("cost")

    def test_run_clean(self):
        self.assertEqual(self.run_.returncode, 0, "run ends with an error")
        self.assertIn("RECLAIM OK", self.out)
        for bad in BAD:
            self.assertNotIn(bad, self.out)

if __name__ == "__main__":
    unittest.main()
