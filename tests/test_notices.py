#!/usr/bin/env python3
"""Message helpers: widgets morph_notice (G8-011), unit_marker (G6-033) and ignore (G7-019) in the real client
headless (client/host_test/notices_run.gd), and the morph report of the bridge with plain Lua 5.1.
Godot: environment variable GODOT or `godot` in PATH."""
import os, socket, subprocess, tempfile, unittest

from test_build_helpers import bridge_source
from test_client import GODOT, ROOT, user_env
from test_lua_load import DEFAULT_LUAC

CLIENT = os.path.join(ROOT, "client")
BAD = ("SCRIPT ERROR", "SHADER ERROR", "REACH FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked")

STUBS = r"""
local connected, outbuf, OUT_SOFT, queued, myTeam = true, {}, 10, {}, 0
local function ownTeam() return myTeam end
local function cleanText(s, n) return (s:sub(1, n or 512)) end
local function field(k, v) return '"' .. k .. '":' .. v end
local function jsonStr(s) return '"' .. s .. '"' end
local function jsonNum(n) return tostring(n) end
local function jsonBool(b) return tostring(b) end
local function message(kind, f) return kind .. "{" .. table.concat(f, ",") .. "}" end
local function queueLine(l) queued[#queued + 1] = l end
local function sendError() end
local params = { [1] = 2 }
local Spring = {
  GetUnitRulesParam = function(id, key) assert(key == "wasMorphedTo") return params[id] end,
  GetUnitDefID = function(id) return id == 2 and 2 or 1 end,
  Utilities = { GetHumanName = function(ud, id) return ud.humanName .. " #" .. id end },
}
local UnitDefs = { { name = "a", humanName = "Old (1)" }, { name = "b", humanName = "New" } }
local WG = { Translate = function(db, key, v)
  assert(db == "interface" and key == "morph_complete")
  return "Morph complete: " .. v.old .. " -> " .. v.new
end }
"""

class Notices(unittest.TestCase):
    def part(self, name):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with socket.socket() as s:  # a free port: no running bridge joins in
            s.bind(("127.0.0.1", 0))
            port = s.getsockname()[1]
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run([GODOT, "--headless", "--path", CLIENT, "--script", "res://host_test/notices_run.gd",
                                  "--", "--port=%d" % port, "--part=" + name, "--no-assets"],
                                 capture_output=True, text=True, timeout=120, env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("REACH ", "SCRIPT", "SHADER", "ERROR", "   at"))))
        self.assertEqual(run.returncode, 0, "the test run fails")
        self.assertIn("REACH PART OK %s:" % name, out)
        for bad in BAD:
            self.assertNotIn(bad, out)

    def test_morph_notice(self):
        self.part("morph")

    def test_unit_marker(self):
        self.part("marker")

    def test_ignore(self):
        self.part("ignore")

    def test_bridge_morph(self):
        """Own morphed units only; the line of the ZK widget leaves the chat, for players only."""
        script = STUBS + bridge_source("-- BEGIN CHAT", "-- END CHAT") + r"""
Chat.morphed(1, 1, 0)
assert(queued[1] == 'morph{"old":"Old (1) #1","new":"New #2"}', queued[1])
Chat.morphed(1, 1, 5) Chat.morphed(3, 1, 0)
connected = false Chat.morphed(1, 1, 0) connected = true
for i = 1, 11 do outbuf[i] = "" end Chat.morphed(1, 1, 0) outbuf = {}
myTeam = nil Chat.morphed(1, 1, 0) myTeam = 0
assert(#queued == 1, "own morphed units with a client only")
local function game(text) return Chat.line({ msgtype = "game_message", text = text, argument = text }) end
assert(game("Morph complete: Old (1) -> New") == nil, "line of the ZK widget dropped")
assert(game("Morph complete soon") == "game" and game("x Morph complete: a -> b") == "game")
assert(Chat.line({ msgtype = "player_to_everyone", text = "Morph complete: a -> b" }) == "all", "player chat stays")
myTeam = nil assert(game("Morph complete: a -> b") == "game", "spectators keep the engine's line")
myTeam = 0 WG = nil assert(game("Morph complete: a -> b") == "game")
io.write("OK")
"""
        self.lua(script)

    def test_bridge_wiring(self):
        """widget:UnitDestroyed, run with the chat block, reports the morph of an own unit."""
        with open(os.path.join(ROOT, "bridge", "recoil", "zkg_bridge.lua"), encoding="utf-8") as f:
            source = f.read()
        head = "\nfunction widget:UnitDestroyed("
        self.assertEqual(source.count(head), 1)
        callin = head + source.split(head, 1)[1].split("\nend\n", 1)[0] + "\nend\n"
        self.lua(STUBS + bridge_source("-- BEGIN CHAT", "-- END CHAT") + r"""
local widget, sensing = {}, { values = {} }
local function unitDestroyed() end
local Avoid = { guarded = function() end }
local ZkState = { guarded = function() end }
""" + callin + r"""
widget:UnitDestroyed(1, 1, 0)
assert(#queued == 1 and queued[1] == 'morph{"old":"Old (1) #1","new":"New #2"}', "morph not reported")
widget:UnitDestroyed(3, 1, 0)
assert(#queued == 1, "destroyed without a morph")
io.write("OK")
""")

    def lua(self, script):
        lua = os.environ.get("ZKG_LUA") or os.path.join(os.path.dirname(os.environ.get("ZKG_LUAC") or DEFAULT_LUAC),
                                                         "lua5.1")
        run = subprocess.run([lua, "-"], input=script, capture_output=True, text=True, timeout=30)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual(run.stdout, "OK")

if __name__ == "__main__":
    unittest.main()
