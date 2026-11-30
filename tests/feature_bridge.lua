-- The Features block of the bridge (path in arg[1]) with a stubbed engine (tests/test_reclaim.py): which
-- features are reported, their metal and energy, visibility and the size of a report.
local file = assert(io.open(arg[1], "rb"))
local source = file:read("*a")
file:close()

local function cut(from, to)
  local a = assert(source:find(from, 1, true), from)
  local _, b = source:find(to, a, true)
  assert(b, to)
  return source:sub(a, b)
end

local W = { features = {}, order = {}, spectator = false, los = {}, asked = {} }
FeatureDefs = {
  { modelname = "objects3d/Mbot_D.s3o", metal = 120, energy = 0, xsize = 4, zsize = 4 },
  { modelname = "objects3d/pinetree.s3o", metal = 0, energy = 40 },
  { modelname = "objects3d/rock2.s3o", metal = 30, energy = 0 },
  { modelname = "objects3d/ad0_bush.s3o", metal = 0, energy = 0 },
  { modelname = "objects3d/geovent.s3o", metal = 5, energy = 0, geoThermal = true },
  { modelname = "objects3d/debris2x2a.s3o", metal = 0, energy = 0 },
}

local preamble = [[
local W = ...
local function jsonStr(s) return '"' .. s .. '"' end
local function jsonNum(n) return tostring(n) end
local function jsonBool(b) return tostring(b) end
local function jsonList(l) return "[" .. table.concat(l, ",") .. "]" end
local function jsonObj(l) return "{" .. table.concat(l, ",") .. "}" end
local function field(key, value) return '"' .. key .. '":' .. value end
local function isFinite(v) return type(v) == "number" and v == v and v > -1e30 and v < 1e30 end
local Spring = {
  GetSpectatingState = function() return W.spectator, W.spectator end,
  GetMyAllyTeamID = function() return 0 end,
  GetGaiaTeamID = function() return 9 end,
  GetTeamInfo = function() return 9, -1, false, false, "", 2 end,
  GetFeatureAllyTeam = function(id) return W.features[id].ally or 2 end,
  GetFeaturePosition = function(id) return id, 0, id end,
  IsPosInLos = function(x) return W.los[x] == true end,
  GetAllFeatures = function() return W.order end,
  GetFeatureDefID = function(id) return W.features[id] and W.features[id].def end,
  GetFeatureDirection = function() return 0, 0, 1 end,
  GetFeatureResources = function(id)
    W.asked[id] = true
    local f = W.features[id]
    return f.metal, 0, f.energy, 0, 1
  end,
}
]]

local chunk = preamble .. cut("local Features = {", "Features.reset()\n\n") .. "Features.reset()\n"
  .. cut("function Features.drawable", "\nlocal function sendSnapshot()"):gsub("local function sendSnapshot%(%)$", "")
  .. "\nreturn Features\n"
local Features = assert(loadstring(chunk, "features"))(W)

local checks = 0
local function check(ok, text)
  checks = checks + 1
  if not ok then
    io.stderr:write("FEATURES FAIL: " .. text .. "\n")
    os.exit(1)
  end
end

local function put(id, def, metal, energy, ally)
  if not W.features[id] then W.order[#W.order + 1] = id end
  W.features[id] = { def = def, metal = metal, energy = energy, ally = ally }
end
local function take() return Features.take(1) end
local function count(text, pattern)
  local n = 0
  for _ in text:gmatch(pattern) do n = n + 1 end
  return n
end
local function section(text, key)
  return text:match('"' .. key .. '":(%b[])') or "[]"
end

put(1, 1, 120, 0)
put(2, 2, 0, 40.456)
put(3, 3, 30, 0)
put(4, 4, 0, 0)
put(5, 5, 5, 0)
put(6, 6, 0, 0)
local first = take()
check(count(section(first, "add"), '%[%d+,"') == 4, "wreck, debris, tree and rock, no bush, no vent: " .. first)
check(section(first, "res") == "[[1,120.00,0.00],[2,0.00,40.46],[3,30.00,0.00]]", "resources: " .. first)
check(take() == nil, "nothing changed")
check(not W.asked[4] and not W.asked[5], "features that are not reported are not asked")

W.features[1].metal = 119.999
check(take() == nil, "a change below two decimals is not sent")
W.features[1].metal = 80.5
local second = take()
check(section(second, "add") == "[]" and section(second, "res") == "[[1,80.50,0.00]]", "reclaimed: " .. second)
W.features[1].metal = 0
check(section(take(), "res") == "[[1,0.00,0.00]]", "emptied")
check(take() == nil, "stays quiet")

-- A reused id starts without the old value.
put(3, 6, 0, 0)
local third = take()
check(count(section(third, "add"), '%[%d+,"') == 1 and section(third, "res") == "[]", "replaced: " .. third)
check(Features.count[false] == 3 and Features.count[true] == 1, "counted per kind")
W.order, W.features = {}, {}
local gone = take()
check(count(section(gone, "remove"), "%d+") == 4 and Features.count[false] == 0 and Features.count[true] == 0,
  "all removed: " .. gone)

-- A spectator gets what the own alliance sees; resources of hidden features are never read.
Features.reset()
W.spectator, W.asked, W.los = true, {}, { [11] = true }
put(10, 1, 7, 0, 1)
put(11, 1, 8, 0, 1)
put(12, 3, 9, 0, 2)
local seen = take()
check(section(seen, "res") == "[[11,8.00,0.00],[12,9.00,0.00]]" and not seen:find("[10,", 1, true), "sight: " .. seen)
check(not W.asked[10], "hidden resources not read")

-- Size of one report and the limit per kind.
Features.reset()
W.spectator, W.order, W.features = false, {}, {}
for i = 1, 4300 do put(i, 3, 30, 0) end
for i = 10001, 10300 do put(i, 1, 120, 0) end
local big = take()
check(count(section(big, "add"), '%[%d+,"') == 400, "200 new per kind")
check(count(section(big, "add"), '"mbot_d"') == 200, "wrecks are not displaced by rocks")
check(#big < 40000, "message size: " .. #big)
local largest = #big
for _ = 1, 40 do
  local m = take()
  if m then largest = math.max(largest, #m) end
end
check(Features.count[true] == 4000 and Features.count[false] == 300,
  "limits: " .. Features.count[true] .. " " .. Features.count[false])
check(take() == nil, "settled at the limit")
for _, f in pairs(W.features) do f.metal = f.metal - 1 end
local changes = take()
check(count(section(changes, "res"), "%[%d+,") == 200, "200 changed rows per report")
local reports = 1
while take() do reports = reports + 1 end
check(reports == 22, "the rest follows: " .. reports)

local start = os.clock()
for _ = 1, 20 do take() end
print(string.format("FEATURES OK: %d checks, largest report %d bytes, scan of %d features %.2f ms",
  checks, largest, #W.order, (os.clock() - start) * 50))
