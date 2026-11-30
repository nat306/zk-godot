-- The build helpers of the whole bridge (path in arg[1]) with a stubbed engine (tests/test_build_helpers.py):
-- the bridge is loaded as a widget, commands arrive as protocol lines at its line handler (handleCommand), the
-- engine calls its widget call-ins.
local file = assert(io.open(arg[1], "rb"))
local source = file:read("*a")
file:close()

-- Engine world: me leads team 0; unit 1 is a constructor, unit 50 the construction which appears later.
local orders, inserts, errors = {}, {}, {}
local current, health = {}, {}
local groundHeight, buildTest = 100, 2
local positions = { [1] = { 900, 1900 }, [50] = { 1000, 2000 } }

local function constants(values)
  local n = 0
  return setmetatable(values, { __index = function(t, k) n = n + 1 rawset(t, k, 1000 + n) return 1000 + n end })
end
local CMD = constants({ REMOVE = 2, INSERT = 1, OPT_META = 4, OPT_INTERNAL = 8, OPT_RIGHT = 16, OPT_SHIFT = 32,
  OPT_CTRL = 64, OPT_ALT = 128 })
local factory = { id = 9, name = "factorycloak", xsize = 6, zsize = 10, customParams = {}, maxWaterDepth = 20 }
local builder = { id = 3, name = "cloakcon", buildOptions = { 9 }, customParams = {} }

