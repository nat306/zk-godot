#!/usr/bin/env python3
"""Info widgets: modoptions_info (G7-013), input_display (G4-014) and point_tracker (G6-029) in the real client
headless (client/host_test/info_run.gd) and the bridge data with plain Lua 5.1 (tests/info_bridge.lua).
Godot: environment variable GODOT or `godot` in PATH."""
import os, socket, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env
from test_lua_load import DEFAULT_LUAC

CLIENT = os.path.join(ROOT, "client")
BRIDGE = os.path.join(ROOT, "bridge", "recoil", "zkg_bridge.lua")
BAD = ("SCRIPT ERROR", "SHADER ERROR", "INFO FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked")

class InfoWidgets(unittest.TestCase):
    def part(self, name):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with socket.socket() as s:  # a free port: no running bridge joins in
            s.bind(("127.0.0.1", 0))
            port = s.getsockname()[1]
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run([GODOT, "--headless", "--path", CLIENT, "--script", "res://host_test/info_run.gd",
                                  "--", "--port=%d" % port, "--part=" + name, "--no-assets"],
                                 capture_output=True, text=True, timeout=120, env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("INFO ", "SCRIPT", "ERROR", "   at"))
                        and not l.startswith("INFO ok")))
        self.assertEqual(run.returncode, 0, "the test run fails")
        self.assertIn("INFO PART OK %s:" % name, out)
        for bad in BAD:
            self.assertNotIn(bad, out)

    def test_modoptions(self):
        self.part("modoptions")

    def test_input_display(self):
        self.part("input")

    def test_point_tracker(self):
        self.part("points")

    def test_bridge(self):
        lua = os.environ.get("ZKG_LUA") or os.path.join(os.path.dirname(os.environ.get("ZKG_LUAC") or DEFAULT_LUAC),
                                                         "lua5.1")
        run = subprocess.run([lua, os.path.join(ROOT, "tests", "info_bridge.lua"), BRIDGE], capture_output=True,
                             text=True, timeout=30)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertIn("INFO OK:", run.stdout)

    def test_bridge_wiring(self):
        """The places that connect the block INFO with the engine and the messages."""
        with open(BRIDGE, encoding="utf-8") as f:
            source = f.read()
        for needed in ("function widget:MapDrawCmd(playerID, cmdType, px, py, pz, label)\n"
                       "  Info.point(playerID, cmdType, px, py, pz, label)\nend",
                       "Info.hello(), -- nil without changed mod options",
                       "local points = Info.take()",
                       "not damaged and not points then return end",
                       'if points then fields[#fields + 1] = field("points", points) end',
                       "  Info.points = {}\n"):
            self.assertIn(needed, source)

if __name__ == "__main__":
    unittest.main()
