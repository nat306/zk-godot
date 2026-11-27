function widget:GetInfo()
  return { name = "ZKG Sichtprobe", desc = "Nur fuer tests/couple_run.py sight: Cheats, Sensoren, Rueckgabewerte",
    layer = 0, enabled = true }
end

-- Stellt eigene und gegnerische Radartuerme und Stoersender auf, protokolliert Spring.GetPositionLosState an
-- festen Punkten (erst als Spieler, dann als Zuschauer mit Vollsicht) und misst einen ganzen Durchgang.
-- Zuletzt wechselt der Zuschauer auf das gegnerische Team (andere Allianz); ein Radarturm dieser Allianz sieht
-- dann den bisher eigenen Commander (abweichende Sensorwerte, die jetzt nicht mehr gemeldet werden duerfen).
-- Schreibt ZKGS-Zeilen ins infolog. Nie in einer Spielinstallation verwenden.
local ALLY_OWN, ALLY_ENEMY = 0, 1
local W, H = Game.mapSizeX, Game.mapSizeZ
local placed, own, raiders = {}, nil, {}
local step = 0

-- Punktspiegelung: own liegt in der Ecke des eigenen Commanders, enemy gegenueber.
local function at(x, z)
  if own.flip then return W - x, H - z end
  return x, z
end