local spring = {
  GetGameFrame = function() return 10 end,
  GetMyTeamID = function() return 0 end,
  GetMyAllyTeamID = function() return 0 end,
  GetMyPlayerID = function() return 0 end,
  GetSpectatingState = function() return false end,
  IsGameOver = function() return false end,
  GetPlayerInfo = function() return "me", true, false, 0, 0 end,
  GetUnitTeam = function() return 0 end,
  GetUnitIsDead = function() return false end,
  GetUnitDefID = function() return 3 end,
  GetUnitPosition = function(id) local p = positions[id] if p then return p[1], 0, p[2] end end,
  GetUnitHealth = function(id) return health[id] end,
  GetTeamUnits = function() return { 1 } end,
  GetUnitCurrentCommand = function(id) local c = current[id] if c then return c[1], 0, c[2], c[3], 0, c[4] end end,
  GiveOrderToUnit = function(id, cmd, params, options)
    orders[#orders + 1] = { id, cmd, params, options }
    return true
  end,
  GetGroundHeight = function() return groundHeight end,
  TestBuildOrder = function() return buildTest end,
  Pos2BuildPos = function(_, x, y, z) return x, y, z end,
  GetSelectedUnits = function() return {} end,
  SelectUnitArray = function() end,
  Echo = function(text) if tostring(text):find("rror") then errors[#errors + 1] = tostring(text) end end,
}
local wg = { Terraform_GetNextTag = function() return 7 end,
  CommandInsert = function(cmd, params, options, seq) inserts[#inserts + 1] = { cmd, params, options, seq } end }

local env
env = {
  widget = {}, widgetHandler = {}, WG = wg, CMD = CMD, CMDTYPE = constants({}),
  Spring = setmetatable(spring, { __index = function() return function() end end }),
  UnitDefs = { [3] = builder, [9] = factory }, UnitDefNames = { factorycloak = factory },
  Game = { mapSizeX = 8192, mapSizeZ = 8192, maxUnits = 32000, gameSpeed = 30 },
}
setmetatable(env, { __index = function(_, key)
  local value = _G[key]
  if value ~= nil then return value end
  -- Engine tables which the build path never reads (gl, VFS, Script, WeaponDefs, ...).
  local any = {}
  setmetatable(any, { __index = function() return any end, __call = function() return any end })
  return any
end })
local chunk = assert(loadstring(source, "bridge"))
setfenv(chunk, env)
chunk()
local widget = env.widget

-- The upvalue `name` of a function or of the functions it reaches: its holder and index.
local function upvalue(func, name, seen)
  seen = seen or {}
  if seen[func] then return nil end
  seen[func] = true
  for i = 1, 60 do
    local key, value = debug.getupvalue(func, i)
    if not key then break end
    if key == name then return func, i, value end
    if type(value) == "function" then
      local holder, at, found = upvalue(value, name, seen)
      if holder then return holder, at, found end
    end
  end
end
local function need(func, name)
  local holder, at, value = upvalue(func, name)
  assert(holder, "bridge function without upvalue " .. name)
  return value, holder, at
end

local handleLine = need(widget.Update, "handleLine")
local queueLine = need(handleLine, "queueLine")
local _, holder, at = need(queueLine, "connected")
debug.setupvalue(holder, at, true)
local _, outHolder, outAt = need(queueLine, "outbuf")

local checks = 0
local function check(ok, text)
  checks = checks + 1
  if not ok then error("BUILD FAIL: " .. text .. " | " .. table.concat(errors, "; "), 0) end
end

local sequence = 0
-- One build command of unit 1 at 1000, 2000; returns the answer line of the bridge.
local function build(extra)
  sequence = sequence + 1
  orders, inserts = {}, {}
  debug.setupvalue(outHolder, outAt, "")
  handleLine('{"protocol_version":' .. need(handleLine, "PROTOCOL_VERSION") .. ',"msg":"command","type":"build",'
    .. '"id":"c' .. sequence .. '","seq":' .. sequence .. ',"units":[1],"def":"factorycloak",'
    .. '"target":[1000,100,2000]' .. (extra or "") .. "}")
  return select(2, debug.getupvalue(outHolder, outAt))
end
local function has(text, part) return text:find(part, 1, true) ~= nil end
local function accepted(answer, via) return has(answer, '"accepted"') and has(answer, '"' .. via .. '"') end

-- Build height: refused values give bad_param and no order.
for _, value in ipairs({ "10001", "-10001", '"40"', "true", "[40]" }) do
  local answer = build(',"height":' .. value)
  check(has(answer, '"bad_param"') and has(answer, "height") and #orders == 0 and #inserts == 0,
    "height " .. value .. " refused: " .. answer)
end
for _, value in ipairs({ "10000", "-10000" }) do
  local answer = build(',"height":' .. value)
  check(accepted(answer, "widget"), "height " .. value .. " accepted: " .. answer)
end

-- Height 0 on buildable ground and no height: the plain build order.
for _, extra in ipairs({ "", ',"height":0' }) do
  local answer = build(extra)
  check(accepted(answer, "engine") and #orders == 1 and orders[1][2] == -9 and #inserts == 0,
    "plain build" .. extra .. ": " .. answer)
end

-- A chosen height: terraform order to the game rules, level and building inserted.
local answer = build(',"height":40')
check(accepted(answer, "widget") and #orders == 1 and orders[1][2] == 39801 and orders[1][3][7] == 140,
  "terraform order: " .. answer)
check(#inserts == 2 and inserts[1][1] == 39736 and inserts[2][1] == -9, "level and building inserted")
local insert = wg.CommandInsert
wg.CommandInsert = nil
answer = build(',"height":40')
check(has(answer, '"order_rejected"') and #orders == 0, "without the game widgets: " .. answer)
wg.CommandInsert = insert

-- Building starter: the call-ins after an accepted build with start_only.
current[1] = { -9, 11, 1000, 2000 }
local function appears()
  widget:UnitCreated(50, 9, 0)
  health[50] = 3
  orders = {}
  widget:GameFrame(11)
  check(#orders == 0, "health 3 is not enough")
  health[50] = 4
  widget:GameFrame(13)
end
local function removed() return #orders == 1 and orders[1][1] == 1 and orders[1][2] == CMD.REMOVE and orders[1][3][1] == 11 end

check(accepted(build(), "engine"), "build without the key")
appears()
check(#orders == 0, "without start_only the order stays")

check(accepted(build(',"start_only":true'), "engine"), "build with the key")
appears()
check(removed(), "start_only: CMD.REMOVE after UnitCreated and GameFrame, got " .. #orders .. " orders")

-- A finished and a destroyed unit drop the spot where the construction appeared.
for _, callin in ipairs({ "UnitFinished", "UnitDestroyed" }) do
  check(accepted(build(), "engine"), "forget the spot")
  check(accepted(build(',"start_only":true'), "engine"), "build before " .. callin)
  widget:UnitCreated(50, 9, 0)
  widget:GameFrame(15)
  widget[callin](widget, 60, 9, 0)
  appears()
  check(#orders == 0, callin .. " drops the started spot")
end

check(#errors == 0, "the bridge reports no error")
print("BUILD OK: " .. checks .. " checks")
