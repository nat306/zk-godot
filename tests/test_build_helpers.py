#!/usr/bin/env python3
"""Build helpers in the real client headless without a bridge (client/host_test/build_helpers_run.gd): build ETA
chips, the icon dragged out of the build queue, antinuke coverage while aiming and missile silo rings. One test per
part. Godot: environment variable GODOT or `godot` in PATH."""
import json, os, socket, struct, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env
from test_lua_load import DEFAULT_LUAC

CLIENT = os.path.join(ROOT, "client")
BAD = ("SCRIPT ERROR", "SHADER ERROR", "REACH FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked")

def bridge_source(start, end):
    """The text of the bridge from `start` up to and including the next `end`."""
    with open(os.path.join(ROOT, "bridge", "recoil", "zkg_bridge.lua"), encoding="utf-8") as f:
        source = f.read()
    at = source.index(start)
    return source[at:source.index(end, at) + len(end)]

class BuildHelpers(unittest.TestCase):
    def lua(self, script):
        """Run a script with plain Lua 5.1, return its output."""
        lua = os.environ.get("ZKG_LUA") or os.path.join(os.path.dirname(os.environ.get("ZKG_LUAC") or DEFAULT_LUAC),
                                                         "lua5.1")
        run = subprocess.run([lua, "-"], input=script, capture_output=True, text=True, timeout=30)
        self.assertEqual(run.returncode, 0, run.stderr)
        return run.stdout

    def part(self, name, *args):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with socket.socket() as s:  # a free port: no running bridge joins in
            s.bind(("127.0.0.1", 0))
            port = s.getsockname()[1]
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run([GODOT, "--headless", "--path", CLIENT, "--script",
                                  "res://host_test/build_helpers_run.gd", "--", "--no-assets", "--port=%d" % port,
                                  "--part=" + name, *args], capture_output=True, text=True, timeout=120, env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("REACH ", "SCRIPT", "SHADER", "ERROR", "   at"))))
        self.assertEqual(run.returncode, 0, "the test run fails")
        self.assertIn("REACH PART OK %s:" % name, out)
        for bad in BAD:
            self.assertNotIn(bad, out)

    def test_bridge_stockpile_field(self):
        """weapon.stockpile of the bridge with plain Lua 5.1 and a stubbed engine."""
        function = bridge_source("weapon.STOCKPILERS =", "\n") + bridge_source("function weapon.stockpile(", "\nend\n")
        script = """
local weapon, wanted, progress = {}, 1, 0.25
local Spring = { GetUnitStockpile = function() return 0, wanted end,
  GetUnitRulesParam = function(_, key) assert(key == "gadgetStockpile") return progress end }
local function field(key, value) return key .. "=" .. value end
""" + function + """
local function run(params)
  local fields = {}
  weapon.stockpile(1, params, fields)
  return table.concat(fields, ",")
end
local function unit(name) return { name = name, customParams = { stockpiletime = "30" } } end
for _, name in ipairs({ "staticnuke", "subtacmissile", "shipcarrier" }) do
  assert(run(unit(name)) == "stockpile=0.2500", name .. ": " .. run(unit(name)))
end
-- Other types with a stockpile in Zero-K: no ETA in the template, so nothing is sent.
for _, name in ipairs({ "statictele", "turretaaheavy" }) do
  assert(run(unit(name)) == "", name .. ": " .. run(unit(name)))
end
local pile = unit("staticnuke")
progress = nil assert(run(pile) == "stockpile=0.0000")
progress = 7 assert(run(pile) == "stockpile=1.0000")
wanted = 0 assert(run(pile) == "")
wanted = 1 assert(run(nil) == "")
io.write("OK")
"""
        self.assertEqual(self.lua(script), "OK")

    def test_build_eta_with_sent_progress(self):
        """The estimate fed with build progress exactly as the bridge formats it, sampled like the widget does
        (every 6 game frames): 60 s of constructions that take 450 s, 2500 s and 4000 s, from float32 values."""
        times = (450, 2500, 4000)
        single = lambda v: struct.unpack("f", struct.pack("f", v))[0]  # the engine reports float32
        raw = {t: [single(0.1 + frame / 30.0 / t) for frame in range(0, 1801, 6)] for t in times}
        script = "local weapon = {}\n" + bridge_source("function weapon.progress(", "\nend\n") + "".join(
            "for _, v in ipairs({%s}) do print(%d, weapon.progress(v)) end\n" % (",".join(map(repr, raw[t])), t)
            for t in times)
        sent = {t: [] for t in times}
        for line in self.lua(script).splitlines():
            t, text = line.split()
            sent[int(t)].append(float(text))
        self.assertEqual([len(sent[t]) for t in times], [301] * 3)
        with tempfile.TemporaryDirectory(prefix="zkg-eta-") as folder:
            path = os.path.join(folder, "sent.json")
            with open(path, "w", encoding="utf-8") as f:
                json.dump(sent, f)
            self.part("eta_sent", "--samples=" + path)

    def test_build_eta(self):
        self.part("eta")

    def test_dragged_queue_icon(self):
        self.part("drag")

    def test_antinuke_coverage(self):
        self.part("antinuke")

    def test_missile_silo_range(self):
        self.part("silo")

    def test_build_height(self):
        self.part("height")

    def test_building_starter_key(self):
        self.part("starter")

    def test_first_build_facing(self):
        self.part("facing")

    def helpers(self, script):
        """The build helper functions of the bridge with plain Lua 5.1 and a stubbed engine."""
        source = bridge_source("ZkState.CMD_LEVEL, ", "WG.CommandInsert(-def.id, { x, ground, z, facing }, options, 1)\nend\n")
        stub = """
local ZkState = { failed = {} }
local orders, inserts, health, units, current, built = {}, {}, {}, {}, {}, {}
local groundHeight, buildTest = 100, 2
local CMD = { REMOVE = 2, OPT_SHIFT = 32 }
local WG = { Terraform_GetNextTag = function() return 7 end,
  CommandInsert = function(cmd, params, options, seq) inserts[#inserts + 1] = { cmd, params, options, seq } end }
local Spring = {
  GetMyTeamID = function() return 0 end,
  GetUnitTeam = function() return 0 end,
  GetUnitPosition = function(id) return built[id][1], 0, built[id][2] end,
  GetUnitHealth = function(id) return health[id] end,
  GetTeamUnits = function() return units end,
  GetUnitCurrentCommand = function(id) local c = current[id] if c then return c[1], 0, c[2], c[3], 0, c[4] end end,
  GiveOrderToUnit = function(id, cmd, params, options) orders[#orders + 1] = { id, cmd, params, options } end,
  GetGroundHeight = function() return groundHeight end,
  TestBuildOrder = function() return buildTest end,
}
"""
        self.assertEqual(self.lua(stub + source + script + '\nio.write("OK")'), "OK")

    def test_bridge_building_starter(self):
        """unit_building_starter.lua: CommandNotify, UnitCreated, GameFrame, UnitFinished."""
        self.helpers("""
units = { 1, 2, 3 }
current = { [1] = { -9, 11, 1000, 2000 }, [2] = { -9, 12, 1015, 1985 }, [3] = { -9, 13, 1016, 2000 } }
ZkState.noteBuild(1000, 2000, true)
ZkState.noteBuild(3000, 2000, true)
ZkState.noteBuild(3000, 2000, nil) -- the same spot without the key is forgotten
assert(#ZkState.starts == 1)
built[50] = { 1000, 2000 }
ZkState.unitCreated(50, 1) -- another team
assert(#ZkState.started == 0)
built[51] = { 1016, 2000 }
ZkState.unitCreated(51, 0) -- 16 elmos away is another spot
assert(#ZkState.started == 0)
ZkState.dropStarted() -- nothing has appeared there yet
assert(#ZkState.starts == 1)
ZkState.unitCreated(50, 0)
assert(#ZkState.started == 1)
health[50] = 3
ZkState.removeStarted(1)
assert(#orders == 0 and #ZkState.started == 1, "health 3 is not enough")
health[50] = 4
ZkState.removeStarted(2)
assert(#orders == 0, "odd frames only")
ZkState.removeStarted(3)
assert(#orders == 2 and orders[1][1] == 1 and orders[1][2] == CMD.REMOVE and orders[1][3][1] == 11)
assert(orders[2][1] == 2 and orders[2][3][1] == 12)
assert(#ZkState.started == 0)
ZkState.dropStarted()
assert(#ZkState.starts == 0)
""")

    def test_bridge_build_height(self):
        """gui_persistent_build_height.lua: MousePress decision and SendCommand."""
        self.helpers("""
local def = { id = 9, xsize = 6, zsize = 10, customParams = {}, maxWaterDepth = 20 }
assert(ZkState.buildLevel(def, 0, 0, 0, 0) == nil, "height 0 on buildable ground: plain order")
buildTest = 1
assert(ZkState.buildLevel(def, 0, 0, 0, 0) == 100)
buildTest = 2
assert(ZkState.buildLevel(def, 0, 0, 0, 40) == 140)
assert(ZkState.buildLevel(def, 0, 0, 0, -200) == -20, "limited to the water depth")
local pad = { id = 8, xsize = 4, zsize = 4, customParams = {}, floatOnWater = true }
groundHeight = -50
assert(ZkState.buildLevel(pad, 0, 0, 0, 0) == 2)
assert(ZkState.buildLevel(pad, 0, 0, 0, 40) == 40, "from the water surface")
local mex = { id = 7, xsize = 6, zsize = 6, customParams = { metal_extractor_mult = "1" }, maxWaterDepth = 5000 }
assert(ZkState.buildLevel(mex, 0, 0, 0, 0) == nil)
buildTest = 1
assert(ZkState.buildLevel(mex, 0, 0, 0, 0) == 2)
assert(ZkState.buildLevel(mex, 0, 0, 0, 40) == 40)
groundHeight = 100
assert(ZkState.buildLevel(mex, 0, 0, 0, 40) == 140)
ZkState.terraform(def, 1000, 2000, 1, 140, { 5, 6 }, false)
assert(#orders == 1 and orders[1][1] == 5 and orders[1][2] == 39801)
local p = orders[1][3]
local want = { 1, 0, 1000, 2000, 7, 1, 140, 5, 2, 0,
  1039.9, 2023.9, 1039.9, 1976.1, 960.1, 1976.1, 960.1, 2023.9, 1039.9, 2023.9, 5, 6 }
assert(#p == #want, #p)
for i = 1, #want do assert(math.abs(p[i] - want[i]) < 1e-6, i .. ": " .. p[i]) end
assert(#inserts == 2 and inserts[1][1] == 39736 and inserts[1][2][4] == 7 and inserts[1][4] == nil)
assert(inserts[2][1] == -9 and inserts[2][2][2] == 100 and inserts[2][2][4] == 1 and inserts[2][4] == 1)
assert(not inserts[1][3].shift and inserts[1][3].coded == 0)
ZkState.terraform(def, 1000, 2000, 0, 140, { 5 }, true)
assert(inserts[3][3].shift == true and inserts[3][3].coded == CMD.OPT_SHIFT)
""")

    def test_bridge_wiring(self):
        """The whole bridge with plain Lua 5.1 (tests/build_bridge.lua): build commands through handleCommand, then
        the widget call-ins UnitCreated, GameFrame, UnitFinished and UnitDestroyed."""
        with open(os.path.join(ROOT, "tests", "build_bridge.lua"), encoding="utf-8") as f:
            script = "arg = { %s }\n" % json.dumps(os.path.join(ROOT, "bridge", "recoil", "zkg_bridge.lua")) + f.read()
        self.assertIn("BUILD OK:", self.lua(script))

if __name__ == "__main__":
    unittest.main()
