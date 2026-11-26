-- Aufnahme-Widget fuer Vergleichsbilder (ZKG-62). Nur unsynced, nur lokales Gefecht, nie neben der Bridge noetig.
-- Stellt die Szene aus LuaUI/Config/zkg_szene.lua per Cheat auf, haelt das Spiel an, setzt je Ansicht die
-- Kamera, macht einen Screenshot und schreibt den gemessenen Zustand nach zkg_aufnahme/<Ansicht>.json.
-- Ohne diese Szenendatei tut das Widget nichts.
function widget:GetInfo()
  return { name = "ZKG Aufnahme", desc = "Szene aufstellen und Vergleichsbilder aufnehmen", author = "zk-godot",
    layer = 1000000, enabled = true }
end

local SCENE_FILE = "LuaUI/Config/zkg_szene.lua"
local OUT = "zkg_aufnahme/"
local START_FRAME = 90      -- Startgadgets des Spiels abwarten
local SETTLE_FRAMES = 90    -- Spielframes nach dem Aufstellen (Boden, Schild, Animationen)
local VIEW_WAIT = 4.0       -- Sekunden je Ansicht vor dem Screenshot (Nachladen, Ueberblenden)
local SHOT_TIMEOUT = 15.0
local GIVE_TIMEOUT = 30.0
-- Zeichnen Markierungen in die Welt, die es in Godot ohne Auswahl nicht gibt.
local OFF_WIDGETS = { "Combo Overhead/Free Camera (experimental)", "HealthBars", "Show All Commands v2",
  "Show selected unit range", "Unit Target Command Helper", "Selected Units GL4 2", "AllyCursors",
  "Comm-n-Elo Startpos. Info" }
local SETTINGS = { "XResolutionWindowed", "YResolutionWindowed", "Fullscreen", "MacRetinaMode", "MSAALevel",
  "Shadows", "ShadowMapSize", "GroundDetail", "UnitLodDist", "UnitIconDist", "AnisotropicFiltering",
  "MaxParticles", "Water", "GroundDecals", "AdvMapShading", "AdvModelShading", "SmoothPoints", "FSAA" }

local scene, step, clock, mark = nil, "wait", 0, 0
local old, teamOf, units, views, viewIndex, shot = {}, {}, {}, {}, 0, nil

local function log(text) Spring.Echo("ZKG Aufnahme: " .. text) end

local function json(v)
  local t = type(v)
  if t == "number" then
    if v ~= v or v == math.huge or v == -math.huge then return "null" end
    if v == math.floor(v) then return string.format("%d", v) end
    return string.format("%.4f", v)
  elseif t == "boolean" then return tostring(v)
  elseif t == "string" then
    return '"' .. v:gsub('[%c"\\]', function(c) return string.format("\\u%04x", c:byte()) end) .. '"'
  elseif t == "table" then
    local parts = {}
    if #v > 0 or next(v) == nil then
      for i = 1, #v do parts[i] = json(v[i]) end
      return "[" .. table.concat(parts, ",") .. "]"
    end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys)
    for i, k in ipairs(keys) do parts[i] = json(tostring(k)) .. ":" .. json(v[k]) end
    return "{" .. table.concat(parts, ",") .. "}"
  end
  return "null"
end

local function write(name, data)
  local f = io.open(OUT .. name, "w")
  if not f then log("FAIL nicht schreibbar: " .. OUT .. name) return end
  f:write(json(data), "\n")
  f:close()
end

local function finish(ok, text)
  step = "done"
  write("ergebnis.json", { ok = ok, text = text })
  log((ok and "FERTIG " or "FAIL ") .. text)
  if scene.quit then Spring.SendCommands("quitforce") end
end

local function listShots()
  local seen = {}
  for _, p in ipairs(VFS.DirList("screenshots/", "*.png", VFS.RAW)) do seen[p] = true end
  return seen
end