local function give(name, team, x, z)
  x, z = at(x, z)
  Spring.SendCommands(string.format("give 1 %s %d @%d,%d,%d", name, team, x, Spring.GetGroundHeight(x, z), z))
  placed[#placed + 1] = { name = name, team = team, x = x, z = z }
end

local function values(...)
  local out = {}
  for i = 1, select("#", ...) do out[#out + 1] = tostring((select(i, ...))) end
  return table.concat(out, ",")
end

local function report(who)
  local spec, full = Spring.GetSpectatingState()
  Spring.Echo(string.format("ZKGS %s zustand spectator=%s fullview=%s myAllyTeam=%d", who, tostring(spec),
    tostring(full), Spring.GetMyAllyTeamID()))
  for _, p in ipairs(own.points) do
    local x, z = at(p[2], p[3])
    for _, arg in ipairs({ "ohne", ALLY_OWN, ALLY_ENEMY }) do
      local ok, text = pcall(function()
        if arg == "ohne" then return values(Spring.GetPositionLosState(x, 0, z)) end
        return values(Spring.GetPositionLosState(x, 0, z, arg))
      end)
      Spring.Echo(string.format("ZKGS %s punkt=%s x=%d z=%d ally=%s ok=%s werte=%s", who, p[1], x, z,
        tostring(arg), tostring(ok), tostring(text)))
    end
  end
end

-- Laufzeitwerte je Typ beider Allianzen: Zero-K setzt Reichweiten einzelner Einheiten abweichend von den Spieldaten.
local reported = {}
local function sensors()
  for team = ALLY_OWN, ALLY_ENEMY do -- je Allianz ein Team gleicher Nummer
    for _, id in ipairs(Spring.GetTeamUnits(team) or {}) do
      local defID = Spring.GetUnitDefID(id) -- als Spieler beim Gegner nicht immer bekannt
      local ud = defID and UnitDefs[defID]
      local los = Spring.GetUnitSensorRadius(id, "los") -- nil: nicht lesbar (als Spieler beim Gegner)
      if ud and los then
        local line = string.format("ally=%d typ=%s los=%d radar=%d jammer=%d sonar=%d", team, ud.name, los,
          Spring.GetUnitSensorRadius(id, "radar") or 0, Spring.GetUnitSensorRadius(id, "radarJammer") or 0,
          Spring.GetUnitSensorRadius(id, "sonar") or 0)
        if not reported[line] then
          reported[line] = true
          Spring.Echo(string.format("ZKGS sensor %s daten_los=%d daten_radar=%d daten_jammer=%d", line,
            ud.sightDistance or 0, ud.radarDistance or 0, ud.radarDistanceJam or 0))
        end
      end
    end
  end
end

local function measure()
  local cell, passes, calls = 64, 50, 0
  local timer = Spring.GetTimerMicros or Spring.GetTimer
  local started = timer()
  for _ = 1, passes do
    for z = cell / 2, H - 1, cell do
      for x = cell / 2, W - 1, cell do
        Spring.GetPositionLosState(x, 0, z, ALLY_OWN)
        calls = calls + 1
      end
    end
  end
  local s = Spring.DiffTimers(timer(), started, false, Spring.GetTimerMicros and true or false)
  Spring.Echo(string.format("ZKGS messung aufrufe_je_durchgang=%d durchgaenge=%d ms_je_durchgang=%.3f micros=%s",
    calls / passes, passes, 1000 * s / passes, tostring(Spring.GetTimerMicros ~= nil)))
end

-- Kosten der vier Abfragen je Einheit, die die Bridge fuer Laufzeit-Sensorwerte stellt.
local function measureSensors()
  local units, passes = Spring.GetTeamUnits(0), 500
  local timer = Spring.GetTimerMicros or Spring.GetTimer
  local started = timer()
  for _ = 1, passes do
    for _, id in ipairs(units) do
      local ud = UnitDefs[Spring.GetUnitDefID(id)]
      for _, name in ipairs({ "los", "radar", "radarJammer", "sonar" }) do Spring.GetUnitSensorRadius(id, name) end
    end
  end
  local s = Spring.DiffTimers(timer(), started, false, Spring.GetTimerMicros and true or false)
  Spring.Echo(string.format("ZKGS sensormessung einheiten=%d durchgaenge=%d us_je_einheit=%.3f",
    #units, passes, 1000000 * s / passes / #units))
end

local function march(x, z)
  x, z = at(x, z)
  Spring.GiveOrderToUnitArray(raiders, CMD.MOVE, { x, Spring.GetGroundHeight(x, z), z }, {})
end

function widget:GameFrame(frame)
  if frame % 30 == 0 and step < 7 then sensors() end
  if step == 0 and frame >= 90 then
    local com
    for _, id in ipairs(Spring.GetTeamUnits(Spring.GetMyTeamID())) do
      if UnitDefs[Spring.GetUnitDefID(id)].name:match("^dyn") then com = id end
    end
    if not com then return end
    local x, _, z = Spring.GetUnitPosition(com)
    own = { flip = x > W / 2, com = com }
    own.points = {
      { "eigene_sicht", at(x, z) },       -- am eigenen Commander (at ist selbstinvers)
      { "eigenes_radar", 2400, 1100 },    -- im Radius des eigenen Turms, ausser Sicht
      { "eigener_jammer", 600, 2000 },    -- im Radius des eigenen Stoersenders
      { "gegner_radar", W - 2400, H - 500 },
      { "gegner_jammer", W - 900, H - 2000 },
      { "nirgends", W / 2, H - 100 },
      { "radar_mit_gegnerjammer", 2100, 2300 },
    }
    Spring.SendCommands("cheat 1")
    step = 1
  elseif step == 1 and frame >= 120 then
    give("energyfusion", 0, 300, 300)
    give("energyfusion", 1, W - 300, H - 300)
    give("staticradar", 0, 700, 900)
    give("staticjammer", 0, 600, 1800)
    give("staticradar", 1, W - 700, H - 900)
    give("staticjammer", 1, W - 900, H - 1900)
    give("staticjammer", 1, 2000, 2400)  -- Gegner-Stoersender im Radius des eigenen Radars
    for _, u in ipairs(placed) do
      Spring.Echo(string.format("ZKGS gesetzt %s team=%d x=%d z=%d", u.name, u.team, u.x, u.z))
    end
    local x, z = at(1200, 600)
    Spring.SendCommands(string.format("give 40 cloakraid 0 @%d,%d,%d", x, Spring.GetGroundHeight(x, z), z))
    step = 2
  elseif step == 2 and frame >= 450 then
    report("spieler")
    measure()
    measureSensors()
    for _, id in ipairs(Spring.GetTeamUnits(0)) do
      if UnitDefs[Spring.GetUnitDefID(id)].name == "cloakraid" then raiders[#raiders + 1] = id end
    end
    march(2800, 2600)
    step = 3
  elseif step == 3 and frame >= 1500 then
    march(1200, 600) -- der Rueckweg laeuft noch, waehrend wir zusehen: das Raster aendert sich weiter
    Spring.Echo("ZKGS spielerteil fertig")
    Spring.SendCommands("spectator", "specfullview 1")
    step = 4
  elseif step == 4 and frame >= 1650 then
    report("zuschauer")
    step = 5
  elseif step == 5 and frame >= 1800 then
    local x, _, z = Spring.GetUnitPosition(own.com)
    if x then -- in Sicht des Turms (800), ausser Waffenreichweite des Commanders
      x, z = at(x < W / 2 and x + 650 or x - 650, z) -- give spiegelt erneut
      give("staticradar", 1, x, z)
    end
    Spring.Echo("ZKGS allianzwechsel") -- vor dem Befehl: sight_check liest die Zeile beim neuen vollen Raster
    Spring.SendCommands("specteam " .. ALLY_ENEMY)
    step = 6
  elseif step == 6 and frame >= 2100 then
    local spec, full = Spring.GetSpectatingState()
    Spring.Echo(string.format("ZKGS wechsel zustand spectator=%s fullview=%s myAllyTeam=%d", tostring(spec),
      tostring(full), Spring.GetMyAllyTeamID()))
    Spring.Echo("ZKGS fertig")
    step = 7
  end
end
