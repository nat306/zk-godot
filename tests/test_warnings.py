#!/usr/bin/env python3
"""Warnings and reply sounds: widgets attack_warning (G8-009), nuke_warning (G8-002) and noises (G8-006) in the real
client headless (client/host_test/warnings_run.gd), the bridge data with plain Lua 5.1, and the sound converter.
Godot: environment variable GODOT or `godot` in PATH."""
import json, os, socket, struct, subprocess, sys, tempfile, unittest

from test_build_helpers import bridge_source
from test_client import GODOT, ROOT, user_env
from test_lua_load import DEFAULT_LUAC

sys.path.insert(0, os.path.join(ROOT, "tools", "zk_assets"))
import sounds  # noqa: E402

CLIENT = os.path.join(ROOT, "client")
BAD = ("SCRIPT ERROR", "SHADER ERROR", "REACH FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked")

def wav(bits=16, kind=1, samples=400):
    data = bytes(samples * bits // 8)
    fmt = struct.pack("<HHIIHH", kind, 1, 8000, 8000 * bits // 8, bits // 8, bits)
    body = b"WAVEfmt " + struct.pack("<I", 16) + fmt + b"data" + struct.pack("<I", len(data)) + data
    return b"RIFF" + struct.pack("<I", len(body)) + body

def fabricate(folder):
    """An asset folder with tiny sounds; "outside" points out of the folder, "broken" is no WAV."""
    root = os.path.join(folder, "assets")
    os.makedirs(os.path.join(root, "s"))
    for name, data in (("pick", wav()), ("okay", wav(8)), ("hammer", wav()), ("alarm", wav()),
                       ("broken", wav()[:50])):
        with open(os.path.join(root, "s", name + ".wav"), "wb") as f:
            f.write(data)
    with open(os.path.join(folder, "secret.wav"), "wb") as f:
        f.write(wav())
    files = {n: n + ".wav" for n in ("pick", "okay", "hammer", "alarm", "broken")}
    files["outside"] = "../../secret.wav"
    unit = {"select": ["pick", 0.5], "ok": ["okay", 2.0], "build": ["hammer", 1.5]}
    manifest = {"format": 1, "sounds": {"dir": "s/", "files": files,
                "units": {"raider": unit, "con": unit, "mute": {"ok": ["broken", 1], "select": ["gone", 1]}},
                "commander": {"underattack": ["alarm", 0.75]}}}
    with open(os.path.join(root, "manifest.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f)
    return root

class Warnings(unittest.TestCase):
    def lua(self, script):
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
            run = subprocess.run([GODOT, "--headless", "--path", CLIENT, "--script", "res://host_test/warnings_run.gd",
                                  "--", "--port=%d" % port, "--part=" + name, *(args or ["--no-assets"])],
                                 capture_output=True, text=True, timeout=120, env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("REACH ", "SCRIPT", "SHADER", "ERROR", "   at"))))
        self.assertEqual(run.returncode, 0, "the test run fails")
        self.assertIn("REACH PART OK %s:" % name, out)
        for bad in BAD:
            self.assertNotIn(bad, out)

    def test_attack_warning(self):
        self.part("attack")

    def test_nuke_warning(self):
        self.part("nuke")

    def test_noises(self):
        with tempfile.TemporaryDirectory(prefix="zkg-sounds-") as folder:
            self.part("noises", "--assets=" + fabricate(folder))

    def test_bridge_damage(self):
        """Own units only, one entry per unit, bounded, commanders first; nothing without a client."""
        script = """
local connected, catalogSent, outbuf, OUT_SOFT = true, true, {}, 10
local function ownTeam() return 0 end
local function field(k, v) return '"' .. k .. '":' .. v end
local function jsonStr(s) return '"' .. s .. '"' end
local function jsonNum(n) return string.format("%g", n) end
local function jsonPos(x, y, z) return "[" .. x .. "," .. y .. "," .. z .. "]" end
local function jsonObj(f) return "{" .. table.concat(f, ",") .. "}" end
local function jsonList(f) return "[" .. table.concat(f, ",") .. "]" end
local function catalogDef(id) return { name = id == 2 and "com" or "raider" } end
local UnitDefs = { { customParams = {} }, { customParams = { commtype = "1" } } }
local Spring = { GetUnitPosition = function() return 1, 2, 3 end,
  GetUnitHealth = function() return 50, 200 end }
local Warn = { MAX = 3, hits = {}, order = {} }
""" + bridge_source("-- BEGIN WARN", "-- END WARN") + """
assert(Warn.take() == nil)
Warn.damaged(1, 1, 1, 5) Warn.damaged(1, 1, 0, 0) Warn.damaged(1, 1, 0, -3) Warn.damaged(1, 1, 0, 1/0)
assert(Warn.take() == nil, "foreign team and no damage")
connected = false Warn.damaged(1, 1, 0, 5) connected = true
catalogSent = false Warn.damaged(1, 1, 0, 5) catalogSent = true
for i = 1, 11 do outbuf[i] = "" end Warn.damaged(1, 1, 0, 5) outbuf = {}
assert(Warn.take() == nil, "no client")
Warn.damaged(7, 1, 0, 5) Warn.damaged(7, 1, 0, 30) Warn.damaged(7, 1, 0, 2)
local one = Warn.take()
assert(one == '[{"unit":7,"def":"raider","pos":[1,2,3],"damage":30,"hp":0.25}]', one)
assert(Warn.take() == nil, "taken once")
for i = 1, 5 do Warn.damaged(i, 1, 0, 5) end
Warn.damaged(9, 2, 0, 5)
local all = Warn.take()
local _, n = all:gsub('"unit"', "")
assert(n == 3 and all:find('"unit":9', 1, true) and not all:find('"unit":4', 1, true), all)
io.write("OK")
"""
        self.assertEqual(self.lua(script), "OK")

    def test_bridge_wiring(self):
        with open(os.path.join(ROOT, "bridge", "recoil", "zkg_bridge.lua"), encoding="utf-8") as f:
            source = f.read()
        self.assertIn("function widget:UnitDamaged(", source)
        self.assertIn('Spring.GetGameRulesParam("recentNukeLaunch") == 1', source)

    def test_converter_checks_wav(self):
        sounds.check_wav("a", wav())
        sounds.check_wav("a", wav(8))
        for bad in (wav()[:50], wav(kind=3), wav(24), b"OggS" + bytes(60), wav(samples=0),
                    wav(samples=2 * 1024 * 1024)):
            with self.assertRaises(ValueError):
                sounds.check_wav("a", bad)

    def test_converter_unit_sounds(self):
        params = sounds.custom_params('customParams = { soundok = [[tank_move]], soundselect = "pick",\n'
                                      '-- soundbuild = [[no]],\n soundok_vol = [[0.5]], commtype = "6" }')
        self.assertEqual(params, {"soundok": "tank_move", "soundselect": "pick", "soundok_vol": "0.5",
                                  "commtype": "6"})
        got = sounds.entry({"ok": {1: "base", "volume": 2.0}, "build": {1: "hammer"}}, params, {"pick": 0.25}, 2.0)
        self.assertEqual(got, {"ok": ["tank_move", 1.0], "select": ["pick", 0.5], "build": ["hammer", 2.0]})
        self.assertEqual(sounds.entry(None, {"soundok": "../x"}, {}, 1.0), {})

    def test_stored_sounds(self):
        with open(os.path.join(ROOT, "assets-extern", "manifest.json"), encoding="utf-8") as f:
            m = json.load(f)["sounds"]
        self.assertEqual(m["units"]["dynstrike1"]["underattack"][0], "alarm")
        used = {v[0] for e in list(m["units"].values()) + [m["commander"]] for v in e.values()}
        for name in used & set(m["files"]):
            with open(os.path.join(ROOT, "assets-extern", m["dir"], m["files"][name]), "rb") as f:
                sounds.check_wav(name, f.read())
        self.assertIn("alarm", m["files"])

if __name__ == "__main__":
    unittest.main()
