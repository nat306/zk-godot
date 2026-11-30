-- The functions cleanText and the INFO block of the bridge (path in arg[1]) with a stubbed engine
-- (tests/test_info_widgets.py). The whole file is also compiled, which checks Lua's limit of 200 locals.
local file = assert(io.open(arg[1], "rb"))
local source = file:read("*a")
file:close()
assert(loadstring(source, "bridge"))

local function cut(from, to)
  local a = assert(source:find(from, 1, true), from)
  local _, b = assert(source:find(to, a, true))
  return source:sub(a, b)
end

local preamble = [[
local MAX_TEXT, OUT_SOFT = 256, 1000
local connected, catalogSent, outbuf = true, true, ""
local function jsonStr(s) return '"' .. s:gsub("\n", "\\n") .. '"' end
local function jsonNum(n) return tostring(n) end
local function jsonPos(x, y, z) return "[" .. x .. "," .. y .. "," .. z .. "]" end
local function field(k, v) return '"' .. k .. '":' .. v end
local function jsonObj(f) return "{" .. table.concat(f, ",") .. "}" end
local function jsonList(f) return "[" .. table.concat(f, ",") .. "]" end
local Info = { points = {} }
local world = { frame = 0, mission = false, options = {}, rules = {}, spec = false, full = false, echo = {} }
-- engine: name, active, spectator, team, ally team
local players = { [0] = { "me", true, false, 0, 0 }, [1] = { "friend", true, false, 2, 0 },
  [2] = { "foe", true, false, 1, 1 }, [3] = { "watcher", true, true, 5, 0 } }
local Spring = {
  GetSpectatingState = function() return world.spec, world.full, false end,
  GetPlayerInfo = function(id) if players[id] then return unpack(players[id]) end end,
  GetMyPlayerID = function() return 0 end,
  ArePlayersAllied = function(a, b) return players[a][5] == players[b][5] end,
  GetGaiaTeamID = function() return 9 end,
  GetTeamColor = function(team) return team / 10, 0, 1, 1 end,
  GetGameFrame = function() return world.frame end,
  GetModOptions = function() return world.options end,
  GetGameRulesParam = function(name) return world.rules[name] end,
  Echo = function(text) world.echo[#world.echo + 1] = text end,
}
local definitions = {
  { key = "section", name = "Section", type = "section" },
  { key = "flag", name = "Flag", desc = "d1\nkey: flag", type = "bool", def = false },
  { key = "number", name = "Number", desc = "d2", type = "number", def = 0.3 },
  { key = "list", name = "List", desc = "d3", type = "list", def = "auto" },
  { key = "text", name = "Text", desc = "d4", type = "string" },
  { key = "option_notes", name = "Notes", desc = "d5", type = "string", def = "" },
  { key = "mutespec", name = "Mute Spectators", desc = "d6", type = "list", def = "autodetect" },
  { key = "minspeed", name = "Minimum game speed", desc = "d7", type = "number", def = 0.3 },
  { key = "hidemodoptionswindow", name = "Hide", desc = "d8", type = "bool", def = false },
}
local VFS = { FileExists = function(name) return world.mission and name == "mission.lua" end,
  Include = function(name) assert(name == "ModOptions.lua") return definitions end }
]]
local chunk = preamble .. cut("local function cleanText(", "\nend\n") .. cut("-- BEGIN INFO", "-- END INFO") .. [[

return Info, world, function(c, k, o) connected, catalogSent, outbuf = c, k, o end
]]
local Info, world, link = assert(loadstring(chunk, "info"))()

local checks = 0
local function check(ok, text)
  checks = checks + 1
  if not ok then error("INFO FAIL: " .. tostring(text), 0) end
end

-- MapDrawCmd arguments as the engine passes them: point (id, type, x, y, z, label), line (id, type, six numbers),
-- erase (id, type, x, y, z, radius).
local function put(...)
  Info.point(...)
  return Info.take()
end
local got = put(1, "point", 10, 20, 30, "Hello")
check(got == '[{"pos":[10,20,30],"color":[0.2,0,1],"label":"Hello"}]', got)
check(Info.take() == nil, "taken once")
check(put(0, "point", 1, 2, 3, "") == '[{"pos":[1,2,3],"color":[0,0,1]}]', "own point without label")
check(put(2, "point", 1, 2, 3, "x") == nil, "enemy")
check(put(1, "line", 1, 2, 3, 4, 5, 6) == nil, "line")
check(put(1, "erase", 1, 2, 3, 100) == nil, "erase")
check(put(1, "point", 1, 2, 3, "Start 2") == nil, "start label")
check(put(1, "point", 1, 2, 3, "Start 1"), "start label of another team")
check(put(1, "point", 1, 2, 3, "abcdefghijklmnopqrs"):find('"label":"abcdefghijklmnop"', 1, true), "16 bytes")
check(put(3, "point", 1, 2, 3, "x"):find('"color":[0.9,0,1]', 1, true), "spectator in Gaia colour")
world.spec = true
check(put(2, "point", 1, 2, 3, "x") == nil, "spectator without full view")
world.full = true
check(put(2, "point", 1, 2, 3, "x"), "spectator with full view")
world.spec, world.full = false, false
for _ = 1, 60 do Info.point(1, "point", 1, 2, 3, "") end
local _, n = Info.take():gsub('"pos"', "")
check(n == 50, "at most 50: " .. n)
link(false, true, "") check(put(1, "point", 1, 2, 3, "") == nil, "not connected")
link(true, false, "") check(put(1, "point", 1, 2, 3, "") == nil, "no catalog")
link(true, true, string.rep("x", 1001)) check(put(1, "point", 1, 2, 3, "") == nil, "buffer full")
link(true, true, "")

local function options(set, rules)
  world.options, world.rules = set, rules or {}
  return Info.modoptions()
end
check(options({}) == nil, "nothing set")
check(options({ flag = "0", number = "0.3", list = "auto", text = "" }) == nil, "defaults as the engine sends them")
check(options({ number = "junk" }) == nil, "unreadable number counts as default")
got = options({ flag = "1" })
check(got == '{"changed":[{"name":"Flag","value":"1","desc":"d1\\nkey: flag"}]}', got)
got = options({ number = "2", list = "on", text = "abc" })
check(got:find('"name":"Number","value":"2"', 1, true) and got:find('"value":"on"', 1, true)
  and got:find('"name":"Text","value":"abc"', 1, true) and got:find("Number") < got:find("List"), got)
check(options({ mutespec = "mute", minspeed = "1" }) == nil, "exceptions alone open no window")
got = options({ mutespec = "mute", flag = "1" })
check(got:find("Mute Spectators", 1, true), "exceptions listed with others")
check(options({ flag = "1", hidemodoptionswindow = "1" }) == nil, "force hide")
got = options({ option_notes = "one\\ntwo" })
check(got:find('"notes":"one\\ntwo"', 1, true), got)
check(not options({ flag = "1" }):find("notes", 1, true), "no notes")
check(options({}, { econ_mult_auto_value = 1.2345 }) == nil, "handicap alone opens no window")
got = options({ flag = "1" }, { econ_mult_auto_value = 1.2345 })
check(got:find('"name":"Handicap Value: 123%","value":"1.235","desc":"The income multipler', 1, true)
  or got:find('"name":"Handicap Value: 123%","value":"1.234","desc":"The income multipler', 1, true), got)
check(options({ flag = "1", singleplayercampaignbattleid = "7" }) == nil, "campaign")
world.mission = true check(options({ flag = "1" }) == nil, "mission") world.mission = false
world.frame = 1801 check(options({ flag = "1" }) == nil, "late")
world.frame = 1800 check(options({ flag = "1" }), "frame 1800")
check(Info.hello():find('^"modoptions":{'), "hello field")
check(options({}) == nil and Info.hello() == nil, "no hello field")
world.options = setmetatable({}, { __index = function() error("boom") end })
check(Info.hello() == nil and #world.echo == 1, "a failure does not cost the greeting")
io.write("INFO OK: " .. checks .. " checks\n")
