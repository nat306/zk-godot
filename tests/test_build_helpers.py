#!/usr/bin/env python3
"""Build helpers in the real client headless without a bridge (client/host_test/build_helpers_run.gd): build ETA
chips, the icon dragged out of the build queue, antinuke coverage while aiming and missile silo rings. One test per
part. Godot: environment variable GODOT or `godot` in PATH."""
import os, socket, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env
from test_lua_load import DEFAULT_LUAC

CLIENT = os.path.join(ROOT, "client")
BAD = ("SCRIPT ERROR", "SHADER ERROR", "REACH FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked")

class BuildHelpers(unittest.TestCase):
    def part(self, name):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with socket.socket() as s:  # a free port: no running bridge joins in
            s.bind(("127.0.0.1", 0))
            port = s.getsockname()[1]
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run([GODOT, "--headless", "--path", CLIENT, "--script",
                                  "res://host_test/build_helpers_run.gd", "--", "--no-assets", "--port=%d" % port,
                                  "--part=" + name], capture_output=True, text=True, timeout=120, env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("REACH ", "SCRIPT", "SHADER", "ERROR", "   at"))))
        self.assertEqual(run.returncode, 0, "the test run fails")
        self.assertIn("REACH PART OK %s:" % name, out)
        for bad in BAD:
            self.assertNotIn(bad, out)

    def test_bridge_stockpile_field(self):
        """weapon.stockpile of the bridge with plain Lua 5.1 and a stubbed engine."""
        with open(os.path.join(ROOT, "bridge", "recoil", "zkg_bridge.lua"), encoding="utf-8") as f:
            source = f.read()
        start = source.index("function weapon.stockpile(")
        function = source[start:source.index("\nend\n", start) + 5]
        script = """
local weapon, wanted, progress = {}, 1, 0.25
local Spring = { GetUnitStockpile = function() return 0, wanted end,
  GetUnitRulesParam = function(_, key) assert(key == "gadgetStockpile") return progress end }
local function field(key, value) return key .. "=" .. value end
""" + function + """
local function run(params)
  local fields = {}
  weapon.stockpile(1, params and { customParams = params }, fields)
  return table.concat(fields, ",")
end
local pile = { stockpiletime = "180" }
assert(run(pile) == "stockpile=0.2500", run(pile))
progress = nil assert(run(pile) == "stockpile=0.0000")
progress = 7 assert(run(pile) == "stockpile=1.0000")
wanted = 0 assert(run(pile) == "")
wanted = 1 assert(run({}) == "" and run(nil) == "")
io.write("OK")
"""
        lua = os.environ.get("ZKG_LUA") or os.path.join(os.path.dirname(os.environ.get("ZKG_LUAC") or DEFAULT_LUAC),
                                                         "lua5.1")
        run = subprocess.run([lua, "-"], input=script, capture_output=True, text=True, timeout=30)
        self.assertEqual((run.returncode, run.stdout), (0, "OK"), run.stderr)

    def test_build_eta(self):
        self.part("eta")

    def test_dragged_queue_icon(self):
        self.part("drag")

    def test_antinuke_coverage(self):
        self.part("antinuke")

    def test_missile_silo_range(self):
        self.part("silo")

if __name__ == "__main__":
    unittest.main()