function widget:Initialize()
  if not VFS.FileExists(SCENE_FILE, VFS.RAW) then widgetHandler:RemoveWidget() return end
  -- Cheats nur im eigenen lokalen Spiel: genau ein Mensch.
  local humans = 0
  for _, p in ipairs(Spring.GetPlayerList()) do
    local _, active, spec = Spring.GetPlayerInfo(p)
    if active and not spec then humans = humans + 1 end
  end
  if Spring.IsReplay() or humans > 1 then
    log("kein lokales Gefecht, Widget bleibt aus")
    widgetHandler:RemoveWidget()
    return
  end
  scene = VFS.Include(SCENE_FILE, nil, VFS.RAW)
  if Game.mapName ~= scene.map then
    log("falsche Karte: " .. tostring(Game.mapName))
    widgetHandler:RemoveWidget()
    return
  end
  Spring.CreateDir(OUT)
  log("bereit, " .. #scene.units .. " Einheiten")
end

local function give()
  for _, id in ipairs(Spring.GetAllUnits()) do old[id] = true end
  -- Nicht pausieren: im Stillstand sieht die Oberflaeche neue gegnerische Einheiten nicht.
  for _, u in ipairs(scene.units) do
    if UnitDefNames[u.defid] then
      Spring.SendCommands(string.format("give 1 %s %d @%.1f,%.1f,%.1f", u.defid, u.team, u.x,
        Spring.GetGroundHeight(u.x, u.z), u.z))
    else
      log("unbekannter Typ in dieser Spielversion, ausgelassen: " .. u.defid)
    end
  end
end

-- Ordnet jeder Szeneneinheit die naechste neue Einheit gleichen Typs und Teams zu.
local function match()
  local found, used, missing = {}, {}, {}
  for _, u in ipairs(scene.units) do
    local best, bestDist = nil, 200 * 200
    for _, id in ipairs(Spring.GetAllUnits()) do
      local def = UnitDefs[Spring.GetUnitDefID(id) or -1]
      if not old[id] and not used[id] and def and def.name == u.defid and Spring.GetUnitTeam(id) == u.team then
        local x, _, z = Spring.GetUnitPosition(id)
        local d = (x - u.x) ^ 2 + (z - u.z) ^ 2
        if d < bestDist then best, bestDist = id, d end
      end
    end
    if best then used[best] = true found[#found + 1] = { want = u, id = best }
    elseif UnitDefNames[u.defid] then missing[#missing + 1] = u.id end
  end
  return found, missing
end

local function measure()
  local list = {}
  for _, e in ipairs(units) do
    local x, y, z = Spring.GetUnitPosition(e.id)
    if x then
      local fx, _, fz = Spring.GetUnitDirection(e.id)
      list[#list + 1] = { id = e.want.id, defid = e.want.defid, team = e.want.team, visibility = e.want.visibility,
        pos = { x, y, z }, dir = math.atan2(fx, fz), radius = Spring.GetUnitRadius(e.id),
        engine_id = e.id }
    end
  end
  return list
end

-- Wie camera_rig.place im Client: Blickpunkt, Abstand, Drehung, Neigung.
local function place(at, dist, turn, pitch)
  local ty = math.max(at[2], Spring.GetGroundHeight(at[1], at[3]))
  local yaw, p = math.rad(turn), math.rad(pitch)
  local eye = { at[1] + math.sin(yaw) * math.cos(p) * dist, ty + math.sin(p) * dist,
    at[3] + math.cos(yaw) * math.cos(p) * dist }
  eye[2] = math.max(eye[2], Spring.GetGroundHeight(eye[1], eye[3]) + 12)
  return eye, { at[1], ty, at[3] }
end

local function buildViews()
  for _, v in ipairs(scene.views) do
    if v.eye then
      views[#views + 1] = { name = v.name, eye = v.eye, target = v.target }
    else
      local pick
      for _, e in ipairs(units) do
        if e.want.defid == v.close and (not pick or (e.want.visibility == "own" and pick.want.visibility ~= "own")) then
          pick = e
        end
      end
      -- Die Einheit kann seit dem Aufstellen verschwunden sein (alle drei Werte dann nil).
      local x, y, z, r, fx, fz, _
      if pick then
        x, y, z = Spring.GetUnitPosition(pick.id)
        r = Spring.GetUnitRadius(pick.id)
        fx, _, fz = Spring.GetUnitDirection(pick.id)
      end
      if x and r and fx then
        local eye, target = place({ x, y + 0.6 * r, z }, math.max(60, v.factor * r),
          math.deg(math.atan2(fx, fz)) + v.turn, v.pitch)
        views[#views + 1] = { name = v.name, eye = eye, target = target, subject = v.close }
      else
        log("Ansicht ausgelassen, Einheit fehlt: " .. v.name)
      end
    end
  end
end

local function setCamera(v)
  -- Die fps-Kamera haelt das Auge innerhalb der Karte: vorher klemmen, damit der Blickpunkt in der Mitte bleibt.
  local ex, ey, ez = math.min(math.max(v.eye[1], 0), Game.mapSizeX), v.eye[2], math.min(math.max(v.eye[3], 0), Game.mapSizeZ)
  local dx, dy, dz = v.target[1] - ex, v.target[2] - ey, v.target[3] - ez
  local len = math.sqrt(dx * dx + dy * dy + dz * dz)
  dx, dy, dz = dx / len, dy / len, dz / len
  -- Gemessen mit spring-headless: Blickrichtung y = cos(rx).
  Spring.SetCameraState({ name = "fps", mode = 0, px = ex, py = ey, pz = ez, dx = dx, dy = dy, dz = dz,
    rx = math.acos(dy), ry = math.atan2(dx, -dz), rz = 0, vx = 0, vy = 0, vz = 0, avx = 0, avy = 0, avz = 0,
    fov = scene.fov, gndOffset = 0, gravity = 0, autoTilt = 0, goForward = false }, 0)
end

local function record(v, image, note)
  local px, py, pz = Spring.GetCameraPosition()
  local dx, dy, dz = Spring.GetCameraDirection()
  local vfov, hfov = Spring.GetCameraFOV()
  local w, h = Spring.GetViewGeometry()
  local list = measure()
  for _, u in ipairs(list) do
    local sx, sy, sz = Spring.WorldToScreenCoords(u.pos[1], u.pos[2], u.pos[3])
    if sz and sz < 1 and sx >= 0 and sx <= w and sy >= 0 and sy <= h then u.screen = { sx, h - sy } end
  end
  local settings = {}
  for _, k in ipairs(SETTINGS) do settings[k] = Spring.GetConfigString(k, "(Vorgabe der Engine)") end
  write(v.name .. ".json", {
    view = v.name, subject = v.subject or "", image = image or "", note = note or "",
    camera = { mode = tostring(Spring.GetCameraState().name), eye = { px, py, pz }, dir = { dx, dy, dz }, fov_vertical_deg = vfov, fov_horizontal_deg = hfov or 0 },
    wanted = { eye = v.eye, target = v.target, fov_vertical_deg = scene.fov },
    viewport = { w, h }, frame = Spring.GetGameFrame(), map = Game.mapName,
    map_size = { Game.mapSizeX, Game.mapSizeZ }, units = list, gui_hidden = Spring.IsGUIHidden(),
    engine = Engine and Engine.versionFull or Game.version, game = Game.gameName .. " " .. Game.gameVersion,
    gpu = Platform and tostring(Platform.gpu) or "", gl = Platform and tostring(Platform.glVersionShort) or "",
    settings = settings })
  log(string.format("Ansicht %s bild=%s modus=%s auge=(%.1f, %.1f, %.1f) soll=(%.1f, %.1f, %.1f) richtung=(%.4f, %.4f, %.4f) fov=%.2f",
    v.name, image or "-", tostring(Spring.GetCameraState().name), px, py, pz, v.eye[1], v.eye[2], v.eye[3], dx, dy, dz, vfov))
end

local function nextView()
  viewIndex = viewIndex + 1
  if viewIndex > #views then return finish(#views == #scene.views, #views .. " von " .. #scene.views .. " Ansichten") end
  setCamera(views[viewIndex])
  step, mark = "view", clock
end

function widget:Update(dt)
  if not scene or step == "done" then return end
  clock = clock + dt
  local frame = Spring.GetGameFrame()
  if step == "wait" then
    if frame >= START_FRAME then
      -- Cheats wirken erst, wenn der Server sie bestaetigt hat; vorher lehnt die Engine /give ab.
      Spring.SendCommands("cheat 1")
      step, mark = "cheat", clock
    end
  elseif step == "cheat" then
    if Spring.IsCheatingEnabled() then
      Spring.SendCommands("globallos", "godmode 3")
      give()
      step, mark = "give", clock
    elseif clock - mark > GIVE_TIMEOUT then return finish(false, "Cheats nicht verfuegbar")
    end
  elseif step == "give" then
    local found, missing = match()
    if #missing == 0 or clock - mark > GIVE_TIMEOUT then
      if #missing > 0 then log("fehlende Einheiten: " .. table.concat(missing, ",")) end
      if #found == 0 then return finish(false, "keine Einheit aufgestellt") end
      units = found
      for _, e in ipairs(units) do
        Spring.GiveOrderToUnit(e.id, CMD.FIRE_STATE, { 0 }, 0)
        Spring.GiveOrderToUnit(e.id, CMD.MOVE_STATE, { 0 }, 0)
      end
      local rest = {}
      for id in pairs(old) do rest[#rest + 1] = id end
      if #rest > 0 then Spring.SendCommands("remove " .. table.concat(rest, " ")) end
      Spring.SendCommands("pause 0")
      step, mark = "settle", frame
    end
  elseif step == "settle" then
    if frame >= mark + SETTLE_FRAMES then
      Spring.SendCommands("pause 1")
      for _, name in ipairs(OFF_WIDGETS) do Spring.SendCommands("luaui disablewidget " .. name) end
      Spring.SendCommands("deselect")
      if not Spring.IsGUIHidden() then Spring.SendCommands("hideinterface") end
      buildViews()
      step, mark = "hidden", clock
    end
  elseif step == "hidden" then
    if clock - mark > 2 then nextView() end
  elseif step == "view" then
    local v = views[viewIndex]
    setCamera(v)
    if clock - mark > (scene.view_wait or VIEW_WAIT) then
      shot = listShots()
      Spring.SendCommands("screenshot png")
      step, mark = "shot", clock
    end
  elseif step == "shot" then
    setCamera(views[viewIndex])
    local image
    for path in pairs(listShots()) do if not shot[path] then image = path end end
    -- Ein weiterer Takt Abstand, damit die Datei fertig geschrieben ist.
    if image and clock - mark > 2 then record(views[viewIndex], image) nextView()
    elseif clock - mark > SHOT_TIMEOUT then record(views[viewIndex], nil, "kein Screenshot") nextView() end
  end
end
