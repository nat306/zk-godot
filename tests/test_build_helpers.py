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

if __name__ == "__main__":
    unittest.main()
