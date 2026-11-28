function widget:GetInfo()
  return { name = "ZKG SelfD Probe", desc = "Only for tests/couple_run.py selfd: cheats, test units, self destruct",
    layer = 0, enabled = true }
end

-- Spawns three raiders and writes ZKGSD lines for tests/selfd_check.py: "idle" gets Stop without a countdown,
-- "stopped" gets self destruct and then Stop, "control" gets self destruct only. With zkg_scene.lua returning
-- { without_widget = true } the Zero-K widget "Stop Self-D" is switched off first. Never use in a game installation.
local scene = VFS.Include("zkg_scene.lua", nil, VFS.RAW)
local NAMES = { "idle", "stopped", "control" }
local ids, cheated, spawned, start = {}, false, false, nil

local function say(text)
  Spring.Echo("ZKGSD " .. text)
end

local function report(moment)
  for _, name in ipairs(NAMES) do
    local id = ids[name]
    local alive = Spring.ValidUnitID(id) and not Spring.GetUnitIsDead(id)
    local value = "gone"
    if alive then value = tostring((Spring.GetUnitSelfDTime(id))) end
    say(string.format("%s unit=%s alive=%s selfd=%s", moment, name, tostring(alive), value))
  end
end

local function findUnits()
  local found = {}
  for _, id in ipairs(Spring.GetTeamUnits(Spring.GetMyTeamID())) do
    if UnitDefs[Spring.GetUnitDefID(id)].name == "shieldraid" then
      local x = Spring.GetUnitPosition(id)
      found[#found + 1] = { x, id }
    end
  end
  if #found ~= #NAMES then return false end
  table.sort(found, function(a, b) return a[1] < b[1] end)
  for i, name in ipairs(NAMES) do ids[name] = found[i][2] end
  return true
end

function widget:GameFrame(frame)
  if frame < 30 then return end
  if not cheated then
    cheated = true
    Spring.SendCommands("cheat 1")
    if scene.without_widget then Spring.SendCommands("luaui disablewidget Stop Self-D") end
  elseif not spawned then
    if not Spring.IsCheatingEnabled() then return end
    spawned = true
    for i = 1, #NAMES do
      local x, z = 1000 + 300 * i, 1000
      Spring.SendCommands(string.format("give 1 shieldraid %d @%d,%d,%d", Spring.GetMyTeamID(), x,
        Spring.GetGroundHeight(x, z), z))
    end
  elseif not start then
    if findUnits() then start = frame + 30 end
  else
    local t = frame - start
    if t == 0 then
      report("before")
      Spring.GiveOrderToUnit(ids.idle, CMD.STOP, {}, 0)
    elseif t == 30 then
      report("idle_stop")
      Spring.GiveOrderToUnit(ids.stopped, CMD.SELFD, {}, 0)
      Spring.GiveOrderToUnit(ids.control, CMD.SELFD, {}, 0)
    elseif t == 60 then
      report("counting")
      Spring.GiveOrderToUnit(ids.stopped, CMD.STOP, {}, 0)
    elseif t == 90 then
      report("after_stop")
    elseif t == 450 then
      report("end")
      say("done")
    end
  end
end
