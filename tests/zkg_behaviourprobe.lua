function widget:GetInfo()
  return { name = "ZKG Behaviour Probe", desc = "Only for tests/couple_run.py behaviour: cheats, test units, engine state",
    layer = 0, enabled = true }
end

-- Turns cheats on, spawns the scene of tests/behaviour_check.py and writes the ground height of its marks and
-- the engine state of the own test units as ZKGB lines into the infolog. Never use in a game installation.
local scene = VFS.Include("zkg_scene.lua", nil, VFS.RAW)
local cheated, spawnedOwn, spawnedTargets = false, false, false

local function commanderThere()
  for _, id in ipairs(Spring.GetTeamUnits(Spring.GetMyTeamID())) do
    if UnitDefs[Spring.GetUnitDefID(id)].name:match("^dyn") then return true end
  end
  return false
end

local function spawn(list, team)
  for _, u in ipairs(list) do
    local name, x, z = u[1], u[2], u[3]
    local y = Spring.GetGroundHeight(x, z)
    Spring.SendCommands(string.format("give 1 %s %d @%d,%d,%d", name, team, x, y, z))
    Spring.Echo(string.format("ZKGB spawn %s team=%d x=%d z=%d ground=%.0f", name, team, x, z, y))
  end
end

function widget:GameFrame(frame)
  if frame % 15 ~= 0 then return end
  if not cheated then
    if frame >= 90 and commanderThere() then
      cheated = true
      Spring.SendCommands("cheat 1")
    end
    return
  end
  if not spawnedOwn then
    spawnedOwn = true
    spawn(scene.own, Spring.GetMyTeamID())
    for _, m in ipairs(scene.marks) do
      Spring.Echo(string.format("ZKGB ground x=%d z=%d y=%.0f", m[1], m[2], Spring.GetGroundHeight(m[1], m[2])))
    end
    return
  end
  if not spawnedTargets and VFS.FileExists("zkg_targets.flag", VFS.RAW) then
    spawnedTargets = true
    spawn(scene.targets, 1)
  end
  for _, id in ipairs(Spring.GetTeamUnits(Spring.GetMyTeamID())) do
    local name = UnitDefs[Spring.GetUnitDefID(id)].name
    if not name:match("^dyn") then
      local x, y, z = Spring.GetUnitPosition(id)
      local s = Spring.GetUnitStates(id) or {}
      Spring.Echo(string.format(
        "ZKGB s frame=%d id=%d def=%s x=%.0f z=%.0f alt=%.0f cloaked=%s active=%s firestate=%s movestate=%s repeat=%s jumping=%s reload=%s",
        frame, id, name, x, z, y - Spring.GetGroundHeight(x, z), tostring(Spring.GetUnitIsCloaked(id)),
        tostring(s.active), tostring(s.firestate), tostring(s.movestate), tostring(s["repeat"]),
        tostring(Spring.GetUnitRulesParam(id, "is_jumping") or 0),
        tostring((Spring.GetUnitRulesParam(id, "jumpReload"))))) -- no value if unset
    end
  end
end
