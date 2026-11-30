-- The places which connect the INFO block of the bridge (path in arg[1]) with the engine and the messages
-- (tests/test_info_widgets.py): the whole bridge is loaded as a widget with a stubbed engine and socket, connects
-- through widget:Update, receives widget:MapDrawCmd and is judged by the lines it sends.
local file = assert(io.open(arg[1], "rb"))
local source = file:read("*a")
file:close()

local errors, sent = {}, ""
local broken = false -- the client closed the connection
local socket = {
  tcp = function()
    return {
      settimeout = function() end,
      connect = function() return 1 end,
      send = function(_, data) sent = sent .. data return #data end,
      receive = function() if broken then return nil, "closed", "" end return nil, "timeout", "" end,
      close = function() end,
    }
  end,
  select = function() return {}, {} end,
}

local function constants(values)
  local n = 0
  return setmetatable(values, { __index = function(t, k) n = n + 1 rawset(t, k, 1000 + n) return 1000 + n end })
end
-- Anything the greeting and the update path call but these checks do not read.
local any = {}
setmetatable(any, { __index = function() return any end, __call = function() end })

local options = { flag = "1" }
local spring = {
  GetGameFrame = function() return 10 end,
  GetMyTeamID = function() return 0 end,
  GetMyAllyTeamID = function() return 0 end,
  GetMyPlayerID = function() return 0 end,
  GetSpectatingState = function() return false, false end,
  IsGameOver = function() return false end,
  GetPlayerInfo = function(id)
    if id == 0 then return "me", true, false, 0, 0 end
    if id == 1 then return "friend", true, false, 2, 0 end
  end,
  ArePlayersAllied = function() return true end,
  GetTeamColor = function() return 1, 0, 0, 1 end,
  GetGaiaTeamID = function() return 9 end,
  GetTeamList = function() return {} end,
  GetTeamInfo = function() return 0, 0, false, false, "side", 0 end,
  GetAllyTeamList = function() return {} end,
  GetPlayerList = function() return {} end,
  GetTeamUnits = function() return {} end,
  GetAllUnits = function() return {} end,
  GetVisibleUnits = function() return {} end,
  GetSelectedUnits = function() return {} end,
  GetModOptions = function() return options end,
  GetGameRulesParam = function() return nil end,
  GetConfigInt = function(_, default) return default end,
  Echo = function(text) if tostring(text):find("rror") then errors[#errors + 1] = tostring(text) end end,
}
local definitions = { { key = "flag", name = "Flag", desc = "what it does", type = "bool", def = false } }

local env
env = {
  widget = {}, widgetHandler = {}, WG = {}, socket = socket, CMD = constants({}), CMDTYPE = constants({}),
  Spring = setmetatable(spring, { __index = function() return function() end end }),
  VFS = { FileExists = function() return false end,
    Include = function(name) if name == "ModOptions.lua" then return definitions end return any end },
  UnitDefs = {}, UnitDefNames = {}, WeaponDefs = {},
  Game = { mapSizeX = 8192, mapSizeZ = 8192, maxUnits = 32000, gameSpeed = 30, mapName = "Test Map" },
}
local engine = { gl = true, GL = true, Script = true, Engine = true, FeatureDefs = true }
setmetatable(env, { __index = function(_, key)
  if engine[key] then return any end
  return _G[key]
end })
local chunk = assert(loadstring(source, "bridge"))
setfenv(chunk, env)
chunk()
local widget = env.widget

-- The catalog needs the unit definitions of a game; a ready line stands in for it.
local function replace(func, name, value, seen)
  seen = seen or {}
  if seen[func] then return false end
  seen[func] = true
  for i = 1, 60 do
    local key, found = debug.getupvalue(func, i)
    if not key then break end
    if key == name then debug.setupvalue(func, i, value) return true end
    if type(found) == "function" and replace(found, name, value, seen) then return true end
  end
  return false
end
assert(replace(widget.Update, "catalogCache", '{"msg":"catalog"}'), "bridge without catalogCache")
-- Sampling and snapshots need a running game and are not read here.
for _, name in ipairs({ "sampleSensors", "sampleSight", "sendSnapshot" }) do
  assert(replace(widget.Update, name, function() return 0 end), "bridge without " .. name)
end

local checks = 0
local function check(ok, text)
  checks = checks + 1
  if not ok then error("WIRING FAIL: " .. text .. " | " .. table.concat(errors, "; "), 0) end
end
-- One update of the widget; returns the lines of the message type sent by it.
local function update(kind)
  sent = ""
  widget:Update(10)
  local lines = {}
  for line in sent:gmatch("[^\n]+") do
    if line:find('"msg":"' .. kind .. '"', 1, true) then lines[#lines + 1] = line end
  end
  return lines
end
local function has(text, part) return text:find(part, 1, true) ~= nil end
local function point(label) return widget:MapDrawCmd(1, "point", 10, 20, 30, label) end

-- The first update connects and queues the greeting, the next one sends it.
local function greeting()
  widget:Update(10)
  return update("hello")
end

-- hello carries the changed mod options.
local hello = greeting()
check(#hello == 1, "connected and greeted once: " .. #hello)
check(has(hello[1], '"modoptions":{"changed":[{"name":"Flag","value":"1","desc":"what it does"}]}'),
  "hello.modoptions: " .. hello[1])

-- A point of the engine call-in arrives once in events.points; the call-in consumes nothing.
check(type(widget.MapDrawCmd) == "function", "the widget has no call-in MapDrawCmd")
check(point("first") == nil, "MapDrawCmd returns nothing")
local events = update("events")
check(#events == 1 and has(events[1], '"points":[{') and has(events[1], '"label":"first"'),
  "events.points: " .. tostring(events[1]))
check(#update("events") == 0, "a point is sent once")

-- A point which was not sent yet does not reach the next session.
point("stale")
broken = true
sent = ""
widget:Update(0)
check(not has(sent, "stale"), "closed before the point was sent: " .. sent)
broken = false
options = {}
hello = greeting()
check(#hello == 1 and not has(hello[1], "modoptions"), "new greeting without changed options: " .. tostring(hello[1]))
check(not has(sent, "stale"), "no point of the old session with the greeting: " .. sent)
local events_again = update("events")
check(#events_again == 0, "no point of the old session: " .. tostring(events_again[1]))
point("second")
events = update("events")
check(#events == 1 and has(events[1], '"label":"second"') and not has(events[1], "stale"),
  "the new session reports its points: " .. tostring(events[1]))

check(#errors == 0, "the bridge reports no error")
print("WIRING OK: " .. checks .. " checks")
