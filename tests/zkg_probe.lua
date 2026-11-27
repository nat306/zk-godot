function widget:GetInfo()
  return { name = "ZKG Probe", desc = "Nur fuer tests/couple_run.py widgets: Cheats, Testeinheiten, Befehlsstand",
    layer = 0, enabled = true, handler = true }
end

-- Schaltet Cheats ein und schreibt ZKGP-Zeilen ins infolog. Nie in einer Spielinstallation verwenden.
local RAIDERS = 300
local com, spawned
local last = {}
local notify, selection = 0, 0
local updates, draws, paused, sinceFlag = 0, 0, false, 0

local function myCommander()
  for _, id in ipairs(Spring.GetTeamUnits(Spring.GetMyTeamID())) do
    if UnitDefs[Spring.GetUnitDefID(id)].name:match("^dyn") then return id end
  end
end

local function spawn()
  local x, _, z = Spring.GetUnitPosition(com)
  local sx = x < Game.mapSizeX / 2 and 1 or -1
  local sz = z < Game.mapSizeZ / 2 and 1 or -1
  local function give(amount, name, team, gx, gz)
    Spring.SendCommands(string.format("give %d %s %d @%d,%d,%d", amount, name, team, gx,
      Spring.GetGroundHeight(gx, gz), gz))
  end
  give(1, "energyfusion", 1, x + 420 * sx, z)
  give(RAIDERS, "cloakraid", Spring.GetMyTeamID(), x, z + 900 * sz)
  give(1, "factoryshield", Spring.GetMyTeamID(), x + 700 * sx, z + 300 * sz)
end

local function commandOf(id)
  local cmd, _, _, p1, _, p3 = Spring.GetUnitCurrentCommand(id)
  return cmd, p1, p3
end

-- Fehlerfall fuer die Bridge (B3): solange zkg_fehler.flag liegt, scheitert widgetHandler:CommandNotify.
-- Mit zkg_fehler_spaet.flag gelingt der erste Aufruf noch, ab dem zweiten scheitert er (Teilausgabe).
function widget:Initialize()
  local real = widgetHandler.CommandNotify
  local late = 0
  widgetHandler.CommandNotify = function(...)
    if VFS.FileExists("zkg_fehler.flag", VFS.RAW) then error("ZKG Testfehler") end
    if VFS.FileExists("zkg_fehler_spaet.flag", VFS.RAW) then
      late = late + 1
      if late > 1 then error("ZKG Testfehler") end
    else
      late = 0
    end
    return real(...)
  end
end

local lastSel

function widget:GameFrame(frame)
  if frame % 15 ~= 0 then return end
  local ids = Spring.GetSelectedUnits()
  table.sort(ids)
  local sel = table.concat(ids, " ")
  if sel ~= lastSel then
    lastSel = sel
    Spring.Echo("ZKGP sel " .. sel)
  end
  if not com then
    com = frame >= 90 and myCommander() or nil
    if com then Spring.SendCommands("cheat 1") end
    return
  end
  if not spawned then
    spawned = true
    spawn()
    return
  end
  if Spring.ValidUnitID(com) then
    local cmd, p1 = commandOf(com)
    -- target_type 2 = Einheit (unit_target_on_the_move.lua); ohne Ziel fehlt der Wert oder ist 0.
    local ttype = Spring.GetUnitRulesParam(com, "target_type") or 0
    local tid = ttype == 2 and Spring.GetUnitRulesParam(com, "target_id") or "none"
    local line = string.format("cmd=%d p1=%d ttype=%d tid=%s", cmd or 0, p1 or -1, ttype, tostring(tid))
    if line ~= last[com] then
      last[com] = line
      Spring.Echo("ZKGP com " .. line)
    end
  end
  local batch = {}
  for _, id in ipairs(Spring.GetTeamUnits(Spring.GetMyTeamID())) do
    if id ~= com then
      local cmd, x, z = commandOf(id)
      if cmd and z then
        local entry = string.format("%d:%d:%.0f:%.0f", id, cmd, x, z)
        if entry ~= last[id] then
          last[id] = entry
          batch[#batch + 1] = entry
          if #batch == 20 then
            Spring.Echo("ZKGP u " .. table.concat(batch, " "))
            batch = {}
          end
        end
      end
    end
  end
  if #batch > 0 then Spring.Echo("ZKGP u " .. table.concat(batch, " ")) end
  local vx, vy = Spring.GetViewGeometry()
  Spring.Echo(string.format("ZKGP count notify=%d selection=%d updates=%d draws=%d view=%dx%d",
    notify, selection, updates, draws, vx, vy))
end

-- Pause nur ueber Update: GameFrame laeuft waehrend der Pause nicht.
function widget:Update(dt)
  updates = updates + 1
  sinceFlag = sinceFlag + dt
  if sinceFlag < 0.2 then return end
  sinceFlag = 0
  local want = VFS.FileExists("zkg_pause.flag", VFS.RAW)
  if want ~= paused then
    paused = want
    Spring.SendCommands(want and "pause 1" or "pause 0")
  end
end

function widget:DrawScreen()
  draws = draws + 1
end

function widget:CommandNotify()
  notify = notify + 1
  return false
end

function widget:SelectionChanged()
  selection = selection + 1
end
