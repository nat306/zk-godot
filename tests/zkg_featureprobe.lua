function widget:GetInfo()
  return { name = "ZKG Feature Probe", desc = "Only for tests/couple_run.py features: wrecks appear and go away",
    layer = 0, enabled = true }
end

-- Spawns own raiders next to the commander, lets them self-destruct, then the commander reclaims one of the
-- remains. Then it places remains of the enemy (near), of the own team and of Gaia (both far) and turns the player
-- into a spectator with full view. Writes "ZKGF" lines into the infolog. Never use in a game installation.
local commander, raiders, target, stage, since = nil, {}, nil, 1, 0
local placed = 0
-- name, owner, distance from the commander: "near" is in its sight, "far" is across the map
-- "own_far" stands for every remain that is not Gaia's and out of sight (a far remain of team 1 did not last).
local SPOTS = { { "enemy_near", 1, "near" }, { "own_far", 0, "far" }, { "gaia_far", "gaia", "far" } }

local function place(spot, index)
  local x, _, z = Spring.GetUnitPosition(commander)
  local px, pz = x, z + 150
  if spot[3] == "far" then
    -- a corner without a start position: units at the enemy start would crush the remain
    px, pz = Game.mapSizeX - x, z + (z > Game.mapSizeZ / 2 and -200 or 200) * (index - 2)
  end
  local team = spot[2] == "gaia" and Spring.GetGaiaTeamID() or spot[2]
  Spring.SendCommands(string.format("give 1 shieldraid_dead %d @%d,%d,%d", team, px,
    Spring.GetGroundHeight(px, pz), pz))
end

-- What the engine lists for this widget, with the facts the visibility rule needs.
local function sightReport()
  local spectator, fullView = Spring.GetSpectatingState()
  Spring.Echo(string.format("ZKGF spec spectator=%s fullview=%s", tostring(spectator), tostring(fullView)))
  local gaia = select(6, Spring.GetTeamInfo(Spring.GetGaiaTeamID(), false))
  for _, id in ipairs(Spring.GetAllFeatures()) do
    local fd = FeatureDefs[Spring.GetFeatureDefID(id)]
    local x, y, z = Spring.GetFeaturePosition(id)
    Spring.Echo(string.format("ZKGF spec feature id=%d model=%s gaia=%s los=%s", id,
      tostring((fd.modelname or ""):lower():match("([^/\\]+)$")), tostring(Spring.GetFeatureAllyTeam(id) == gaia),
      tostring(Spring.IsPosInLos(x, y, z, Spring.GetMyAllyTeamID()) == true)))
  end
end

local function mine(name)
  local out = {}
  for _, id in ipairs(Spring.GetTeamUnits(Spring.GetMyTeamID())) do
    local ud = UnitDefs[Spring.GetUnitDefID(id)]
    if ud and ud.name:find(name, 1, true) then out[#out + 1] = id end
  end
  return out
end

local function features()
  local out = {}
  for _, id in ipairs(Spring.GetAllFeatures()) do
    local fd = FeatureDefs[Spring.GetFeatureDefID(id)]
    out[#out + 1] = { id = id, model = tostring((fd.modelname or ""):lower():match("([^/\\]+)$")),
      reclaimable = fd.reclaimable }
  end
  return out
end

local function report(tag)
  local list = features()
  Spring.Echo(string.format("ZKGF %s count=%d", tag, #list))
  for _, f in ipairs(list) do Spring.Echo(string.format("ZKGF %s feature id=%d model=%s", tag, f.id, f.model)) end
end

function widget:GameFrame(frame)
  if frame < 30 then return end
  if stage == 1 then
    Spring.SendCommands("cheat 1")
    stage, since = 2, frame
  elseif stage == 2 then
    if Spring.IsCheatingEnabled() then
      commander = mine("dyn")[1]
      if not commander then return end
      local x, _, z = Spring.GetUnitPosition(commander)
      local side = x > Game.mapSizeX / 2 and -1 or 1
      report("start")
      Spring.SendCommands(string.format("give 4 shieldraid %d @%d,%d,%d", Spring.GetMyTeamID(), x + 220 * side,
        Spring.GetGroundHeight(x + 220 * side, z), z))
      stage, since = 3, frame
    elseif frame - since > 900 then
      Spring.Echo("ZKGF untestable: no cheat mode")
      stage = 9
    end
  elseif stage == 3 and frame - since > 90 then
    raiders = mine("shieldraid")
    Spring.Echo("ZKGF raiders=" .. #raiders)
    for _, id in ipairs(raiders) do Spring.GiveOrderToUnit(id, CMD.SELFD, {}, 0) end
    stage, since = 4, frame
  elseif stage == 4 and frame - since > 450 then
    report("destroyed")
    local x, _, z = Spring.GetUnitPosition(commander)
    local best
    for _, f in ipairs(features()) do
      local fx, _, fz = Spring.GetFeaturePosition(f.id)
      local d = (fx - x) ^ 2 + (fz - z) ^ 2
      if f.reclaimable and (f.model:find("dead") or f.model:find("debris") or f.model:find("_d."))
          and (not best or d < best) then
        best, target = d, f.id
      end
    end
    if not target then
      Spring.Echo("ZKGF untestable: nothing to reclaim")
      stage = 9
      return
    end
    Spring.Echo("ZKGF target id=" .. target)
    Spring.GiveOrderToUnit(commander, CMD.RECLAIM, { target + Game.maxUnits }, 0)
    stage, since = 5, frame
  elseif stage == 5 and (not Spring.ValidFeatureID(target) and frame % 30 == 0 or frame - since > 1800) then
    stage, since = 6, frame
  elseif stage == 6 and frame - since > 60 then
    report("end")
    Spring.Echo(string.format("ZKGF end target=%d gone=%s", target, tostring((not Spring.ValidFeatureID(target)))))
    stage, since = 7, frame
  elseif stage == 7 and frame - since > 45 then
    if placed < #SPOTS then
      placed, since = placed + 1, frame
      place(SPOTS[placed], placed)
    else
      Spring.SendCommands("spectator")
      stage, since = 8, frame
    end
  elseif stage == 8 and frame - since > 90 then
    local spectator, fullView = Spring.GetSpectatingState()
    if spectator and fullView then
      sightReport()
      stage, since = 10, frame
    elseif frame - since > 900 then
      Spring.Echo("ZKGF untestable: no spectator with full view")
      stage = 9
    end
  elseif stage == 10 and frame - since > 120 then
    Spring.Echo("ZKGF done")
    stage = 9
  end
end
