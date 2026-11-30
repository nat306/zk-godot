#!/usr/bin/env python3
"""World marks: widgets highlight_geos (G6-023), missile_impacts (G6-034) and sudden_death (G6-032) in the real
client headless (client/host_test/marks_run.gd) and the bridge functions with plain Lua 5.1 and a stubbed engine.
No test with the real engine. Godot: environment variable GODOT or `godot` in PATH."""
import json, os, socket, subprocess, tempfile, unittest

from test_build_helpers import bridge_source
from test_client import GODOT, ROOT, user_env
from test_lua_load import DEFAULT_LUAC

BAD = ("SCRIPT ERROR", "SHADER ERROR", "REACH FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked")

# Stubs for the bridge helpers and the engine; the functions under test come from the bridge itself.
STUB = """
local function isFinite(n) return type(n) == "number" and n == n and n > -math.huge and n < math.huge end
local function jsonStr(s) return '"' .. s .. '"' end
local function jsonNum(n) return string.format("%.6g", n) end
local function jsonBool(b) return b and "true" or "false" end
local function jsonList(f) return "[" .. table.concat(f, ",") .. "]" end
local function jsonObj(f) return "{" .. table.concat(f, ",") .. "}" end
local function field(k, v) return '"' .. k .. '":' .. v end
local function jsonPos(x, y, z) return string.format("[%g,%g,%g]", x, y, z) end
local FeatureDefs = { { geoThermal = true }, { geoThermal = false } }
local WeaponDefs = { { name = "tacnuke_weapon", damageAreaOfEffect = 256 } }
local frame, params, targets, echoed = 100, {}, {}, {}
local Spring = {
  Echo = function(s) echoed[#echoed + 1] = s end,
  GetGameFrame = function() return frame end,
  GetAllFeatures = function() return { 1, 2, 3 } end,
  GetFeatureDefID = function(id) return ({ 1, 2, nil })[id] end,
  GetFeaturePosition = function(id) return 10 * id, 5, 20 end,
  GetUnitPosition = function(id) if targets[id] then return unpack(targets[id]) end end,
  GetGameRulesParam = function(k) return params[k] end,
}
"""


