#!/usr/bin/env python3
"""Icons above units: the row (G6-004), rank icons (G6-005) and state icons (G6-006). The widgets in the real
client headless without a bridge (client/host_test/unit_status_run.gd), the bridge fields with plain Lua 5.1.
Godot: environment variable GODOT or `godot` in PATH."""
import os, re, shutil, socket, subprocess, sys, tempfile, unittest

from test_build_helpers import bridge_source
from test_client import GODOT, ROOT, user_env
from test_lua_load import DEFAULT_LUAC

BAD = ("SCRIPT ERROR", "SHADER ERROR", "REACH FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked")
# The compatibility renderer reports these on quit as soon as a unit was drawn close up, also without any icon.
KNOWN = re.compile(r"(?m)^ERROR: Texture with GL ID of \d+: leaked 349524 bytes\.$")

class UnitStatus(unittest.TestCase):
    def part(self, name, prefix=(), display=("--headless",)):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with socket.socket() as s:  # a free port: no running bridge joins in
            s.bind(("127.0.0.1", 0))
            port = s.getsockname()[1]
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run([*prefix, GODOT, *display, "--path", os.path.join(ROOT, "client"), "--script",
                                  "res://host_test/unit_status_run.gd", "--", "--no-assets", "--port=%d" % port,
                                  "--part=" + name], capture_output=True, text=True, timeout=120, env=user_env(home))
        out = run.stdout + run.stderr
        if name == "render":
            out = KNOWN.sub("", out)
        print("\n".join(l for l in out.splitlines() if l.startswith(("REACH ", "SCRIPT", "SHADER", "ERROR", "   at"))))
        self.assertEqual(run.returncode, 0, "the test run fails")
        self.assertIn("REACH PART OK %s:" % name, out)
        for bad in BAD:
            self.assertNotIn(bad, out)

    def test_icon_row(self):
        self.part("row")

    def test_rank_icons(self):
        self.part("rank")

    def test_state_icons(self):
        self.part("state")

    def test_rendered_row(self):
        wrapper = shutil.which("xvfb-run")
        if not wrapper and sys.platform.startswith("linux") and not os.environ.get("DISPLAY"):
            self.skipTest("no graphics")
        self.part("render", [wrapper, "-a"] if wrapper else [], (["--display-driver", "x11"] if wrapper else [])
                  + ["--rendering-driver", "opengl3", "--audio-driver", "Dummy"])

    def test_bridge_fields(self):
        """weapon.badges of the bridge with plain Lua 5.1 and a stubbed engine."""
        lua = os.environ.get("ZKG_LUA") or os.path.join(os.path.dirname(os.environ.get("ZKG_LUAC") or DEFAULT_LUAC),
                                                         "lua5.1")
        script = """
local weapon, experience, fire, move = {}, 0, 2, 1
local Spring = { GetUnitExperience = function() if experience then return experience, 0.9 end end,
  GetUnitStates = function(_, asTable) assert(asTable == false) return fire, move, -1 end }
local function field(key, value) return key .. "=" .. value end
local function jsonNum(v) return tostring(v) end
""" + bridge_source("function weapon.badges(", "\nend\n") + """
local function run(ud) local f = {} weapon.badges(1, ud, f) return table.concat(f, ",") end
local function expect(ud, text) assert(run(ud) == text, run(ud) .. " instead of " .. text) end
local both = "firestate=2,movestate=1"
expect({ canAttack = true, canMove = true }, both)
expect({ canAttack = true, isBuilding = true, canMove = true }, "firestate=2")
expect({ isFactory = true, isBuilding = true, canPatrol = true }, both)
expect({ canMove = true }, "movestate=1")
expect({ canPatrol = true, isBuilding = true }, "")
expect({}, "")
expect(nil, "")
experience = 0.98 expect(nil, "")
experience = 0.995 expect(nil, "rank=1")
experience = 3.7 expect({ canMove = true }, "rank=3,movestate=1")
experience = 25 expect(nil, "rank=10")
experience = nil fire, move = nil, nil expect({ canAttack = true, canMove = true }, "")
io.write("OK")
"""
        run = subprocess.run([lua, "-"], input=script, capture_output=True, text=True, timeout=30)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual(run.stdout, "OK")

    def test_bridge_sends_only_allied(self):
        call = 'if visibility == "own" or visibility == "ally" then weapon.badges(id, ud, fields) end'
        self.assertIn(call, bridge_source("local function unitJson(", "\nend\n"))

if __name__ == "__main__":
    unittest.main()
