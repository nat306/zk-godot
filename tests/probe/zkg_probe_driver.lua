function widget:GetInfo()
  return { name = "ZKG Probe Driver", desc = "ZKG-71: erzeugt Menue-Aktivitaet in festen Phasen (aendert Auswahl und Befehle)",
    layer = 1999, enabled = true }
end

-- Nur fuer tests/probe/run.py. Waehlt Einheiten, gibt Baubefehle, bewegt die Maus und beendet die Engine.
local PHASES = { { "leerlauf", 25 }, { "auswahl", 25 }, { "bau", 40 }, { "wechsel", 30 }, { "maus", 30 },
  { "minimiert", 75 }, { "wieder", 30 } }
if VFS.FileExists("zkg_kick.flag", VFS.RAW) then PHASES[#PHASES + 1] = { "kick", 30 } end

local timer = Spring.GetTimer
local began, index, phaseStart, action, step, shot = nil, 0, 0, 0, 0, false

local function commander()
  for _, id in ipairs(Spring.GetTeamUnits(Spring.GetMyTeamID())) do
    local ud = UnitDefs[Spring.GetUnitDefID(id)]
    if ud.isBuilder and not ud.isFactory then return id end
  end
end

local function build(id)
  local x, _, z = Spring.GetUnitPosition(id)
  local names, queued = { "energywind", "staticmex", "energysolar", "factorycloak", "turretlaser", "staticradar" }, 0
  Spring.GiveOrderToUnit(id, CMD.STOP, {}, 0)
  for i, name in ipairs(names) do
    local def = UnitDefNames[name].id
    for r = 100, 600, 50 do
      local a = i * 1.05 + r * 0.01
      local bx, by, bz = Spring.Pos2BuildPos(def, x + r * math.cos(a), 0, z + r * math.sin(a))
      if Spring.TestBuildOrder(def, bx, by, bz, 0) > 0 then
        Spring.GiveOrderToUnit(id, -def, { bx, by, bz, 0 }, CMD.OPT_SHIFT)
        queued = queued + 1
        break
      end
    end
  end
  Spring.Echo("ZKGPROBE Bauauftraege " .. queued)
end

local function enter(name)
  local id = commander()
  Spring.Echo("ZKGPROBE PHASE " .. name .. " frame=" .. Spring.GetGameFrame() .. " commander=" .. tostring(id))
  WG.zkgPhase = name
  if not id then return end
  if name == "leerlauf" then
    Spring.SelectUnitArray({})
  elseif name == "auswahl" or name == "maus" or name == "wieder" then
    Spring.SelectUnitArray({ id })
  elseif name == "bau" or name == "minimiert" or name == "kick" then
    Spring.SelectUnitArray({ id })
    build(id)
  end
end

function widget:Update()
  if Spring.GetGameFrame() < 90 then return end
  began = began or timer()
  local now = Spring.DiffTimers(timer(), began)
  if index == 0 or now - phaseStart >= PHASES[index][2] then
    index = index + 1
    if not PHASES[index] then
      Spring.Echo("ZKGPROBE ENDE")
      Spring.SendCommands("quitforce")
      widgetHandler:RemoveWidget(self)
      return
    end
    phaseStart, action = now, 0
    enter(PHASES[index][1])
  end
  local name, t = PHASES[index][1], now - phaseStart
  if name == "bau" and t > 20 and not shot then
    shot = true
    Spring.SendCommands("screenshot png")
  end
  -- Auswahlwechsel jede Sekunde
  if (name == "wechsel" or name == "minimiert" or name == "kick") and t - action >= 1 then
    action, step = t, step + 1
    local id = commander()
    if id then Spring.SelectUnitArray(step % 2 == 0 and { id } or {}) end
  end
  if name == "maus" and t - action >= 0.5 then
    action, step = t, step + 1
    local vsx, vsy = Spring.GetViewGeometry()
    if step % 4 == 0 then
      Spring.WarpMouse(vsx / 2, vsy / 2)
    else
      Spring.WarpMouse(20 + (step * 47) % 420, 20 + (step * 23) % 170)
    end
  end
  if name == "kick" and WG.Chili then
    local ok, err = pcall(WG.Chili.TaskHandler.Update)
    if not ok and not self.kickError then
      self.kickError = true
      Spring.Echo("ZKGPROBE kick Fehler: " .. tostring(err))
    end
  end
end