class WorldMarks(unittest.TestCase):
    def part(self, name):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with socket.socket() as s:  # a free port: no running bridge joins in
            s.bind(("127.0.0.1", 0))
            port = s.getsockname()[1]
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run([GODOT, "--headless", "--path", os.path.join(ROOT, "client"), "--script",
                                  "res://host_test/marks_run.gd", "--", "--port=%d" % port, "--part=" + name,
                                  "--no-assets"], capture_output=True, text=True, timeout=120, env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("REACH ", "SCRIPT", "SHADER", "ERROR", "   at"))))
        self.assertEqual(run.returncode, 0, "the test run fails")
        self.assertIn("REACH PART OK %s:" % name, out)
        for bad in BAD:
            self.assertNotIn(bad, out)

    def test_highlight_geos(self):
        self.part("geos")

    def test_missile_impacts(self):
        self.part("missiles")

    def test_sudden_death(self):
        self.part("death")

    def lua(self, body):
        lua = os.environ.get("ZKG_LUA") or os.path.join(os.path.dirname(os.environ.get("ZKG_LUAC") or DEFAULT_LUAC),
                                                         "lua5.1")
        script = STUB + bridge_source("-- BEGIN MARKS", "-- END MARKS") + body + '\nio.write("OK")\n'
        run = subprocess.run([lua, "-"], input=script, capture_output=True, text=True, timeout=30)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual(run.stdout, "OK")

    def test_bridge_geos(self):
        self.lua("""
assert(Marks.geos() == "[[10,5,20]]", Marks.geos())
""")

    def test_bridge_missiles(self):
        self.lua("""
assert(Marks.take(frame) == nil)
Marks.fired(4, 99, 1, 2, 3, 200) Marks.fired(4, 1, 0 / 0, 2, 3, 200)
assert(Marks.take(frame) == nil, "unknown weapon and invalid place")
Marks.fired(4, 1, 1, 2, 3, 101, false)  -- the gadget passes false for a missile that is not homing
targets[8] = { 7, 8, 9 }
Marks.fired(3, 1, 1, 2, 3, 200, 8)
local got = Marks.take(frame)
assert(got == '[{"id":3,"def":"tacnuke_weapon","aoe":256,"pos":[7,8,9],"fire":100,"impact":200,"die":212,'
  .. '"homing":true},{"id":4,"def":"tacnuke_weapon","aoe":256,"pos":[1,2,3],"fire":100,"impact":105,"die":117,'
  .. '"homing":false}]', got)
targets[8] = nil
assert(Marks.take(frame):find('"pos":[7,8,9]', 1, true), "target out of sight: last place kept")
frame = 110 Marks.destroyed(3) Marks.destroyed(55) targets[8] = { 1, 1, 1 }
got = Marks.take(frame)
assert(got:find('"die":122', 1, true) and got:find('"pos":[7,8,9]', 1, true), "destroyed: stops following " .. got)
frame = 117 got = Marks.take(frame)
assert(not got:find('"id":4', 1, true), got)
frame = 122 assert(Marks.take(frame) == nil and Marks.count == 0)
for i = 1, 200 do Marks.fired(i, 1, 1, 2, 3, 300) end
assert(Marks.count == Marks.MAX_MISSILES)
""")

    def test_bridge_sudden_death(self):
        self.lua("""
assert(Marks.suddenDeath() == nil)
params = { suddenDeathFrames = 5000, suddenDeathOriginX = 1, suddenDeathOriginZ = 2, suddenDeathStartDistance = 600 }
assert(Marks.suddenDeath() == '{"frames":5000,"origin":[1,2],"start":600}', Marks.suddenDeath())
params.suddenDeathRadius, params.suddenDeathProgress = -4, 0.5
local fields = {}
Marks.addTo(fields, frame)
assert(#fields == 1 and fields[1] == '"sudden_death":{"frames":5000,"origin":[1,2],"start":600,"radius":-4,'
  .. '"progress":0.5}', fields[1])
Marks.fired(1, 1, 1, 2, 3, 200) fields = {} Marks.addTo(fields, frame)
assert(#fields == 2 and fields[1]:find('^"missiles":%['), fields[1])
""")

    def test_bridge_failure_is_contained(self):
        self.lua("""
Spring.GetGameRulesParam = function() error("boom") end
Marks.guarded("addTo", {}, 1) Marks.guarded("addTo", {}, 1)
assert(#echoed == 1 and echoed[1]:find("boom", 1, true))
""")

    def test_line_colour_is_srgb(self):
        """Without the hint Forward+ takes the colour as linear and mixed colours come out brighter."""
        with open(os.path.join(ROOT, "client", "widgets", "shared", "pixel_lines.gd"), encoding="utf-8") as f:
            self.assertIn("uniform vec4 tint : source_color = vec4(1.0);", f.read())

    def test_minimap_draws_marks(self):
        with open(os.path.join(ROOT, "client", "widgets", "minimap", "widget.gd"), encoding="utf-8") as f:
            self.assertIn('for mark in MapMarks.lines():\n\t\tview.draw_polyline(PackedVector2Array(mark["points"]'
                          '.map(to_map)), mark["colour"], mark["width"], true)', f.read())

    def test_bridge_wiring(self):
        """The call-ins and the places where the bridge sends the marks."""
        with open(os.path.join(ROOT, "bridge", "recoil", "zkg_bridge.lua"), encoding="utf-8") as f:
            source = f.read()
        for text in ('function widget:MissileFired(proID, proOwnerID, weaponDefID, impactX, impactY, impactZ, '
                     'impactFrame, targetID)\n  Marks.guarded("fired", proID, weaponDefID, impactX, impactY, impactZ, '
                     'impactFrame, targetID)',
                     'function widget:MissileDestroyed(proID)\n  Marks.guarded("destroyed", proID)',
                     'function widget:GamePreload()\n  mexCache, mexSent = nil, false',
                     'field("geos", Marks.guarded("geos") or jsonList({}))'):
            self.assertIn(text, source)
        # The marks are added before the snapshot is queued, in the same block; other fields may come between.
        self.assertRegex(source, r'(?m)^  Marks\.guarded\("addTo", fields, frame\)\n'
                                 r'(?:  [^\n]*\n)*?  queueLine\(message\("snapshot", fields\)\)')


if __name__ == "__main__":
    unittest.main()
