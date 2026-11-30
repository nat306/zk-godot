-- ZKG Bridge (protocol v8, protocol/PROTOCOL.md): loopback TCP to the Godot client.
-- Sends hello, catalog, mex_spots, game, snapshot, unit_created, unit_removed, events,
-- command_descs, players, status, error; accepts share, command, select and group for own units, also commander and
-- startpos before the game starts, pause and the sign of life afk. LuaUI only,
-- nothing synced.
-- Sight rule: only what the own alliance would also see in the Zero-K window is passed on.

function widget:GetInfo()
  return {
    name    = "ZKG Bridge",
    desc    = "Zustand an den Godot-Client (127.0.0.1) und Befehle zurueck",
    author  = "ZKG",
    date    = "2026-11-26",
    license = "see repository",
    layer   = 0,
    enabled = true,
    handler = true,  -- echter widgetHandler fuer CommandNotify (ADR 0011 W12)
  }
end

local HOST = "127.0.0.1"
local PORT = 47800
local PROTOCOL_VERSION = 8
local STATUS_INTERVAL = 1.0
local SNAPSHOT_INTERVAL = 0.1
local SLOW_SNAPSHOT_INTERVAL = 0.2    -- ab MANY_UNITS gemeldeten Einheiten
local MANY_UNITS = 200
local MEX_INTERVAL = 1.0
local DESC_INTERVAL = 0.5             -- command_descs: Aenderungen der Auswahl
local RECONNECT_INTERVAL = 2.0

local MAX_PACED = 32000  -- units collected over "more" messages
local MAX_LINE = 4096                 -- laengste Client-Zeile
local MAX_IN = 8192                   -- Empfangspuffer
local MAX_LINES_PER_UPDATE = 32
local OUT_SOFT = 256 * 1024           -- darueber: Snapshot-Zyklus und Ereignisse auslassen
local OUT_HARD = 4 * 1024 * 1024      -- darueber: Verbindung trennen
local CATALOG_LIMIT = 256 * 1024
local MAX_ID_LEN = 64
local MAX_IDS = 4096                  -- gemerkte command-ids je Verbindung
local MAX_SEQ = 2 ^ 53
local MAX_UNITS = 256                 -- Einheiten je Befehl
local MAX_COUNT = 100                 -- factory count
local MAX_EVENTS = 256                -- Ereignisse je Nachricht
local MAX_PARAMS = 8                  -- Parameter je cmd
local MAX_DESCS = 128                 -- Eintraege je command_descs
local MAX_TEXT = 256                  -- Bytes je Name, Tooltip, Zustandstext
-- Tuning of the sight grid and sensor sampling. One table: the main chunk is limited to 200 locals.
local Tuning = {
  SIGHT_INTERVAL = 0.25,           -- Sichtgitter: hoechstens ein Durchgang und eine Meldung je Intervall
  SAMPLE_BUDGET = 0.001,           -- Sekunden Abtastzeit je Update: Sensoren und Sichtgitter zusammen
  SENSOR_BUDGET = 0.0002,          -- davon hoechstens fuer die Sensorwerte, den Rest bekommt das Sichtgitter
  SENSOR_INTERVAL = 1.0,           -- Sekunden zwischen Ende und Beginn zweier Abfragerunden
  SENSOR_REPORT = 10,              -- Messzeile ins infolog nach so vielen Runden je Verbindung
  SIGHT_MIN_CELL = 64,             -- Zellgroesse in Elmos: kleinstes Vielfaches von 32 ab 64,
  SIGHT_MAX_CELLS = 128,           -- bei dem keine Achse mehr Zellen hat
  SIGHT_REPORT = 40,               -- Messzeile ins infolog nach so vielen Durchgaengen je Verbindung
  SIGHT_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/",
}
local CMD_RETREAT = 34223             -- ZK: Zustand 0 gilt nur mit Rechtsklick-Option
local DEFAULT_COMMANDER = "dyntrainer_strike" -- DEFAULT_UNIT in LuaRules/Configs/start_setup.lua
local START_CHOOSE = 2                -- startPosType: die Spieler waehlen ihre Startposition

local client = nil
local connecting = false
local connected = false
local sinceStatus = 0
local sinceSnapshot = 0
local sinceMex = 0
local sinceTry = RECONNECT_INTERVAL

-- Zustand je Verbindung
local inbuf, outbuf = "", ""
local known = {}                      -- unitID -> true: dem Client gemeldet
local snapshotInterval = SNAPSHOT_INTERVAL
local lastSeq = 0
local seenIds, idRing, idPos = {}, {}, 0
local catalogSent, mexSent = false, false
local lastGame = nil                  -- zuletzt gemeldeter Spielzustand
local winners = nil                   -- nur wenn GameOver in dieser Verbindung kam
local lastCommanders = nil            -- zuletzt gemeldete Commanderwahl, nil: nie eine offene
local lastStartbox = nil              -- zuletzt gemeldete Startpositionswahl, nil: nie eine offene
local startField = nil                  -- game.start, encoded from the latest widget:GameSetup
local startFailed = false               -- error of widget:GameSetup written to infolog once
local mirrored = nil                  -- Auswahl des Clients (select), nil: noch keine
local lastDescs, sinceDescs = nil, 0  -- zuletzt gesendete command_descs
local pacedUnits = {}                 -- WANTED_SPEED: units of earlier messages marked "more"
local events, eventMuzzles, eventsDropped = {}, {}, 0

-- Hits on own units since the last events message (events.damaged), one entry per unit, and own units that
-- morphed since the last snapshot (snapshot.morphs, oldest first).
local Warn = { MAX = 64, hits = {}, order = {}, morphs = {} }

-- Sichtgitter: rows zuletzt abgetastet, sent zuletzt eingereiht (nil: volles Gitter steht aus);
-- row ist die naechste Zeile des laufenden Durchgangs (nil: keiner laeuft).
local function newSight()
  return { rows = {}, sent = nil, row = nil, passes = 0, time = 0, longest = 0,
           sincePass = Tuning.SIGHT_INTERVAL, sinceSend = Tuning.SIGHT_INTERVAL }
end
local sight = newSight()

-- Laufzeit-Sensorwerte: allied sind die eigenen und verbuendeten Einheiten des letzten Snapshots,
-- values je Einheit die Abweichung vom Katalog ({def, json}); queue ist die laufende Runde (nil: keine
-- laeuft), found ihr Ergebnis.
local function newSensing()
  return { allied = {}, values = {}, queue = nil, found = nil, index = 1, wait = Tuning.SENSOR_INTERVAL,
           passes = 0, units = 0, time = 0, longest = 0, together = 0 }
end
local sensing = newSensing()

-- Map features in the sight of the own alliance, reported as differences. One table: the main chunk is limited
-- to 200 locals. WORDS: model names the client can draw (wrecks, debris). Other features (trees, rocks) are sent
-- only if their type holds metal or energy; they have their own limits so they never displace wrecks.
local Features = { INTERVAL = 0.5, MAX_ADD = 200, MAX = 4000, defs = {},
                   WORDS = { "dead", "wreck", "debris", "heap", "_d$" } }
function Features.reset()
  -- sent: id -> def id; plain: id -> true for a feature without a model of its own in WORDS;
  -- res: id -> last reported "metal,energy"; count: reported features per kind.
  Features.sent, Features.plain, Features.res, Features.wait, Features.full = {}, {}, {}, Features.INTERVAL, true
  Features.count = { [false] = 0, [true] = 0 }
end
Features.reset()

-- Spieldaten, einmal je Widget-Lauf
local catalogCache = nil
local catalogSensors = {}             -- Typname -> sensors des Katalogs, Vergleichswerte der Laufzeitwerte
local mexCache = nil
local commanderCache = nil            -- waehlbare Commander, nach id sortiert
local hiddenStorage = nil

-- Verbindungszustand ins infolog, je Wechsel genau einmal: die Wiederholung alle 2 s bleibt still.
local logState = nil
local function logOnce(state, text)
  if state == logState then return end
  logState = state
  Spring.Echo("ZKG Bridge: " .. text)
end

local lastActivity = nil  -- zuletzt an den Lag-Monitor gemeldete Spielsekunde

local Info = { points = {} } -- map points and mod options, block INFO

local function resetSession()
  inbuf, outbuf = "", ""
  known = {}
  snapshotInterval = SNAPSHOT_INTERVAL
  lastSeq = 0
  lastActivity = nil
  seenIds, idRing, idPos = {}, {}, 0
  catalogSent, mexSent = false, false
  lastGame, winners, lastCommanders, lastStartbox = nil, nil, nil, nil
  mirrored, lastDescs, sinceDescs = nil, nil, 0
  pacedUnits = {}
  events, eventMuzzles, eventsDropped = {}, {}, 0
  Warn.hits, Warn.order, Warn.morphs = {}, {}, {}
  Info.points = {}
  sight = newSight()
  sensing = newSensing()
  Features.reset()
  sinceStatus, sinceSnapshot, sinceMex = 0, 0, 0
end

local function isFinite(n) return type(n) == "number" and n == n and n > -math.huge and n < math.huge end
local function isInteger(n) return isFinite(n) and n == math.floor(n) end

---------------------------------------------------------------------------
-- JSON
---------------------------------------------------------------------------

local function jsonStr(s)
  s = tostring(s or "")
  s = s:gsub('[%c"\\]', function(c)
    if c == '"' then return '\\"' end
    if c == "\\" then return "\\\\" end
    if c == "\n" then return "\\n" end
    return string.format("\\u%04x", c:byte())
  end)
  return '"' .. s .. '"'
end

-- Ganzzahlen ohne Nachkommastelle: das "%g" der Engine schreibt sonst "1.0".
local function jsonNum(n)
  if not isFinite(n) then return "0" end
  if n == math.floor(n) and n > -2 ^ 31 and n < 2 ^ 31 then return string.format("%d", n) end
  return string.format("%.10g", n)
end
local function jsonBool(b) return b and "true" or "false" end
-- Liste bzw. Objekt aus bereits kodierten Teilen.
local function jsonList(items) return "[" .. table.concat(items, ",") .. "]" end
local function jsonObj(fields) return "{" .. table.concat(fields, ",") .. "}" end
local function field(key, encoded) return jsonStr(key) .. ":" .. encoded end
local function jsonStrList(strings)
  local items = {}
  for i = 1, #strings do items[i] = jsonStr(strings[i]) end
  return jsonList(items)
end
local function jsonPos(x, y, z) return string.format("[%.2f,%.2f,%.2f]", x, y, z) end
local function message(kind, fields)
  local head = { field("protocol_version", jsonNum(PROTOCOL_VERSION)), field("msg", jsonStr(kind)) }
  for i = 1, #fields do head[#head + 1] = fields[i] end
  return jsonObj(head)
end

-- null bleibt unterscheidbar von "Feld fehlt".
local NULL = {}

-- Strenger Dekoder fuer die (nicht vertrauenswuerdigen) Client-Zeilen; wirft bei Fehlern.
local ESCAPES = { ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }
local MAX_DEPTH = 4

local function jsonDecode(text)
  local pos = 1
  local function skip() pos = text:find("[^ \t\r\n]", pos) or (#text + 1) end
  local function parseString()
    local parts = {}
    pos = pos + 1
    while true do
      local i = text:find('[%c"\\]', pos)
      if not i then error("string") end
      parts[#parts + 1] = text:sub(pos, i - 1)
      local c = text:sub(i, i)
      if c == '"' then pos = i + 1; return table.concat(parts) end
      if c ~= "\\" then error("control") end
      local e = text:sub(i + 1, i + 1)
      if ESCAPES[e] then
        parts[#parts + 1] = ESCAPES[e]; pos = i + 2
      elseif e == "u" and text:find("^%x%x%x%x", i + 2) then
        local code = tonumber(text:sub(i + 2, i + 5), 16)
        -- Nicht-ASCII braucht keine Bridge-Funktion: Platzhalter.
        parts[#parts + 1] = code < 128 and string.char(code) or "?"
        pos = i + 6
      else
        error("escape")
      end
    end
  end
  local function parseNumber()
    local s = text:match("^-?%d+", pos)
    if not s or s:match("^-?0%d") then error("number") end
    local e = pos + #s
    local frac = text:match("^%.%d+", e)
    if frac then e = e + #frac end
    local exp = text:match("^[eE][+-]?%d+", e)
    if exp then e = e + #exp end
    local n = tonumber(text:sub(pos, e - 1))
    if not n then error("number") end
    pos = e
    return n
  end
  local function parseValue(depth)
    if depth > MAX_DEPTH then error("depth") end
    skip()
    local c = text:sub(pos, pos)
    if c == '"' then return parseString() end
    if c == "{" or c == "[" then
      local isObject = c == "{"
      local close = isObject and "}" or "]"
      local result, n = {}, 0
      pos = pos + 1; skip()
      if text:sub(pos, pos) == close then
        if not isObject then result.n = 0 end  -- leere Liste: select ohne Einheiten
        pos = pos + 1
        return result
      end
      while true do
        if isObject then
          skip()
          if text:sub(pos, pos) ~= '"' then error("key") end
          local key = parseString()
          skip()
          if text:sub(pos, pos) ~= ":" then error("colon") end
          pos = pos + 1
          result[key] = parseValue(depth + 1)
        else
          n = n + 1
          result[n] = parseValue(depth + 1)
        end
        skip()
        local sep = text:sub(pos, pos)
        pos = pos + 1
        if sep == close then
          if not isObject then result.n = n end
          return result
        end
        if sep ~= "," then error("separator") end
      end
    end
    if text:find("^true", pos) then pos = pos + 4; return true end
    if text:find("^false", pos) then pos = pos + 5; return false end
    if text:find("^null", pos) then pos = pos + 4; return NULL end
    return parseNumber()
  end
  local value = parseValue(1)
  skip()
  if pos <= #text then error("trailing") end
  return value
end

---------------------------------------------------------------------------
-- Transport
---------------------------------------------------------------------------

local function closeClient()
  if connected then logOnce("offline", "Verbindung getrennt, neuer Versuch alle " .. RECONNECT_INTERVAL .. " s") end
  if client then pcall(function() client:close() end) end
  client, connecting, connected = nil, false, false
  resetSession()
end

-- Sendet so viel wie ohne Blockieren moeglich; der Rest bleibt in outbuf.
local function flush()
  if not connected or outbuf == "" then return end
  local ok, sent, err, partial = pcall(function() return client:send(outbuf) end)
  if not ok then closeClient(); return end
  if sent then
    outbuf = outbuf:sub(sent + 1)
  elseif err == "timeout" then
    outbuf = outbuf:sub((partial or 0) + 1)
  else
    closeClient()
  end
end

local function queueLine(line)
  if not connected then return end
  if #outbuf + #line + 1 > OUT_HARD then
    Spring.Echo("ZKG Bridge: Sendepuffer voll, trenne")
    closeClient()
    return
  end
  outbuf = outbuf .. line .. "\n"
end

local function sendError(code, text, commandId)
  local fields = { field("code", jsonStr(code)), field("text", jsonStr(text)) }
  if commandId then fields[#fields + 1] = field("command_id", jsonStr(commandId)) end
  queueLine(message("error", fields))
end

local function sendStatus()
  local frame = math.max(0, Spring.GetGameFrame())
  queueLine(message("status", { field("text", jsonStr("frame " .. frame)), field("frame", jsonNum(frame)) }))
end

---------------------------------------------------------------------------
-- Sichtgitter der eigenen Allianz
---------------------------------------------------------------------------

local function sightGrid()
  local cell = Tuning.SIGHT_MIN_CELL
  while math.max(Game.mapSizeX, Game.mapSizeZ) > cell * Tuning.SIGHT_MAX_CELLS do cell = cell + 32 end
  return cell, math.ceil(Game.mapSizeX / cell), math.ceil(Game.mapSizeZ / cell)
end

-- Eine Zeile: je Zelle 1 Sicht, 2 Radar, 4 eigener Stoersender, zwei Zellen je Zeichen. Das Ally-Team
-- steht immer dabei: ohne Argument gilt das Leserecht, und das ist bei Zuschauern mit Vollsicht
-- die Vereinigung aller Allianzen.
local function sightRow(row, allyTeam, cell, cols)
  local z = math.min((row + 0.5) * cell, Game.mapSizeZ - 1)
  local chars, first = {}, nil
  for col = 0, cols - 1 do
    local x = math.min((col + 0.5) * cell, Game.mapSizeX - 1)
    local _, los, radar, jammer = Spring.GetPositionLosState(x, 0, z, allyTeam)
    local value = (los and 1 or 0) + (radar and 2 or 0) + (jammer and 4 or 0)
    if first then
      local index = 8 * first + value + 1
      chars[#chars + 1] = Tuning.SIGHT_CHARS:sub(index, index)
      first = nil
    else
      first = value
    end
  end
  if first then chars[#chars + 1] = Tuning.SIGHT_CHARS:sub(8 * first + 1, 8 * first + 1) end
  return table.concat(chars)
end

-- Zeitgeteilt: je Update Zeilen reihum, bis das Budget fuer eine weitere nicht mehr reicht.
local function sampleSight(dt, budget)
  local allyTeam = Spring.GetMyAllyTeamID()
  if allyTeam ~= sight.allyTeam then
    sight = newSight() -- Zuschauer wechselt die Allianz: nichts vom alten Stand mischen, wieder volles Gitter
    sight.allyTeam = allyTeam
  end
  sight.sincePass = sight.sincePass + dt
  sight.sinceSend = sight.sinceSend + dt
  if not sight.row then
    if sight.sincePass < Tuning.SIGHT_INTERVAL then return 0 end
    sight.row, sight.sincePass = 0, 0
  end
  local cell, cols, rows = sightGrid()
  local clock = Spring.GetTimerMicros or Spring.GetTimer
  local started, used, done = clock(), 0, 0
  repeat
    sight.rows[sight.row + 1] = sightRow(sight.row, allyTeam, cell, cols)
    sight.row, done = sight.row + 1, done + 1
    used = Spring.DiffTimers(clock(), started, false, Spring.GetTimerMicros and true or false)
  until sight.row >= rows or used + used / done > budget
  sight.time, sight.longest = sight.time + used, math.max(sight.longest, used)
  if sight.row >= rows then
    sight.row, sight.passes = nil, sight.passes + 1
    if sight.passes == Tuning.SIGHT_REPORT then
      Spring.Echo(string.format(
        "ZKG Bridge: Sichtgitter %dx%d, Zelle %d: %.2f ms je Durchgang, laengstes Update %.2f ms",
        cols, rows, cell, 1000 * sight.time / sight.passes, 1000 * sight.longest))
    end
  end
  return used
end

-- Feld sight des naechsten Snapshots oder nil: erst das volle Gitter, dann nur geaenderte Zeilen.
-- Verglichen wird mit dem zuletzt Eingereihten: ein ausgelassener Snapshot verschiebt die Differenz nur.
local function takeSight()
  if sight.sinceSend < Tuning.SIGHT_INTERVAL or (not sight.sent and sight.passes == 0) then return nil end
  local full, sent, changed = not sight.sent, sight.sent or {}, {}
  for i, text in ipairs(sight.rows) do
    if sent[i] ~= text then
      changed[#changed + 1] = jsonList({ jsonNum(i - 1), jsonStr(text) })
      sent[i] = text
    end
  end
  if #changed == 0 then return nil end
  sight.sent, sight.sinceSend = sent, 0
  return jsonObj({ field("rows", jsonList(changed)), field("full", jsonBool(full)) })
end

---------------------------------------------------------------------------
-- Spieler und Teams
---------------------------------------------------------------------------

local function isSpectator() return Spring.GetSpectatingState() and true or false end

-- Eigenes steuerbares Team oder nil (Zuschauer steuert nichts).
local function ownTeam()
  if isSpectator() then return nil end
  return Spring.GetMyTeamID()
end

local function teamJson(teamID, allyTeam, isAI)
  local luaAI = Spring.GetTeamLuaAI(teamID)
  if luaAI == "" then luaAI = nil end
  local ai = (isAI or luaAI) and true or false
  local name
  if ai then
    local _, aiName = Spring.GetAIInfo(teamID)
    name = (type(aiName) == "string" and aiName ~= "" and aiName ~= "UNKNOWN") and aiName or luaAI
  else
    local _, leader = Spring.GetTeamInfo(teamID, false)
    if leader and leader >= 0 then name = Spring.GetPlayerInfo(leader, false) end
  end
  local r, g, b = Spring.GetTeamColor(teamID)
  return jsonObj({
    field("id", jsonNum(teamID)), field("ally_team", jsonNum(allyTeam)),
    field("color", jsonList({ jsonNum(r or 1), jsonNum(g or 1), jsonNum(b or 1) })),
    field("name", jsonStr(name or ("Team " .. teamID))), field("ai", jsonBool(ai)),
  })
end

local function sendHello()
  -- Where the alliances start (hello.ally_starts). The helpers are nested here because the main chunk of this
  -- widget is at Lua's limit of 200 local variables.
  local function inMap(x, z)
    return type(x) == "number" and type(z) == "number" and x >= 0 and z >= 0
      and x <= Game.mapSizeX and z <= Game.mapSizeZ
  end

  local function rect(x0, z0, x1, z1)
    return jsonList({ jsonNum(x0), jsonNum(z0), jsonNum(x1), jsonNum(z1) })
  end

  -- Bounds of the polygons of a Zero-K start box (GameRulesParams of start_boxes.lua), nil if unknown.
  local function boxBounds(box)
    local get = Spring.GetGameRulesParam
    local x0, z0, x1, z1 = math.huge, math.huge, -math.huge, -math.huge
    for i = 1, get("startbox_n_" .. box) or 0 do
      local suffix = box .. "_" .. i
      for j = 1, get("startbox_polygon_" .. suffix) or 0 do
        local x = get("startbox_polygon_x_" .. suffix .. "_" .. j)
        local z = get("startbox_polygon_z_" .. suffix .. "_" .. j)
        if inMap(x, z) then x0, z0, x1, z1 = math.min(x0, x), math.min(z0, z), math.max(x1, x), math.max(z1, z) end
      end
    end
    if x0 < x1 and z0 < z1 then return rect(x0, z0, x1, z1) end
  end

  -- One entry per alliance with a team besides Gaia: "origin" (Zero-K: mean of the recommended start points),
  -- "area" (bounds of that team's start box) and "start_box" (engine); each only if known.
  local function allyStarts(gaia)
    local list = {}
    for _, allyTeam in ipairs(Spring.GetAllyTeamList()) do
      local present, origin, area = false, nil, nil
      for _, teamID in ipairs(Spring.GetTeamList(allyTeam) or {}) do
        if teamID ~= gaia then
          present = true
          local x = Spring.GetTeamRulesParam(teamID, "allyteam_origin_x")
          local z = Spring.GetTeamRulesParam(teamID, "allyteam_origin_z")
          if inMap(x, z) and not (x == 0 and z == 0) then
            origin = jsonList({ jsonNum(x), jsonNum(z) })
            local box = Spring.GetTeamRulesParam(teamID, "start_box_id")
            if box then area = boxBounds(box) end
            break
          end
        end
      end
      if present then
        local fields = { field("ally_team", jsonNum(allyTeam)) }
        if origin then fields[#fields + 1] = field("origin", origin) end
        if area then fields[#fields + 1] = field("area", area) end
        local x0, z0, x1, z1 = Spring.GetAllyTeamStartBox(allyTeam)
        if inMap(x0, z0) and inMap(x1, z1) and x0 < x1 and z0 < z1 then
          fields[#fields + 1] = field("start_box", rect(x0, z0, x1, z1))
        end
        list[#list + 1] = jsonObj(fields)
      end
    end
    return jsonList(list)
  end

  local game = tostring(Game.gameName or "unknown")
  local version = Game.gameVersion
  if version and version ~= "" and not game:find(version, 1, true) then game = game .. " " .. version end
  local gaia = Spring.GetGaiaTeamID()
  local teams = {}
  for _, teamID in ipairs(Spring.GetTeamList()) do
    if teamID ~= gaia then
      local _, _, _, isAI, _, allyTeam = Spring.GetTeamInfo(teamID, false)
      teams[#teams + 1] = teamJson(teamID, allyTeam, isAI)
    end
  end
  local cell, cols, rows = sightGrid()
  queueLine(message("hello", {
    field("engine", jsonStr(Engine and ("Recoil " .. tostring(Engine.version)) or "Recoil")),
    field("game", jsonStr(game)),
    field("map", jsonStr(Game.mapName or "unknown")),
    field("map_size", jsonList({ jsonNum(Game.mapSizeX), jsonNum(Game.mapSizeZ) })),
    field("my_team", jsonNum(ownTeam() or -1)),
    field("my_ally_team", jsonNum(Spring.GetMyAllyTeamID())),
    field("spectator", jsonBool(isSpectator())),
    field("teams", jsonList(teams)),
    -- Engine setting, 200 is its registered default (ZK "Double-Click Attack-Move" reads it too).
    field("double_click_ms", jsonNum(Spring.GetConfigInt("DoubleClickTime", 200))),
    field("ally_starts", allyStarts(gaia)),
    field("sight_grid", jsonObj({
      field("cell", jsonNum(cell)), field("size", jsonList({ jsonNum(cols), jsonNum(rows) })),
    })),
    Info.hello(), -- nil without changed mod options; stays the last entry
  }))
end

---------------------------------------------------------------------------
-- Katalog
---------------------------------------------------------------------------

local function weaponDefsOf(ud)
  local list, seen = {}, {}
  for _, w in ipairs(ud.weapons or {}) do
    local wd = WeaponDefs[w.weaponDef]
    if wd and wd.type ~= "Shield" and not seen[wd.name] then
      seen[wd.name] = true
      list[#list + 1] = wd
    end
  end
  return list
end

-- Befehle, die der Typ annimmt; gilt fuer den Katalog und die Pruefung der Befehle.
local function ordersOf(ud)
  local orders = {}
  if ud.canMove then orders = { "move", "fight", "patrol" } end
  if ud.canAttack and #weaponDefsOf(ud) > 0 then orders[#orders + 1] = "attack" end
  orders[#orders + 1] = "stop"
  -- Fabriken sind Bauer, reparieren aber nicht: cmd_guard_remove naehme den Befehl an, ohne ihnen etwas zu geben.
  if (ud.canRepair or ud.isBuilder) and not ud.isFactory then orders[#orders + 1] = "repair" end
  return orders
end

local function contains(list, value)
  for i = 1, #list do
    if list[i] == value then return true end
  end
  return false
end

-- Modul-Varianten der Commander (Name_010) unterscheiden sich nur in Modulen und Schilden. Alle
-- Varianten sprengen die Kataloggrenze, deshalb stehen Katalog und Einheiten auf dem Grundtyp.
local function catalogDef(defID)
  local ud = UnitDefs[defID]
  if not ud or not ud.customParams.dynamic_comm then return ud end
  local base = ud.name:match("^(.-)_%d+$")
  return base and UnitDefNames[base] or ud
end

-- Die Commander (Grundtypen) und alles, was von ihnen aus erreichbar baubar ist. Die alten festen
-- Commander-Typen (commtype ohne dynamic_comm) bleiben aus demselben Grund draussen.
local function catalogTypes()
  local types, queue = {}, {}
  local function add(defID)
    if UnitDefs[defID] and not types[defID] then
      types[defID] = true
      queue[#queue + 1] = defID
    end
  end
  for defID = 1, #UnitDefs do
    if UnitDefs[defID].customParams.dynamic_comm then add(catalogDef(defID).id) end
  end
  local i = 1
  while i <= #queue do
    for _, option in ipairs(UnitDefs[queue[i]].buildOptions or {}) do add(option) end
    i = i + 1
  end
  return queue
end

-- Reiter und Rasterplatz aus der Konfiguration des Zero-K-Integral-Menues.
local function menuEntries(inCatalog)
  local economy, defence, special, factory, units
  local ok, err = pcall(function()
    factory, economy, defence, special, units =
      include("Configs/integral_menu_commands_processed.lua", nil, VFS.RAW_FIRST)
  end)
  if not ok or type(units) ~= "table" then
    Spring.Echo("ZKG Bridge: Menue-Konfiguration nicht ladbar: " .. tostring(err))
    return nil
  end
  local entries, taken = {}, {}
  local function put(cmdID, tab, pos, factoryName)
    local defID = type(cmdID) == "number" and -cmdID
    if not defID or not inCatalog[defID] or taken[defID] or not (pos.row and pos.col) then return end
    taken[defID] = true
    local fields = { field("tab", jsonStr(tab)), field("row", jsonNum(pos.row)), field("col", jsonNum(pos.col)) }
    if factoryName then fields[#fields + 1] = field("factory", jsonStr(factoryName)) end
    entries[#entries + 1] = field(UnitDefs[defID].name, jsonObj(fields))
  end
  for _, tab in ipairs({ { "economy", economy }, { "defence", defence }, { "special", special }, { "factory", factory } }) do
    for cmdID, pos in pairs(tab[2] or {}) do put(cmdID, tab[1], pos) end
  end
  -- Je Typ genau ein Eintrag: Fabriken vor ihren Ablegern (plates), sonst nach Name.
  local builders = {}
  for builderID in pairs(units) do
    if UnitDefs[builderID] then builders[#builders + 1] = builderID end
  end
  local function rank(defID)
    local ud = UnitDefs[defID]
    return (ud.customParams.child_of_factory and "1" or "0") .. ud.name
  end
  table.sort(builders, function(a, b) return rank(a) < rank(b) end)
  for _, builderID in ipairs(builders) do
    local ud = UnitDefs[builderID]
    for cmdID, pos in pairs(units[builderID]) do
      if ud.isFactory then
        put(cmdID, "units_factory", pos, ud.name)
      else
        put(cmdID, "units_mobile", pos)
      end
    end
  end
  return entries
end

-- Weapon data for the client (weapons.json) and for its range and aim previews. One table: the main chunk is at
-- Lua's limit of 200 locals.
local weapon = {}

-- Ranges above 32 elmos (shorter weapons are fake), as in ZK LuaUI/Widgets/unit_show_selected_range.lua.
function weapon.ranges(ud)
  local list = {}
  for _, w in ipairs(ud.weapons or {}) do
    local wd = WeaponDefs[w.weaponDef]
    local range = wd and (tonumber(wd.customParams.truerange) or wd.range)
    if range and range > 32 then list[#list + 1] = jsonNum(range) end
  end
  return #list > 0 and jsonList(list) or nil
end

-- Spread of the weapon that ZK LuaUI/Widgets/gui_attack_aoe.lua previews (SetupUnit, getWeaponInfo): the one
-- with the widest spread among the weapons that fire on an attack order. equipped: set of weapon numbers of a
-- commander, nil: all. Returns the JSON object or nil.
function weapon.aim(ud, equipped, boost, mult)
  local spread, best, bestSpray = 8, nil, 0
  for num, w in ipairs(ud.weapons or {}) do
    local wd = WeaponDefs[w.weaponDef]
    if wd and (not equipped or equipped[num]) then
      local cp = wd.customParams
      local aoe = tonumber(cp.gui_aoe) or wd.damageAreaOfEffect or 0
      local skip = (wd.manualFire and ud.canManualFire) or num == tonumber(ud.customParams.air_manual_fire_weapon)
        or wd.type == "Shield" or (cp.hidden and cp.hidden ~= "0") or (wd.interceptor and wd.interceptor ~= 0)
      local range, accuracy = wd.range or 0, wd.accuracy or 0
      if not skip and (aoe > spread or range * (accuracy + (wd.sprayAngle or 0)) > spread) then
        bestSpray = tonumber(cp.gui_sprayangle) or wd.sprayAngle or 0
        spread = math.max(aoe, range * (accuracy + bestSpray))
        best = wd
      end
    end
  end
  if not best then return nil end
  local cp = best.customParams
  local kind, scatter, rangeScatter, range = "direct", (best.accuracy or 0) + bestSpray, nil, best.range
  local turn = best.tracks and best.turnRate or 0
  local wobble = best.wobble or 0
  if (best.cylinderTargetting or 0) >= 100 then
    kind, range = "orbital", nil
  elseif best.type == "Cannon" then
    kind = "ballistic"
  elseif best.type == "MissileLauncher" and wobble > turn then
    kind = "wobble"
    scatter = (wobble - (best.turnRate or 0)) * (tonumber(cp.weaponvelocity) or 0) * 16
    if wobble > turn * 1.4 then rangeScatter = 8 * wobble - (best.turnRate or 0) else range = nil end
  elseif (best.type == "MissileLauncher" or best.type == "TorpedoLauncher") and best.tracks then
    kind, scatter, range = "tracking", 0, nil
  elseif best.type == "AircraftBomb" then
    kind, range = "dropped", nil
  elseif best.type == "StarburstLauncher" then
    kind, scatter = best.tracks and "tracking" or "cruise", 0
  elseif best.type == "Flame" or best.noExplode then
    kind, scatter = "noexplode", 0
  end
  local aoe = 0
  if cp.gui_aoe or not best.impactOnly then aoe = tonumber(cp.gui_aoe) or best.damageAreaOfEffect or 0 end
  range = tonumber(cp.gui_draw_range) or range
  if range then range = (range + (boost or 0)) * (mult or 1) end
  local fields = { field("kind", jsonStr(kind)), field("aoe", jsonNum(aoe)),
    field("scatter", string.format("%.5f", scatter)) }
  if rangeScatter then fields[#fields + 1] = field("range_scatter", string.format("%.5f", rangeScatter)) end
  if range then fields[#fields + 1] = field("range", jsonNum(range)) end
  return jsonObj(fields)
end

-- Catalog fields of a type for the previews. Commanders carry their weapons per unit (weapon.unit).
function weapon.catalog(ud, entry)
  if not ud.customParams.dynamic_comm then
    local ranges, aim = weapon.ranges(ud), weapon.aim(ud)
    if ranges then entry[#entry + 1] = field("weapon_ranges", ranges) end
    if aim then entry[#entry + 1] = field("aim", aim) end
  end
  -- Radius of the death explosion, then that of the upgraded type if it differs (ZK gui_blastradius.lua).
  local function explosion(def)
    local name = def and def.deathExplosion
    return name and WeaponDefNames[name:lower()]
  end
  local base = explosion(ud)
  local morph = explosion(ud.customParams.morphto and UnitDefNames[ud.customParams.morphto])
  local blast = {}
  if base then blast[1] = jsonNum(base.damageAreaOfEffect) end
  if base and morph and morph.id ~= base.id then blast[2] = jsonNum(morph.damageAreaOfEffect) end
  if #blast > 0 then entry[#entry + 1] = field("blast", jsonList(blast)) end
  -- Antinuke coverage or shield radius of the first weapon (ZK gui_defenserange.lua).
  local first = ud.weapons and ud.weapons[1] and WeaponDefs[ud.weapons[1].weaponDef]
  local cover = first and (tonumber(first.customParams.nuke_coverage)
    or (first.type == "Shield" and first.shieldRadius))
  if cover and cover > 0 then entry[#entry + 1] = field("coverage", jsonNum(cover)) end
end

-- Own unit: decloak radius while cloaked or waiting to cloak (ZK unit_decloak_range.lua), and the equipped
-- weapons of a commander.
function weapon.unit(id, ud, fields)
  local cloaked = Spring.GetUnitIsCloaked(id)
  if cloaked or Spring.GetUnitRulesParam(id, "wantcloak") == 1
      or Spring.GetUnitRulesParam(id, "areacloaked") == 1 then
    local radius = ud.decloakDistance
    for _, key in ipairs({ "comm_decloak_distance", "areacloaked_radius" }) do
      local value = Spring.GetUnitRulesParam(id, key)
      if value and value > 0 then radius = value end
    end
    if radius and radius > 0 then
      fields[#fields + 1] = field("cloak", jsonObj({ field("on", jsonBool(cloaked)),
        field("radius", jsonNum(radius)) }))
    end
  end
  if not ud.customParams.dynamic_comm then return end
  -- ud is the base type of the catalog; weapon numbers refer to the unit's own type.
  local own = UnitDefs[Spring.GetUnitDefID(id) or -1]
  if not own then return end
  local equipped, ranges = {}, {}
  for slot = 1, 2 do
    local num = Spring.GetUnitRulesParam(id, "comm_weapon_num_" .. slot)
    if num then
      if Spring.GetUnitRulesParam(id, "comm_weapon_manual_" .. slot) ~= 1 then equipped[num] = true end
      local range = Spring.GetUnitWeaponState(id, num, "range")
      if range and range > 32 then ranges[#ranges + 1] = jsonNum(range) end
    end
  end
  if #ranges > 0 then fields[#fields + 1] = field("weapon_ranges", jsonList(ranges)) end
  local aim = weapon.aim(own, equipped, Spring.GetUnitRulesParam(id, "comm_range_boost"),
    Spring.GetUnitRulesParam(id, "rangeMult"))
  if aim then fields[#fields + 1] = field("aim", aim) end
end

-- Build progress as sent: seven decimal places. The build ETA derives the time left from the change over 0.6 s,
-- which for long constructions is only around 0.0001.
function weapon.progress(value)
  return string.format("%.7f", math.max(0, math.min(1, value)))
end

-- Own and allied units: whole experience rank (ZK unit_rank_icons.lua, 1..10) and the fire and movement state
-- for the unit types whose state ZK unit_state_icons.lua shows.
function weapon.badges(id, ud, fields)
  local experience = Spring.GetUnitExperience(id)
  local rank = experience and math.min(10, math.floor(experience + 0.01)) or 0 -- 0.01 for float errors
  if rank >= 1 then fields[#fields + 1] = field("rank", jsonNum(rank)) end
  if not ud then return end
  local fire = ud.canAttack or ud.isFactory
  local move = (ud.canMove or ud.canPatrol) and (not ud.isBuilding or ud.isFactory)
  if not (fire or move) then return end
  local firestate, movestate = Spring.GetUnitStates(id, false)
  if fire and firestate and firestate >= 0 and firestate <= 2 then
    fields[#fields + 1] = field("firestate", jsonNum(firestate))
  end
  if move and movestate and movestate >= 0 and movestate <= 2 then
    fields[#fields + 1] = field("movestate", jsonNum(movestate))
  end
end

-- The unit types for which ZK gui_build_eta.lua shows the next missile; other types with a stockpile have none.
weapon.STOCKPILERS = { staticnuke = true, subtacmissile = true, shipcarrier = true }

-- Own and allied stockpiling units: progress of the next missile while one is wanted.
function weapon.stockpile(id, ud, fields)
  if not (ud and weapon.STOCKPILERS[ud.name]) then return end
  local _, wanted = Spring.GetUnitStockpile(id)
  if wanted and wanted > 0 then
    local progress = Spring.GetUnitRulesParam(id, "gadgetStockpile") or 0
    fields[#fields + 1] = field("stockpile", string.format("%.4f", math.max(0, math.min(1, progress))))
  end
end

function weapon.json(wd)
  local fields = { field("type", jsonStr(wd.type)), field("aoe", jsonNum(wd.damageAreaOfEffect or 0)) }
  local v = wd.visuals
  if v and v.colorR and v.colorG and v.colorB then
    fields[#fields + 1] = field("color", jsonList({ jsonNum(v.colorR), jsonNum(v.colorG), jsonNum(v.colorB) }))
  end
  return jsonObj(fields)
end

-- Je Sensor: Name im Protokoll, Feld der Spieldaten, Name bei Spring.GetUnitSensorRadius.
local SENSOR_FIELDS = { { "los", "sightDistance", "los" }, { "radar", "radarDistance", "radar" },
                        { "jammer", "radarDistanceJam", "radarJammer" }, { "sonar", "sonarDistance", "sonar" } }

-- Sensorreichweiten in Elmos laut Spieldaten; 0 entfaellt, ohne jeden Wert nil. Zweiter Wert: dieselben
-- Reichweiten als Tabelle.
local function sensorsJson(ud)
  local fields, ranges = {}, {}
  for _, sensor in ipairs(SENSOR_FIELDS) do
    local range = ud[sensor[2]]
    if type(range) == "number" and range > 0 then
      ranges[sensor[1]] = range
      fields[#fields + 1] = field(sensor[1], jsonNum(range))
    end
  end
  return #fields > 0 and jsonObj(fields) or nil, ranges
end

local function buildCatalog()
  local started = Spring.GetTimer()
  local ids = catalogTypes()
  local inCatalog, units, weapons, seenWeapons = {}, {}, {}, {}
  for _, defID in ipairs(ids) do
    inCatalog[defID] = true
    local ud = UnitDefs[defID]
    local options = {}
    for _, option in ipairs(ud.buildOptions or {}) do
      if UnitDefs[option] then options[#options + 1] = UnitDefs[option].name end
    end
    local names, listed = {}, {}
    for _, wd in ipairs(weaponDefsOf(ud)) do
      if not listed[wd.name] then
        listed[wd.name] = true
        names[#names + 1] = wd.name
      end
      if not seenWeapons[wd.name] then
        seenWeapons[wd.name] = true
        weapons[#weapons + 1] = field(wd.name, weapon.json(wd))
      end
    end
    local entry = {
      field("human", jsonStr(ud.humanName)),
      field("metal", jsonNum(ud.metalCost)),
      field("energy", jsonNum(ud.energyCost)),
      field("buildtime", jsonNum(ud.buildTime)),
      field("health", jsonNum(ud.health)),
      field("footprint", jsonList({ jsonNum(ud.xsize * 8), jsonNum(ud.zsize * 8) })),
      field("mobile", jsonBool((ud.speed or 0) > 0)),
      field("builder", jsonBool(ud.isBuilder)),
      field("factory", jsonBool(ud.isFactory)),
      field("extractor", jsonBool(ud.customParams.ismex or (ud.extractsMetal or 0) > 0)),
      field("build_range", jsonNum(ud.isBuilder and ud.buildDistance or 0)),
      field("build_options", jsonStrList(options)),
      field("orders", jsonStrList(ordersOf(ud))),
      field("weapons", jsonStrList(names)),
    }
    if ud.floatOnWater then entry[#entry + 1] = field("floats", jsonBool(true)) end
    local sensors, ranges = sensorsJson(ud)
    catalogSensors[ud.name] = ranges
    if sensors then entry[#entry + 1] = field("sensors", sensors) end
    -- Fuer Auswahlregeln: Rang wie ZK (LuaUI/Configs/selection_rank.lua:6-18), Commander, Flugzeug, Transporter.
    local rank = tonumber(ud.customParams.selection_rank)
    if not rank then
      if ud.isImmobile and not ud.isFactory then
        rank = 1
      elseif (ud.isMobileBuilder or ud.isFactory) and not ud.customParams.commtype then
        rank = 2
      else
        rank = 3
      end
    end
    entry[#entry + 1] = field("rank", jsonNum(math.max(0, math.min(3, math.floor(rank)))))
    entry[#entry + 1] = field("commander", jsonBool(ud.customParams.commtype or ud.customParams.dynamic_comm))
    entry[#entry + 1] = field("aircraft", jsonBool(ud.canFly))
    entry[#entry + 1] = field("transport", jsonBool(ud.isTransport))
    -- Voreingestellter Bauabstand (ZK "Persistent Build Spacing"); auch 0 zaehlt.
    local spacing = tonumber(ud.customParams.default_spacing)
    if spacing and spacing >= 0 then entry[#entry + 1] = field("default_spacing", jsonNum(math.floor(spacing))) end
    -- Jump jets (LuaRules/Configs/jump_defs.lua): range and arc height for the client's jump arc.
    local jumpRange, jumpHeight = tonumber(ud.customParams.jump_range), tonumber(ud.customParams.jump_height)
    if ud.customParams.canjump == "1" and jumpRange and jumpHeight then
      entry[#entry + 1] = field("jump", jsonObj({ field("range", jsonNum(jumpRange)),
        field("height", jsonNum(jumpHeight)) }))
    end
    weapon.catalog(ud, entry)
    units[#units + 1] = field(ud.name, jsonObj(entry))
  end
  local fields = { field("units", jsonObj(units)), field("weapons", jsonObj(weapons)) }
  local menu = menuEntries(inCatalog)
  if menu then fields[#fields + 1] = field("menu", jsonObj(menu)) end
  local line = message("catalog", fields)
  if #line >= CATALOG_LIMIT and menu then
    fields[#fields] = nil
    line = message("catalog", fields)
  end
  Spring.Echo(string.format("ZKG Bridge: Katalog %d Bytes, %d Typen, %d Menueplaetze, %.0f ms",
    #line, #ids, menu and #menu or 0, 1000 * Spring.DiffTimers(Spring.GetTimer(), started)))
  return line
end

local function sendCatalog()
  catalogCache = catalogCache or buildCatalog()
  queueLine(catalogCache)
  catalogSent = true
end

---------------------------------------------------------------------------
-- Laufzeit-Sensorwerte eigener und verbuendeter Einheiten
---------------------------------------------------------------------------

-- Werte, die vom Katalogeintrag des gemeldeten Typs abweichen (ohne Eintrag oder Sensor gilt 0), oder
-- nil. Die Engine fuehrt ganze Elmos: ein Unterschied unter 1 ist keine Abweichung.
local function sensorDeviation(id)
  local defID = Spring.GetUnitDefID(id)
  if not (defID and UnitDefs[defID]) then return nil end
  local name = catalogDef(defID).name
  local ranges = catalogSensors[name] or {}
  local fields = {}
  for _, sensor in ipairs(SENSOR_FIELDS) do
    local value = Spring.GetUnitSensorRadius(id, sensor[3])
    if value and math.abs(value - (ranges[sensor[1]] or 0)) >= 1 then
      fields[#fields + 1] = field(sensor[1], jsonNum(value))
    end
  end
  if #fields == 0 then return nil end
  return { def = name, json = jsonObj(fields) }
end

-- Zeitgeteilt wie das Sichtgitter. Die naechste Runde beginnt fruehestens Tuning.SENSOR_INTERVAL nach dem Ende
-- der vorigen: so wird keine Einheit oefter als einmal je Intervall abgefragt. Liefert die Zeit.
local function sampleSensors(dt)
  if not sensing.queue then
    sensing.wait = sensing.wait + dt
    if sensing.wait < Tuning.SENSOR_INTERVAL or #sensing.allied == 0 then return 0 end
    sensing.queue, sensing.index, sensing.found = sensing.allied, 1, {}
  end
  local clock = Spring.GetTimerMicros or Spring.GetTimer
  local started, used, done = clock(), 0, 0
  repeat
    local id = sensing.queue[sensing.index]
    local entry = sensorDeviation(id)
    sensing.values[id], sensing.found[id] = entry, entry
    sensing.index, done = sensing.index + 1, done + 1
    used = Spring.DiffTimers(clock(), started, false, Spring.GetTimerMicros and true or false)
  until sensing.index > #sensing.queue or used + used / done > Tuning.SENSOR_BUDGET
  sensing.time, sensing.longest = sensing.time + used, math.max(sensing.longest, used)
  if sensing.index > #sensing.queue then
    sensing.passes, sensing.units = sensing.passes + 1, sensing.units + #sensing.queue
    if sensing.passes == Tuning.SENSOR_REPORT then
      local deviating = 0
      for _ in pairs(sensing.found) do deviating = deviating + 1 end
      Spring.Echo(string.format(
        "ZKG Bridge: Sensoren %.0f Einheiten je Runde, zuletzt %d abweichend: %.3f ms je Runde, "
        .. "laengstes Update %.3f ms, mit Sichtgitter %.3f ms", sensing.units / sensing.passes, deviating,
        1000 * sensing.time / sensing.passes, 1000 * sensing.longest, 1000 * sensing.together))
    end
    -- Nur der Stand dieser Runde bleibt: nicht mehr abgefragte Einheiten fallen heraus.
    sensing.values, sensing.queue, sensing.found, sensing.wait = sensing.found, nil, nil, 0
  end
  return used
end

---------------------------------------------------------------------------
-- Metallpunkte und Spielzustand
---------------------------------------------------------------------------

-- BEGIN MARKS
-- World marks of three Zero-K widgets: geothermal spots (gui_highlight_geos.lua), predicted impacts of allied
-- missiles (gui_missile_impacts.lua) and the sudden death circle (gui_sudden_death.lua).
local Marks = { MAX_MISSILES = 128, MAX_GEOS = 256, FADE = 12, missiles = {}, count = 0 }

function Marks.geos()
  local list = {}
  for _, id in ipairs(Spring.GetAllFeatures()) do
    local def = FeatureDefs[Spring.GetFeatureDefID(id) or false]
    if def and def.geoThermal and #list < Marks.MAX_GEOS then
      local x, y, z = Spring.GetFeaturePosition(id)
      if isFinite(x) and isFinite(y) and isFinite(z) then list[#list + 1] = jsonPos(x, y, z) end
    end
  end
  return jsonList(list)
end

-- The gadget unit_missilewarn.lua calls this for allied missiles only (spectators with full view: for all).
function Marks.fired(id, defID, x, y, z, impact, target)
  local def = defID and WeaponDefs[defID]
  if not def or not (isFinite(x) and isFinite(y) and isFinite(z) and isFinite(impact)) then return end
  if not Marks.missiles[id] then
    if Marks.count >= Marks.MAX_MISSILES then return end
    Marks.count = Marks.count + 1
  end
  local frame = Spring.GetGameFrame()
  impact = math.max(frame + 5, impact)
  target = target or nil -- the gadget passes false for a missile that is not homing
  Marks.missiles[id] = { def = def.name, aoe = def.damageAreaOfEffect, x = x, y = y, z = z,
    fire = frame, impact = impact, die = impact + Marks.FADE, target = target }
end

function Marks.destroyed(id)
  local m = Marks.missiles[id]
  if m then
    m.die = math.min(Spring.GetGameFrame() + Marks.FADE, m.die)
    m.dead = true
  end
end

-- Value of snapshot.missiles, nil without a missile. A homing missile follows its target while the engine tells
-- this player where it is.
function Marks.take(frame)
  local ids = {}
  for id, m in pairs(Marks.missiles) do
    if frame >= m.die then
      Marks.missiles[id] = nil
      Marks.count = Marks.count - 1
    else
      ids[#ids + 1] = id
    end
  end
  if #ids == 0 then return nil end
  table.sort(ids)
  local list = {}
  for i, id in ipairs(ids) do
    local m = Marks.missiles[id]
    if m.target and not m.dead then
      local x, y, z = Spring.GetUnitPosition(m.target)
      if x and y and z then m.x, m.y, m.z = x, y, z end
    end
    list[i] = jsonObj({ field("id", jsonNum(id)), field("def", jsonStr(m.def)), field("aoe", jsonNum(m.aoe)),
      field("pos", jsonPos(m.x, m.y, m.z)), field("fire", jsonNum(m.fire)), field("impact", jsonNum(m.impact)),
      field("die", jsonNum(m.die)), field("homing", jsonBool(m.target ~= nil)) })
  end
  return jsonList(list)
end

-- Value of snapshot.sudden_death, nil in a game without sudden death.
function Marks.suddenDeath()
  local param = Spring.GetGameRulesParam
  local frames = param("suddenDeathFrames")
  local x, z, start = param("suddenDeathOriginX"), param("suddenDeathOriginZ"), param("suddenDeathStartDistance")
  if not (isFinite(frames) and isFinite(x) and isFinite(z) and isFinite(start)) then return nil end
  local fields = { field("frames", jsonNum(frames)), field("origin", jsonList({ jsonNum(x), jsonNum(z) })),
    field("start", jsonNum(start)) }
  local radius, progress = param("suddenDeathRadius"), param("suddenDeathProgress")
  if isFinite(radius) then fields[#fields + 1] = field("radius", jsonNum(radius)) end
  if isFinite(progress) then fields[#fields + 1] = field("progress", jsonNum(progress)) end
  return jsonObj(fields)
end

function Marks.addTo(fields, frame)
  local missiles, death = Marks.take(frame), Marks.suddenDeath()
  if missiles then fields[#fields + 1] = field("missiles", missiles) end
  if death then fields[#fields + 1] = field("sudden_death", death) end
end

--- A failure of a mark must not remove the widget.
function Marks.guarded(name, ...)
  local ok, err = pcall(Marks[name], ...)
  if not ok and not Marks.failed then
    Marks.failed = true
    Spring.Echo("ZKG Bridge: marks " .. name .. " error: " .. tostring(err))
  end
  if ok then return err end
end
-- END MARKS

-- Liefert nil, solange die Game-Rules-Params noch fehlen.
local function buildMexSpots()
  local count = Spring.GetGameRulesParam("mex_count")
  if not count then return nil end
  local spots = {}
  for i = 1, count do -- -1: Metall ueberall, also keine Punkte
    local x, y = Spring.GetGameRulesParam("mex_x" .. i), Spring.GetGameRulesParam("mex_y" .. i)
    local z, metal = Spring.GetGameRulesParam("mex_z" .. i), Spring.GetGameRulesParam("mex_metal" .. i)
    if not (x and y and z and metal) then return nil end
    spots[i] = jsonList({ jsonNum(x), jsonNum(y), jsonNum(z), jsonNum(metal) })
  end
  return message("mex_spots", { field("spots", jsonList(spots)),
    field("geos", Marks.guarded("geos") or jsonList({})) })
end

local function sendMexSpots()
  mexCache = mexCache or buildMexSpots()
  if mexCache and connected then
    queueLine(mexCache)
    mexSent = true
  end
end

local function isOver() return winners ~= nil or (Spring.IsGameOver() and true or false) end

local function phase()
  if isOver() then return "over" end
  return Spring.GetGameFrame() > 0 and "running" or "pregame"
end

-- game.havens: retreat zones, which ZK cmd_retreat.lua keeps as allied team rules params; the own alliance,
-- as a spectator all teams; the own team first, so that the limit of 64 never drops its zones. nil without any.
local function havenField()
  local teams = isSpectator() and Spring.GetTeamList() or Spring.GetTeamList(Spring.GetMyAllyTeamID())
  local zones, own = {}, ownTeam()
  if teams and own then
    table.sort(teams, function(a, b)
      if (a == own) ~= (b == own) then return a == own end
      return a < b
    end)
  end
  for _, teamID in ipairs(teams or {}) do
    for i = 1, Spring.GetTeamRulesParam(teamID, "haven_count") or 0 do
      local x = Spring.GetTeamRulesParam(teamID, "haven_x" .. i)
      local z = Spring.GetTeamRulesParam(teamID, "haven_z" .. i)
      if x and z and #zones < 64 then
        zones[#zones + 1] = jsonObj({ field("team", jsonNum(teamID)), field("pos", jsonList({ jsonNum(x), jsonNum(z) })) })
      end
    end
  end
  if #zones == 0 then return nil end
  local radius = Spring.GetGameRulesParam("retreatZoneRadius") or 160
  return jsonObj({ field("radius", jsonNum(radius)), field("zones", jsonList(zones)) })
end

-- Ferry routes and Newton firezones live in locals of the Zero-K widgets "Ferry Points" (cmd_ferry_points.lua)
-- and "Newton Firezone" (cmd_newton_firezone.lua), which draw them in the engine window only. The bridge reads
-- those locals through debug.getupvalue of the widget's DrawWorld and changes nothing. One table (200 locals).
local ZkState = { FERRY = 11000, FIREZONE = 10283, STOP_FIREZONE = 10284,
  ROUTES = 32, POINTS = 64, ZONES = 32, NEWTONS = 64, LANDINGS = 32, failed = {} }

-- Build helpers of the client's build command (PROTOCOL.md "build"). Order IDs: LuaRules/Configs/customcmds.lua.
ZkState.CMD_LEVEL, ZkState.CMD_TERRAFORM, ZkState.MAX_HEIGHT = 39736, 39801, 10000
ZkState.starts, ZkState.started = {}, {} -- ZK unit_building_starter.lua: "buildings" and "toClear"

-- ZK unit_building_starter.lua CommandNotify: a build order with the key held is remembered, one without it
-- forgets the same spot.
function ZkState.noteBuild(x, z, startOnly)
  if startOnly then
    ZkState.starts[#ZkState.starts + 1] = { x = x, z = z }
    return
  end
  for i = #ZkState.starts, 1, -1 do
    if ZkState.starts[i].x == x and ZkState.starts[i].z == z then table.remove(ZkState.starts, i) end
  end
end

function ZkState.unitCreated(unitID, unitTeam)
  if unitTeam ~= Spring.GetMyTeamID() then return end
  local x, _, z = Spring.GetUnitPosition(unitID)
  if not x then return end
  for _, spot in ipairs(ZkState.starts) do
    if math.abs(spot.x - x) < 16 and math.abs(spot.z - z) < 16 then
      spot.unit = unitID
      ZkState.started[#ZkState.started + 1] = { unit = unitID, x = x, z = z }
      return
    end
  end
end

-- ZK UnitFinished and UnitDestroyed: any such unit drops every spot where a construction has appeared.
function ZkState.dropStarted()
  for i = #ZkState.starts, 1, -1 do
    if ZkState.starts[i].unit then table.remove(ZkState.starts, i) end
  end
end

-- Once the construction has more than 3 health, own units building there lose that order.
function ZkState.removeStarted(frame)
  if frame % 2 ~= 1 or #ZkState.started == 0 then return end
  local rest = {}
  for _, entry in ipairs(ZkState.started) do
    local health = Spring.GetUnitHealth(entry.unit)
    if health and health > 3 then
      for _, unitID in ipairs(Spring.GetTeamUnits(Spring.GetMyTeamID()) or {}) do
        local cmd, _, tag, x, _, z = Spring.GetUnitCurrentCommand(unitID)
        if cmd and cmd < 0 and x and math.abs(x - entry.x) < 16 and math.abs(z - entry.z) < 16 then
          Spring.GiveOrderToUnit(unitID, CMD.REMOVE, { tag }, 0)
        end
      end
    else
      rest[#rest + 1] = entry
    end
  end
  ZkState.started = rest
end

-- ZK gui_persistent_build_height.lua: level to terraform to for a build at x, z with the chosen height, nil if
-- the building is placed as usual (height 0 on land where the engine's build test says "buildable").
function ZkState.buildLevel(def, x, z, facing, height)
  local ground = Spring.GetGroundHeight(x, z)
  local floating = def.floatOnWater and ground < 0
  if not floating and height == 0 and Spring.TestBuildOrder(def.id, x, 0, z, facing) == 2 then return nil end
  local level
  if def.customParams.metal_extractor_mult then
    level = (ground < 0 and height == 0) and 2 or math.max(ground, 0) + height
  elseif floating then
    level = height == 0 and 2 or height
  else
    level = ground + height
  end
  return math.max(level, -(def.maxWaterDepth or 0))
end

-- ZK SendCommand: the terraform order to the game rules, then "level" and the building inserted into the queues of
-- the selected constructors (WG.CommandInsert reads the engine selection). Not offered to CommandNotify, as in ZK.
function ZkState.terraform(def, x, z, facing, level, units, queue)
  local half = { def.xsize * 4, def.zsize * 4 }
  if facing % 2 == 1 then half[1], half[2] = half[2], half[1] end
  local sx, sz = half[1] - 0.1, half[2] - 0.1
  local tag = WG.Terraform_GetNextTag()
  local params = { 1, Spring.GetUnitTeam(units[1]) or Spring.GetMyTeamID(), x, z, tag, 1, level, 5, #units, 0,
    x + sx, z + sz, x + sx, z - sz, x - sx, z - sz, x - sx, z + sz, x + sx, z + sz }
  for _, unitID in ipairs(units) do params[#params + 1] = unitID end
  local first = units[1]
  Spring.GiveOrderToUnit(first, ZkState.CMD_TERRAFORM, params, 0)
  local options = { coded = queue and CMD.OPT_SHIFT or 0, shift = queue or nil }
  local ground = Spring.GetGroundHeight(x, z)
  WG.CommandInsert(ZkState.CMD_LEVEL, { x, ground, z, tag }, options)
  WG.CommandInsert(-def.id, { x, ground, z, facing }, options, 1)
end

function ZkState.widget(name)
  return widgetHandler.FindWidget and widgetHandler:FindWidget(name) or nil
end

-- Upvalues of DrawWorld by name; nil without the widget. The widget handler of Zero-K replaces each call-in by a
-- wrapper which holds the widget's own function as the upvalue "func".
function ZkState.locals(name)
  local widget = ZkState.widget(name)
  if not (widget and widget.DrawWorld and debug and debug.getupvalue) then return nil end
  local function upvalues(func)
    local values = {}
    for i = 1, 60 do
      local key, value = debug.getupvalue(func, i)
      if not key then break end
      values[key] = value
    end
    return values
  end
  local values = upvalues(widget.DrawWorld)
  if values.funcName and type(values.func) == "function" then return upvalues(values.func) end
  return values
end

function ZkState.spot(x, z) return jsonList({ jsonNum(x), jsonNum(z) }) end

function ZkState.path(route)
  local list = { ZkState.spot(route.start.x, route.start.z) }
  for i = 1, math.min(route.pointcount, ZkState.POINTS) do
    list[#list + 1] = ZkState.spot(route.points[i].x, route.points[i].z)
  end
  if route.finish then list[#list + 1] = ZkState.spot(route.finish.x, route.finish.z) end
  return jsonList(list)
end

-- game.ferry: finished routes, the route being placed and the point being moved; nil without any.
function ZkState.ferry()
  local v = ZkState.locals("Ferry Points")
  if not (v and v.ferryRoutes) then return nil end
  local routes, fields = {}, {}
  for i = 1, math.min(v.ferryRoutes.count, ZkState.ROUTES) do
    local route = v.ferryRoutes.route[i]
    routes[i] = jsonObj({ field("path", ZkState.path(route)), field("transports", jsonNum(route.transportCount)) })
  end
  if #routes > 0 then fields[1] = field("routes", jsonList(routes)) end
  if v.placedRoute then
    fields[#fields + 1] = field("pending", jsonObj({ field("path", ZkState.path(v.placedRoute)) }))
  end
  if v.movingPoint and v.movingPointNeighbours then
    local links = {}
    for i = 1, 2 do
      local p = v.movingPointNeighbours[i]
      if p then links[#links + 1] = ZkState.spot(p.x, p.z) end
    end
    fields[#fields + 1] = field("moving", jsonObj({ field("links", jsonList(links)),
      field("start", jsonBool(v.movingPoint.index == 0)) }))
  end
  if #fields == 0 then return nil end
  return jsonObj(fields)
end

-- game.firezones: rectangles with their Newtons and the predicted landing points; nil without any.
function ZkState.firezones()
  local v = ZkState.locals("Newton Firezone")
  if not v then return nil end
  local zones, landings, ids, fields = {}, {}, {}, {}
  for i = 1, math.min(v.groups and v.groups.count or 0, ZkState.ZONES) do
    local group = v.groups.data[i]
    local p, c, newtons = group.points, group.color, {}
    for k = 1, math.min(group.newtons.count, ZkState.NEWTONS) do newtons[k] = jsonNum(group.newtons.data[k]) end
    zones[i] = jsonObj({ field("rect", jsonList({ jsonNum(p.x), jsonNum(p.z), jsonNum(p.x2), jsonNum(p.z2) })),
      field("color", jsonList({ jsonNum(math.min(c[1], 1)), jsonNum(math.min(c[2], 1)), jsonNum(math.min(c[3], 1)) })),
      field("newtons", jsonList(newtons)) })
  end
  for unitID in pairs(v.victimLandingLocation or {}) do ids[#ids + 1] = unitID end
  table.sort(ids) -- stable order: game is sent on change only
  for i = 1, math.min(#ids, ZkState.LANDINGS) do
    local p = v.victimLandingLocation[ids[i]]
    -- A diverging prediction of the widget gives no finite point.
    if p[1] == p[1] and p[3] == p[3] and math.abs(p[1]) < 1e6 and math.abs(p[3]) < 1e6 then
      landings[#landings + 1] = ZkState.spot(math.floor(p[1]), math.floor(p[3]))
    end
  end
  if #zones > 0 then fields[1] = field("zones", jsonList(zones)) end
  if #landings > 0 then fields[#fields + 1] = field("landings", jsonList(landings)) end
  if #fields == 0 then return nil end
  return jsonObj(fields)
end

-- A change of the widgets' internals must not stop game messages: logged once, the field is left out.
function ZkState.read(name)
  local ok, result = pcall(ZkState[name])
  if ok then return result end
  if not ZkState.failed[name] then
    ZkState.failed[name] = true
    Spring.Echo("ZKG Bridge: " .. name .. " not readable: " .. tostring(result))
  end
  return nil
end

-- game on every change of phase, pause, speed, retreat zones, ferry routes, firezones, nuke warning or end of
-- the match.
local function updateGame()
  local now = phase()
  local speed, _, paused = Spring.GetGameSpeed()
  local start = now == "pregame" and startField or nil
  local havens = havenField()
  local ferry, firezones = ZkState.read("ferry"), ZkState.read("firezones")
  -- Set by the Zero-K gadget "unit_gamerules_events" after any nuke launch, without who or where.
  local nuke = Spring.GetGameRulesParam("recentNukeLaunch") == 1
  local key = table.concat({ now, tostring(paused), tostring(speed), tostring(winners ~= nil), start or "", havens or "",
    ferry or "", firezones or "", tostring(nuke) }, "|")
  if key == lastGame then return end
  lastGame = key
  local fields = {
    field("frame", jsonNum(math.max(0, Spring.GetGameFrame()))),
    field("phase", jsonStr(now)),
    field("paused", jsonBool(paused)),
    field("speed", jsonNum(speed or 1)),
  }
  if start then fields[#fields + 1] = field("start", start) end
  if havens then fields[#fields + 1] = field("havens", havens) end
  if ferry then fields[#fields + 1] = field("ferry", ferry) end
  if firezones then fields[#fields + 1] = field("firezones", firezones) end
  if nuke then fields[#fields + 1] = field("nuke_warning", jsonBool(true)) end
  if winners then
    local list, set = {}, {}
    for _, allyTeam in ipairs(winners) do
      list[#list + 1] = jsonNum(allyTeam)
      set[allyTeam] = true
    end
    fields[#fields + 1] = field("winners", jsonList(list))
    if #list > 0 then
      local gaiaAlly = select(6, Spring.GetTeamInfo(Spring.GetGaiaTeamID(), false))
      local result = set[gaiaAlly] and "draw" or (set[Spring.GetMyAllyTeamID()] and "won" or "lost")
      fields[#fields + 1] = field("result", jsonStr(result))
    end
  end
  queueLine(message("game", fields))
end

local updateCommanders                -- Abschnitt "Commanderwahl"
local updateStartbox                  -- Abschnitt "Startposition"

local function greet()
  sendHello()
  updateGame()
  sendCatalog()
  updateCommanders()
  updateStartbox()
  sendMexSpots()
end

---------------------------------------------------------------------------
-- Einheiten
---------------------------------------------------------------------------

-- own, ally, enemy, radar oder nil (nicht sichtbar). Zuschauer sehen nach der Allianz,
-- aber kein Radar: mit Vollsicht liefert die Engine dort die wahre statt der Radarposition.
local function visibilityOf(id, myTeam, myAllyTeam)
  if myTeam and Spring.GetUnitTeam(id) == myTeam then return "own" end
  if Spring.GetUnitAllyTeam(id) == myAllyTeam then return "ally" end
  local los = Spring.GetUnitLosState(id, myAllyTeam)
  if not los then return nil end
  if los.los then return "enemy" end
  if los.radar and myTeam then return "radar", los.typed end
  return nil
end

-- Bauwarteschlange in Reihenfolge, gleiche Nachbarn zusammengefasst.
local function queueJson(id)
  local merged = {}
  for _, entry in ipairs(Spring.GetFullBuildQueue(id) or {}) do
    for defID, count in pairs(entry) do
      local ud = type(defID) == "number" and UnitDefs[defID]
      if ud then
        local last = merged[#merged]
        if last and last.def == ud.name then
          last.count = last.count + count
        else
          merged[#merged + 1] = { def = ud.name, count = count }
        end
      end
    end
  end
  local items = {}
  for i, e in ipairs(merged) do
    items[i] = jsonObj({ field("def", jsonStr(e.def)), field("count", jsonNum(e.count)) })
  end
  return jsonList(items)
end

local JUMP = { CMD = 38521, MAX_QUEUE = 128 } -- CMD: LuaRules/Configs/customcmds.lua

-- Targets {x, z} of the jump commands in the unit's command queue, in order: the client's jump marks follow it (a
-- landing may miss the target widely, a refused target never gets here). nil if the queue is too long to read.
local function jumpsJson(id)
  local list = {}
  for i = 1, JUMP.MAX_QUEUE + 1 do
    local cmdID, _, _, x, _, z = Spring.GetUnitCurrentCommand(id, i)
    if not cmdID then return jsonList(list) end
    if cmdID == JUMP.CMD and x and z then list[#list + 1] = jsonList({ jsonNum(x), jsonNum(z) }) end
  end
  return nil
end

local function unitJson(id, visibility, typed)
  local x, y, z = Spring.GetUnitPosition(id)
  if not x then return nil end
  local radar = visibility == "radar"
  local defName, team, dir = "", -1, 0
  local ud = nil
  -- Radar-Kontakte: Typ nur, wenn die Engine ihn kennt; Team und Richtung gibt nur Sicht preis.
  if not radar or typed then
    local defID = Spring.GetUnitDefID(id)
    ud = defID and UnitDefs[defID]
    if ud then defName = catalogDef(defID).name end
  end
  if not radar then
    team = Spring.GetUnitTeam(id) or -1
    local fx, _, fz = Spring.GetUnitDirection(id)
    if fx then dir = math.atan2(fx, fz) end
  end
  local fields = {
    field("id", jsonNum(id)), field("defid", jsonStr(defName)), field("team", jsonNum(team)),
    field("pos", jsonPos(x, y, z)), field("dir", string.format("%.3f", dir)),
    field("visibility", jsonStr(visibility)),
  }
  -- Sichtregel: Laufzeit-Sensorwerte verrieten Module und Boni, deshalb nur eigene und verbuendete.
  if visibility == "own" or visibility == "ally" then
    sensing.allied[#sensing.allied + 1] = id
    local seen = sensing.values[id]
    if seen and seen.def == defName then fields[#fields + 1] = field("sensors", seen.json) end
  end
  if not radar then
    local health, maxHealth, _, _, build = Spring.GetUnitHealth(id)
    -- Verborgener Schaden: auch dann weglassen, wenn die Engine ihn liefert (Zuschauer).
    local hidden = visibility == "enemy" and (not ud or ud.hideDamage)
    if health and maxHealth and maxHealth > 0 and not hidden then
      fields[#fields + 1] = field("hp", string.format("%.2f", math.max(0, math.min(1, health / maxHealth))))
    end
    if build and build < 1 then
      fields[#fields + 1] = field("build", weapon.progress(build))
    end
    if visibility == "own" and ud and ud.isFactory then
      fields[#fields + 1] = field("queue", queueJson(id))
      local target = not (build and build < 1) and Spring.GetUnitIsBuilding(id)
      local targetDef = target and UnitDefs[Spring.GetUnitDefID(target) or -1]
      if targetDef then
        local progress = select(5, Spring.GetUnitHealth(target))
        fields[#fields + 1] = field("producing", jsonObj({
          field("def", jsonStr(targetDef.name)),
          field("build", weapon.progress(progress or 0)),
        }))
      end
    end
    if (visibility == "own" or visibility == "ally") and not (build and build < 1) then
      weapon.stockpile(id, ud, fields)
    end
    if visibility == "own" or visibility == "ally" then weapon.badges(id, ud, fields) end
    if visibility == "own" then
      if ud then weapon.unit(id, ud, fields) end
      -- Kontrollgruppe der Engine und Untaetigkeit (fertig, kein Befehl; Fabriken: nichts in der Bauschlange).
      local group = Spring.GetUnitGroup(id)
      if group and group >= 0 and group <= 9 then fields[#fields + 1] = field("group", jsonNum(group)) end
      if not (build and build < 1) then
        local idle
        if ud and ud.isFactory then
          idle = #(Spring.GetFullBuildQueue(id) or {}) == 0
        else
          idle = Spring.GetUnitCommandCount(id) == 0
        end
        if idle then fields[#fields + 1] = field("idle", jsonBool(true)) end
      end
      if ud and ud.customParams.canjump == "1" then
        local jumps = jumpsJson(id)
        if jumps then fields[#fields + 1] = field("jumps", jumps) end
      end
    end
  end
  return jsonObj(fields)
end

local function collectUnits()
  local list = {}
  local myTeam = ownTeam()
  local myAllyTeam = Spring.GetMyAllyTeamID()
  sensing.allied = {} -- neu je Snapshot; eine laufende Abfragerunde behaelt ihre Liste
  for _, id in ipairs(Spring.GetAllUnits() or {}) do
    if not Spring.GetUnitIsDead(id) then
      local visibility, typed = visibilityOf(id, myTeam, myAllyTeam)
      local json = visibility and unitJson(id, visibility, typed)
      if json then list[#list + 1] = { id = id, json = json } end
    end
  end
  return list
end

local function loadHiddenStorage()
  local env = { Game = Game } -- die Datei liest Game.gameSpeed
  pcall(VFS.Include, "LuaRules/Configs/constants.lua", env, VFS.ZIP)
  return tonumber(env.HIDDEN_STORAGE) or 0
end

local function resourceJson(team, kind)
  local current, storage, pull, income, expense = Spring.GetTeamResources(team, kind)
  if not current then return nil end
  -- Zero-K haelt je Rohstoff einen versteckten Speicher; das Spielfenster zieht ihn ab.
  hiddenStorage = hiddenStorage or loadHiddenStorage()
  storage = math.max(0, storage - hiddenStorage)
  return jsonObj({
    field("current", jsonNum(math.min(current, storage))), field("storage", jsonNum(storage)),
    field("income", jsonNum(income)), field("expense", jsonNum(expense)), field("pull", jsonNum(pull)),
  })
end

function Features.drawable(model)
  for _, word in ipairs(Features.WORDS) do
    if model:find(word) then return true end
  end
  return false
end

-- GetAllFeatures follows the read access of the widget: with full view (spectator, eliminated player) it holds
-- everything. Then apply the rule of the engine for the own alliance (Zero-K featureVisibility = 1: Gaia
-- features always, all others only in line of sight). nil: the engine list is already filtered.
function Features.filter()
  local spectator, fullView = Spring.GetSpectatingState()
  if not (spectator or fullView) then return nil end
  local allyTeam = Spring.GetMyAllyTeamID()
  local gaia = select(6, Spring.GetTeamInfo(Spring.GetGaiaTeamID(), false))
  return function(id)
    if Spring.GetFeatureAllyTeam(id) == gaia then return true end
    local x, y, z = Spring.GetFeaturePosition(id)
    return isFinite(x) and isFinite(y) and isFinite(z) and Spring.IsPosInLos(x, y, z, allyTeam) == true
  end
end

-- {model name without folder and suffix, footprint in elmos, plain} per feature def; false: not reported.
function Features.def(defID)
  local known = Features.defs[defID]
  if known == nil then
    local fd = FeatureDefs[defID]
    local model = fd and type(fd.modelname) == "string" and fd.modelname:lower():match("([^/\\]+)$")
    model = model and model:gsub("%.%w+$", "")
    known = false
    if model and not fd.geoThermal then
      local drawn = Features.drawable(model)
      if drawn or (fd.metal or 0) > 0 or (fd.energy or 0) > 0 then
        known = { jsonStr(model), jsonNum(8 * math.max(fd.xsize or 2, fd.zsize or 2)), not drawn }
      end
    end
    Features.defs[defID] = known
  end
  return known
end

-- "metal,energy" the feature holds now, nil if the engine does not tell.
function Features.resources(id)
  local metal, _, energy = Spring.GetFeatureResources(id)
  if not (isFinite(metal) and isFinite(energy)) then return nil end
  return string.format("%.2f,%.2f", metal, energy)
end

-- Value of snapshot.features, nil without a change. Ids are reused by the engine: a changed def counts as new.
-- Per message at most MAX_ADD new features of each kind and MAX_ADD changed resource rows of known ones.
function Features.take(dt)
  Features.wait = Features.wait + dt
  if Features.wait < Features.INTERVAL then return nil end
  Features.wait = 0
  local sent, plain, res, count = Features.sent, Features.plain, Features.res, Features.count
  local seen, add, remove, rows, rest = {}, {}, {}, {}, false
  local added, changed = { [false] = 0, [true] = 0 }, 0
  local visible = Features.filter()
  local function report(id, value)
    res[id] = value
    rows[#rows + 1] = "[" .. jsonNum(id) .. "," .. value .. "]"
  end
  for _, id in ipairs(Spring.GetAllFeatures()) do
    local defID = Spring.GetFeatureDefID(id)
    local def = defID and Features.def(defID)
    if def and (not visible or visible(id)) then
      local kind = def[3]
      if sent[id] == defID then
        seen[id] = true
        local value = Features.resources(id)
        if value and value ~= (res[id] or "0.00,0.00") then
          if changed < Features.MAX_ADD then
            changed = changed + 1
            report(id, value)
          else
            rest = true
          end
        end
      elseif added[kind] >= Features.MAX_ADD then
        rest = true
        if sent[id] then seen[id] = true end
      else
        local known = sent[id] ~= nil
        local room = known and plain[id] == kind or count[kind] < Features.MAX
        local x, _, z = Spring.GetFeaturePosition(id)
        if room and isFinite(x) and isFinite(z) then
          local dx, _, dz = Spring.GetFeatureDirection(id)
          local dir = isFinite(dx) and isFinite(dz) and math.atan2(dx, dz) or 0
          add[#add + 1] = jsonList({ jsonNum(id), def[1], string.format("%.1f", x), string.format("%.1f", z),
                                     string.format("%.2f", dir), def[2] })
          added[kind] = added[kind] + 1
          if known then count[plain[id]] = count[plain[id]] - 1 end
          count[kind] = count[kind] + 1
          sent[id], seen[id], plain[id], res[id] = defID, true, kind, nil
          local value = Features.resources(id)
          if value and value ~= "0.00,0.00" then report(id, value) end
        end
      end
    end
  end
  for id in pairs(sent) do
    if not seen[id] then remove[#remove + 1] = id end
  end
  for i, id in ipairs(remove) do
    count[plain[id]] = count[plain[id]] - 1
    sent[id], plain[id], res[id] = nil, nil, nil
    remove[i] = jsonNum(id)
  end
  if rest then Features.wait = Features.INTERVAL end -- the remainder follows with the next snapshot
  if not Features.full and #add == 0 and #remove == 0 and #rows == 0 then return nil end
  local full = Features.full
  Features.full = false
  local out = { field("full", jsonBool(full)), field("add", jsonList(add)), field("remove", jsonList(remove)) }
  if #rows > 0 then out[#out + 1] = field("res", jsonList(rows)) end
  return jsonObj(out)
end

local function sendSnapshot()
  if not catalogSent or #outbuf > OUT_SOFT then return end -- Client haengt: Differenz folgt spaeter
  local frame = math.max(0, Spring.GetGameFrame())
  local list = collectUnits()
  local now, units = {}, {}
  for i, u in ipairs(list) do
    now[u.id] = true
    units[i] = u.json
  end
  for id in pairs(known) do
    if not now[id] then
      queueLine(message("unit_removed", { field("frame", jsonNum(frame)), field("id", jsonNum(id)) }))
    end
  end
  for _, u in ipairs(list) do
    if not known[u.id] then
      queueLine(message("unit_created", { field("frame", jsonNum(frame)), field("unit", u.json) }))
    end
  end
  known = now
  snapshotInterval = #list >= MANY_UNITS and SLOW_SNAPSHOT_INTERVAL or SNAPSHOT_INTERVAL
  local fields = { field("frame", jsonNum(frame)) }
  local team = ownTeam()
  if team then
    local metal, energy = resourceJson(team, "metal"), resourceJson(team, "energy")
    if metal and energy then
      fields[#fields + 1] = field("economy", jsonObj({ field("metal", metal), field("energy", energy) }))
    end
  end
  fields[#fields + 1] = field("units", jsonList(units))
  local changed = takeSight() -- vor queueLine: eine Trennung dort setzt den Stand zurueck
  if changed then fields[#fields + 1] = field("sight", changed) end
  local features = Features.take(Features.elapsed or 0)
  Features.elapsed = 0
  if features then fields[#fields + 1] = field("features", features) end
  Marks.guarded("addTo", fields, frame)
  local morphs = Warn.takeMorphs() -- last: taken only for the snapshot that is queued now
  if morphs then fields[#fields + 1] = field("morphs", morphs) end
  queueLine(message("snapshot", fields))
end

-- "destroyed" nur, wenn die Einheit in diesem Moment eigen, verbuendet oder in Sicht war.
local function unitDestroyed(id, team)
  if not connected or not known[id] then return end
  local myAllyTeam = Spring.GetMyAllyTeamID()
  local allied = team and select(6, Spring.GetTeamInfo(team, false)) == myAllyTeam
  if not allied then
    local los = Spring.GetUnitLosState(id, myAllyTeam)
    if not (los and los.los) then return end -- der naechste Snapshot meldet sie ohne Grund ab
  end
  known[id] = nil
  queueLine(message("unit_removed", {
    field("frame", jsonNum(math.max(0, Spring.GetGameFrame()))), field("id", jsonNum(id)),
    field("reason", jsonStr("destroyed")),
  }))
end

---------------------------------------------------------------------------
-- Ereignisse
---------------------------------------------------------------------------

-- Das Gadget filtert den Ort, liefert aber auch unsichtbare Urheber und Zuschauern alles:
-- Ort und Urheber werden hier erneut gegen die Sicht der eigenen Allianz geprueft.
local function addEvent(kind, px, py, pz, weaponID, ownerID)
  if not catalogSent or #outbuf > OUT_SOFT then return end
  local wd = weaponID and WeaponDefs[weaponID]
  if not wd or not (px and py and pz) then return end
  local myAllyTeam = Spring.GetMyAllyTeamID()
  local allied = ownerID and Spring.GetUnitAllyTeam(ownerID) == myAllyTeam
  if not (allied or Spring.IsPosInLos(px, py, pz, myAllyTeam)) then return end
  local slot = #events + 1
  if slot > MAX_EVENTS then
    eventsDropped = eventsDropped + 1
    if kind == "muzzle" or #eventMuzzles == 0 then return end
    slot = table.remove(eventMuzzles) -- Einschlag verdraengt Muendungsfeuer
  end
  local fields = {
    field("k", jsonStr(kind)), field("pos", jsonPos(px, py, pz)), field("weapon", jsonStr(wd.name)),
  }
  if ownerID then
    local visible = allied
    if not visible then
      local los = Spring.GetUnitLosState(ownerID, myAllyTeam)
      visible = los and los.los
    end
    if visible then fields[#fields + 1] = field("unit", jsonNum(ownerID)) end
  end
  events[slot] = jsonObj(fields)
  if kind == "muzzle" then eventMuzzles[#eventMuzzles + 1] = slot end
end

-- BEGIN WARN
-- Own units only (a spectator has none), as the Zero-K widgets "Attack Warning" and "Noises" look at them. The
-- largest single hit, health and place after the latest one. Over MAX units a commander displaces another unit.
function Warn.damaged(unitID, unitDefID, unitTeam, damage)
  if not connected or not catalogSent or #outbuf > OUT_SOFT then return end
  local team = ownTeam()
  if not team or unitTeam ~= team or not (damage and damage > 0 and damage < math.huge) then return end
  local ud = UnitDefs[unitDefID]
  local x, y, z = Spring.GetUnitPosition(unitID)
  if not (ud and x) then return end
  local hit = Warn.hits[unitID]
  if not hit then
    hit = { id = unitID, damage = 0,
      commander = (ud.customParams.commtype or ud.customParams.dynamic_comm) and true or false }
    local slot = #Warn.order + 1
    if slot > Warn.MAX then
      if not hit.commander then return end
      slot = nil
      for i = Warn.MAX, 1, -1 do
        if not Warn.order[i].commander then slot = i break end
      end
      if not slot then return end
      Warn.hits[Warn.order[slot].id] = nil
    end
    Warn.order[slot], Warn.hits[unitID] = hit, hit
  end
  hit.damage = math.max(hit.damage, damage)
  hit.def, hit.x, hit.y, hit.z = catalogDef(unitDefID).name, x, y, z
  local health, maxHealth = Spring.GetUnitHealth(unitID)
  hit.hp = health and maxHealth and maxHealth > 0 and math.max(0, math.min(health / maxHealth, 1)) or nil
end

function Warn.take()
  if #Warn.order == 0 then return nil end
  local list = {}
  for i, hit in ipairs(Warn.order) do
    local fields = { field("unit", jsonNum(hit.id)), field("def", jsonStr(hit.def)),
      field("pos", jsonPos(hit.x, hit.y, hit.z)), field("damage", jsonNum(hit.damage)) }
    if hit.hp then fields[#fields + 1] = field("hp", jsonNum(hit.hp)) end
    list[i] = jsonObj(fields)
  end
  Warn.hits, Warn.order = {}, {}
  return jsonList(list)
end
-- Up to MAX waiting morphs, each handed out once; the rest follows with the next snapshot.
function Warn.takeMorphs()
  if #Warn.morphs == 0 then return nil end
  local list, rest = {}, {}
  for i, morph in ipairs(Warn.morphs) do
    if i <= Warn.MAX then list[i] = morph else rest[#rest + 1] = morph end
  end
  Warn.morphs = rest
  return jsonList(list)
end
-- END WARN

-- Bei vollem Sendepuffer werden die Ereignisse verworfen, nicht nachgeholt.
local function sendEvents()
  local damaged = Warn.take()
  local points = Info.take()
  if #events == 0 and eventsDropped == 0 and not damaged and not points then return end
  if #outbuf <= OUT_SOFT then
    local fields = {
      field("frame", jsonNum(math.max(0, Spring.GetGameFrame()))),
      field("events", jsonList(events)), field("dropped", jsonNum(eventsDropped)),
    }
    if damaged then fields[#fields + 1] = field("damaged", damaged) end
    if points then fields[#fields + 1] = field("points", points) end
    queueLine(message("events", fields))
  end
  events, eventMuzzles, eventsDropped = {}, {}, 0
end

---------------------------------------------------------------------------
-- Auswahl (ADR 0011 W12) und Befehlskatalog
---------------------------------------------------------------------------

local function isUnitID(n) return isInteger(n) and n >= 0 and n < Game.maxUnits end

local function isOwnAlive(unitID, team)
  return isUnitID(unitID) and Spring.GetUnitTeam(unitID) == team and not Spring.GetUnitIsDead(unitID)
end

local function ownUnits(ids)
  local team, list = ownTeam(), {}
  for _, unitID in ipairs(ids) do
    if team and isOwnAlive(unitID, team) then list[#list + 1] = unitID end
  end
  return list
end

local function isSelected(ids)
  local current = Spring.GetSelectedUnits() or {}
  if #current ~= #ids then return false end
  local set = {}
  for _, unitID in ipairs(current) do set[unitID] = true end
  for _, unitID in ipairs(ids) do
    if not set[unitID] then return false end
  end
  return true
end

local function callHandler(name)
  if not widgetHandler[name] then return end
  local ok, err = pcall(widgetHandler[name], widgetHandler)
  if not ok then Spring.Echo("ZKG Bridge: " .. name .. "-Fehler: " .. tostring(err)) end
end

-- Setzt die Engine-Auswahl und stellt SelectionChanged sofort zu (sonst erst beim naechsten
-- CommandsChanged, und CommandNotify saehe den alten Stand der Widgets). Die Rangfilterung von
-- ZK soll die Auswahl des Clients nicht verkleinern; ersetzt ein Widget sie doch, gilt unsere.
local function applySelection(ids)
  Spring.SelectUnitArray(ids)
  if #ids > 0 and WG and WG.SelectMapIgnoringRank then
    local map = {}
    for _, unitID in ipairs(ids) do map[unitID] = true end
    pcall(WG.SelectMapIgnoringRank, map, false)
  end
  callHandler("UpdateSelection")
  if not isSelected(ids) then Spring.SelectUnitArray(ids) end
end

local function restoreSelection()
  if mirrored then applySelection(ownUnits(mirrored)) end
end

----------------------------------------------------------------------------
-- Avoid anti air (ZKG-121)
----------------------------------------------------------------------------
-- Unit behaviour with its own state button on every own aircraft: while it is on, the unit is steered around
-- known enemy anti-air by a move order of its own in front of its queue; the player's orders stay. Adapted from
-- the player's LuaUI widget "Owl Anti-Air Avoidance" (unit_owl_air_defence.lua, author "Local widget", no licence
-- statement), which did this for the Owl only. Default on for the Owl, off for every other aircraft.
-- Everything lives in the one table Avoid (the main chunk is close to Lua's limit of 200 locals).
-- Only Avoid.insertMove and Avoid.removeMove give orders. They are automatic orders of this behaviour, not
-- commands of the client, so they do not go through CommandNotify; tests/test_widget_rules.py (W12) pins what they
-- give and who calls them.
local Avoid = {
  ID = 39815, -- command ID of the state button, unused by the game
  ACTION = "avoidantiair",
  ORIGINAL = "Owl Anti-Air Avoidance", -- the player's widget this replaces
  DEFAULT_ON = { planescout = true },
  EDGE = 32, BUFFER = 250, LOOK_AHEAD = 650, UPDATE_FRAMES = 9,
  ARRIVAL_FRAMES = 90, -- how long our move may take to show up in the queue (network games)
  DETOUR_LENGTHS = { 360, 660, 960 },
  choice = {}, -- unitID -> true or false once the player used the button
  ranges = {}, -- unitDefID -> anti-air ring
  threats = {}, -- unitID -> known enemy anti-air
  detours = {}, -- unitID -> our move order
  failed = {}, -- call-in name -> error already reported
}

-- Commands whose single parameter is a unit (reclaim and resurrect: or a feature) instead of a position.
Avoid.TARGET_COMMANDS = {}
for _, name in ipairs({ "ATTACK", "GUARD", "REPAIR", "RECLAIM", "RESURRECT", "CAPTURE", "LOAD_UNITS",
  "MANUALFIRE" }) do
  if CMD[name] then Avoid.TARGET_COMMANDS[CMD[name]] = true end
end
Avoid.TARGET_COMMANDS[33410] = true -- Zero-K REARM: the air pad
-- Area commands restricted to one unit type send { target, x, y, z, radius }.
Avoid.AREA_ON_TARGET = {}
for _, name in ipairs({ "ATTACK", "REPAIR", "RECLAIM", "RESURRECT", "CAPTURE", "LOAD_UNITS" }) do
  if CMD[name] then Avoid.AREA_ON_TARGET[CMD[name]] = true end
end

-- Aircraft the player controls. Drones are steered by their carrier.
function Avoid.isAircraft(unitDefID)
  local ud = unitDefID and UnitDefs[unitDefID]
  return ud ~= nil and ud.canFly and not (ud.customParams and ud.customParams.is_drone) and true or false
end

function Avoid.enabled(unitID, unitDefID)
  local choice = Avoid.choice[unitID]
  if choice ~= nil then return choice end
  return Avoid.DEFAULT_ON[UnitDefs[unitDefID].name] or false
end

function Avoid.init()
  for id, unit in pairs(UnitDefs) do
    local range = 0
    for _, weapon in ipairs(unit.weapons or {}) do
      local def, targets = WeaponDefs[weapon.weaponDef], weapon.onlyTargets
      if def and targets and (targets.fixedwing or targets.vtol)
          and (not def.canAttackGround or not (targets.land or targets.surface or targets.turret)) then
        range = math.max(range, def.range or 0)
      end
    end
    if range > 0 then
      local padding = Avoid.BUFFER + ((unit.canFly and unit.speed / 2) or 0)
      local radius = range + padding
      Avoid.ranges[id] = { radius = radius, radiusSq = radius * radius, static = unit.isImmobile }
    end
  end
end

-- The command queue exposes only the current destination, not the flight arc.
-- Allow for turning, then limit look-ahead to the part needing a decision now.
function Avoid.pathClear(x, z, tx, tz)
  local dx, dz = tx - x, tz - z
  local lengthSq = dx * dx + dz * dz
  for _, threat in pairs(Avoid.threats) do
    local ox, oz = x - threat.x, z - threat.z
    local along = ox * dx + oz * dz
    local startSq = ox * ox + oz * oz
    if startSq < threat.radiusSq then
      -- If AA appeared around us, an outward leg may start inside the ring.
      if along < 0 or lengthSq < 1 then return false end
    elseif lengthSq > 0 then
      local t = math.max(0, math.min(1, -along / lengthSq))
      local cx, cz = ox + dx * t, oz + dz * t
      if cx * cx + cz * cz < threat.radiusSq then return false end
    end
  end
  return true
end

function Avoid.findDetour(x, z, tx, tz, vx, vz)
  local angle = math.atan2(tz - z, tx - x)
  local speed = math.sqrt(vx * vx + vz * vz)
  local bestX, bestZ, best
  for _, distance in ipairs(Avoid.DETOUR_LENGTHS) do
    for step = 0, 23 do
      local heading = angle + step * math.pi / 12
      local dx, dz = math.cos(heading), math.sin(heading)
      local nx = math.floor(x + dx * distance + 0.5)
      local nz = math.floor(z + dz * distance + 0.5)
      if nx >= Avoid.EDGE and nx <= Game.mapSizeX - Avoid.EDGE and nz >= Avoid.EDGE
          and nz <= Game.mapSizeZ - Avoid.EDGE and Avoid.pathClear(x, z, nx, nz) then
        local gx, gz = tx - nx, tz - nz
        local turn = speed > 0 and (1 - (dx * vx + dz * vz) / speed) or 0
        local cost = distance + math.sqrt(gx * gx + gz * gz) + 160 * turn
        for _, threat in pairs(Avoid.threats) do
          local ox, oz = x - threat.x, z - threat.z
          if ox * ox + oz * oz < threat.radiusSq then
            local ex, ez = nx - threat.x, nz - threat.z
            cost = cost + 3 * math.max(0, threat.radius - math.sqrt(ex * ex + ez * ez))
          end
        end
        if not best or cost < best then
          bestX, bestZ, best = nx, nz, cost
        end
      end
    end
  end
  return bestX, bestZ
end

-- Anti-air seen in line of sight; mobile ones are followed on radar, structures are remembered in the fog until
-- their place is seen without them.
function Avoid.updateThreats()
  local seen = {}
  local gaia = Spring.GetGaiaTeamID()
  for _, id in ipairs(Spring.GetAllUnits()) do
    local def = Avoid.ranges[Spring.GetUnitDefID(id)]
    local previous = Avoid.threats[id]
    local enemyTeam = (def or previous) and Spring.GetUnitTeam(id)
    if enemyTeam and enemyTeam ~= gaia and not Spring.AreTeamsAllied(Avoid.team, enemyTeam) then
      local los = Spring.GetUnitLosState(id, Avoid.ally)
      if los and los.los and def then
        local x, y, z = Spring.GetUnitPosition(id)
        if x then
          local threat = Avoid.threats[id] or {}
          threat.x, threat.y, threat.z = x, y, z
          threat.radius, threat.radiusSq, threat.static = def.radius, def.radiusSq, def.static
          Avoid.threats[id] = threat
          seen[id] = true
        end
      elseif los and los.radar and previous and not previous.static then
        local x, y, z = Spring.GetUnitPosition(id)
        if x then
          previous.x, previous.y, previous.z = x, y, z
          seen[id] = true
        end
      end
    end
  end
  for id, threat in pairs(Avoid.threats) do
    if not seen[id] and (not threat.static or Spring.IsPosInLos(threat.x, threat.y, threat.z, Avoid.ally)) then
      Avoid.threats[id] = nil
    end
  end
end

-- Where a command leads, from GetUnitCurrentCommand's values: cmdID, options, tag, parameters.
-- Returns cmdID, options, tag, x, z; x and z are nil if the command names no place that is known.
function Avoid.destination(...)
  local cmd, opts, tag, p1, p2, p3, p4 = ...
  local count = select("#", ...) - 3
  local x, z, _
  if count == 5 and Avoid.AREA_ON_TARGET[cmd] then
    x, z = p2, p4
  elseif count >= 3 then
    x, z = p1, p3
  elseif count == 1 and Avoid.TARGET_COMMANDS[cmd] then
    -- The parameter is a unit or feature ID, not a coordinate. Nothing known about it: nil.
    if p1 < Game.maxUnits then
      x, _, z = Spring.GetUnitPosition(p1)
    else
      x, _, z = Spring.GetFeaturePosition(p1 - Game.maxUnits)
    end
  end
  return cmd, opts, tag, x, z
end

function Avoid.command(unitID, index)
  return Avoid.destination(Spring.GetUnitCurrentCommand(unitID, index))
end

function Avoid.isOwnMove(planned, cmd, opts, tag, x, z)
  local internal = CMD.OPT_INTERNAL
  return planned and cmd == CMD.MOVE and tag and x == planned.x and z == planned.z
    and opts and opts % (2 * internal) >= internal
    and (not planned.tag or planned.tag == tag)
end

function Avoid.insertMove(unitID, x, z)
  return Spring.GiveOrderToUnit(unitID, CMD.INSERT,
    { 0, CMD.MOVE, CMD.OPT_INTERNAL, x, Spring.GetGroundHeight(x, z), z }, CMD.OPT_ALT)
end

function Avoid.removeMove(unitID, tag)
  Spring.GiveOrderToUnit(unitID, CMD.REMOVE, { tag }, 0)
end

-- Command tag of our move wherever it is in the queue: a front insert of the player puts it behind his order.
function Avoid.findOwn(unitID, planned)
  local index = 1
  while true do
    local cmd, opts, tag, x, z = Avoid.command(unitID, index)
    if not cmd then return end
    if Avoid.isOwnMove(planned, cmd, opts, tag, x, z) then return tag end
    index = index + 1
  end
end

function Avoid.takeBack(unitID, planned)
  local tag = Avoid.findOwn(unitID, planned)
  if tag then Avoid.removeMove(unitID, tag) end
  return tag ~= nil
end

function Avoid.steer(unitID, frame)
  local x, _, z = Spring.GetUnitPosition(unitID)
  if not x then return end
  local vx, _, vz = Spring.GetUnitVelocity(unitID)
  if not vx then return end

  local cmd, opts, tag, tx, tz = Avoid.command(unitID)
  local planned = Avoid.detours[unitID]
  local own = Avoid.isOwnMove(planned, cmd, opts, tag, tx, tz)
  if own then
    planned.tag = tag
    if Avoid.pathClear(x, z, tx, tz) then return end
    _, _, _, tx, tz = Avoid.command(unitID, 2)
  elseif planned then
    -- Not in front: take it back. Never seen so far: it is still on its way, do not give a second one.
    if not Avoid.takeBack(unitID, planned) and not planned.tag
        and frame - planned.sent < Avoid.ARRIVAL_FRAMES then
      return
    end
    Avoid.detours[unitID] = nil
  end

  if not (tx and tz) then tx, tz = x + vx * 60, z + vz * 60 end
  local dx, dz = tx - x, tz - z
  local scale = math.min(1, Avoid.LOOK_AHEAD / math.max(1, math.sqrt(dx * dx + dz * dz)))
  if Avoid.pathClear(x, z, x + vx * 42, z + vz * 42)
      and Avoid.pathClear(x, z, x + dx * scale, z + dz * scale) then
    if own then
      Avoid.removeMove(unitID, tag)
      Avoid.detours[unitID] = nil
    end
    return
  end

  local nx, nz = Avoid.findDetour(x, z, tx, tz, vx, vz)
  if not nx then return end
  if own then Avoid.removeMove(unitID, tag) end
  if Avoid.insertMove(unitID, nx, nz) then
    Avoid.detours[unitID] = { x = nx, z = nz, sent = frame }
  end
end

-- Takes our move order back. It may not have reached the queue yet, so it is looked for during the next frames.
function Avoid.release(unitID, frame)
  local planned = Avoid.detours[unitID]
  if not planned then return end
  if Avoid.takeBack(unitID, planned) then
    Avoid.detours[unitID] = nil
  else
    planned.release = planned.release or frame + Avoid.ARRIVAL_FRAMES
  end
end

function Avoid.set(unitID, on)
  Avoid.choice[unitID] = on
  if on then
    if Avoid.detours[unitID] then Avoid.detours[unitID].release = nil end
  else
    Avoid.release(unitID, Spring.GetGameFrame())
  end
end

function Avoid.selectedAircraft()
  local team, list = ownTeam(), {}
  for _, unitID in ipairs(Spring.GetSelectedUnits()) do
    if team and isOwnAlive(unitID, team) and Avoid.isAircraft(Spring.GetUnitDefID(unitID)) then
      list[#list + 1] = unitID
    end
  end
  return list
end

-- The state button: value of the first selected aircraft, "mixed" if they differ (as for unit states).
function Avoid.commandsChanged()
  local first, mixed
  for _, unitID in ipairs(Avoid.selectedAircraft()) do
    local on = Avoid.enabled(unitID, Spring.GetUnitDefID(unitID))
    if first == nil then first = on elseif on ~= first then mixed = true end
  end
  if first == nil then return end
  local list = widgetHandler.customCommands
  list[#list + 1] = { id = Avoid.ID, type = CMDTYPE.ICON_MODE, name = "Avoid anti air", action = Avoid.ACTION,
    tooltip = "Steer around known enemy anti-air", params = { first and 1 or 0, "Off", "On" }, mixed = mixed }
end

function Avoid.commandNotify(cmdID, params)
  if cmdID ~= Avoid.ID then return false end
  local value = params and params[1]
  if value == 0 or value == 1 then
    for _, unitID in ipairs(Avoid.selectedAircraft()) do Avoid.set(unitID, value == 1) end
    Spring.ForceLayoutUpdate()
  end
  return true
end

-- The player's original widget would steer the Owls a second time and ignore the button.
function Avoid.retireOriginal()
  local widget = widgetHandler.FindWidget and widgetHandler:FindWidget(Avoid.ORIGINAL)
  if widget then
    Spring.Echo("ZKG Bridge: widget \"" .. Avoid.ORIGINAL .. "\" removed, the bridge does this itself")
    widgetHandler:RemoveWidget(widget)
  end
end

function Avoid.gameFrame(frame)
  -- The arrival of our move is noted in every frame: an order of the player may remove it again before the next
  -- steering, which must not take that for a move still on its way.
  for unitID, planned in pairs(Avoid.detours) do
    if not planned.tag then planned.tag = Avoid.findOwn(unitID, planned) end
  end
  if frame % Avoid.UPDATE_FRAMES ~= 0 then return end
  Avoid.retireOriginal()
  local team, ally = ownTeam(), Spring.GetMyAllyTeamID()
  if Spring.IsReplay() then team = nil end
  if team ~= Avoid.team or ally ~= Avoid.ally then
    Avoid.threats, Avoid.detours = {}, {}
    Avoid.team, Avoid.ally = team, ally
  end
  if not team then return end
  for unitID, planned in pairs(Avoid.detours) do
    if planned.release then
      if frame > planned.release then Avoid.detours[unitID] = nil else Avoid.release(unitID, frame) end
    end
  end
  -- Anti-air is noted all the time, so that a button switched on later knows what was seen before.
  Avoid.updateThreats()
  -- Without known anti-air and without a move of ours there is nothing to steer.
  if not next(Avoid.threats) and not next(Avoid.detours) then return end
  for _, unitID in ipairs(Spring.GetTeamUnits(team) or {}) do
    local defID = Spring.GetUnitDefID(unitID)
    if Avoid.isAircraft(defID) and Avoid.enabled(unitID, defID) and not Spring.GetUnitTransporter(unitID)
        and not select(3, Spring.GetUnitIsStunned(unitID)) then -- third value: still being built
      Avoid.steer(unitID, frame)
    end
  end
end

-- Destroyed or taken away: the ID may be used again.
function Avoid.forget(unitID)
  Avoid.taken(unitID)
  Avoid.threats[unitID] = nil
end

-- Another team has the unit now. Anti-air which went from one enemy to another stays known (updateThreats).
function Avoid.taken(unitID)
  Avoid.choice[unitID], Avoid.detours[unitID] = nil, nil
end

function Avoid.shutdown()
  local team = ownTeam()
  if not team then return end
  for unitID, planned in pairs(Avoid.detours) do
    if Spring.GetUnitTeam(unitID) == team then Avoid.takeBack(unitID, planned) end
  end
  Avoid.detours = {}
end

-- An error must not reach the widget handler: it would remove the whole bridge. Reported once per call-in.
function Avoid.guarded(name, ...)
  local ok, result = pcall(Avoid[name], ...)
  if ok then return result end
  if not Avoid.failed[name] then
    Avoid.failed[name] = true
    Spring.Echo("ZKG Bridge: avoid anti air, " .. name .. " failed: " .. tostring(result))
  end
  return false
end

local CMD_TYPE_NAMES = {}
for name, value in pairs(CMDTYPE or {}) do
  if type(name) == "string" and type(value) == "number" then CMD_TYPE_NAMES[value] = name:lower() end
end

-- Engine- und Widgettexte: Farbcodes raus, nur gueltiges UTF-8, hoechstens MAX_TEXT Bytes.
local function cleanText(s, limit)
  s = tostring(s or ""):gsub("\255...", ""):gsub("\254........", ""):gsub("\008", "")
  local parts, size, i = {}, 0, 1
  while i <= #s do
    local b = s:byte(i)
    local n = (b < 128 and 1) or (b >= 194 and b <= 223 and 2) or (b >= 224 and b <= 239 and 3)
      or (b >= 240 and b <= 244 and 4) or nil
    for k = 1, (n or 1) - 1 do
      local c = s:byte(i + k)
      if not c or c < 128 or c > 191 then n = nil; break end
    end
    local part = n and s:sub(i, i + n - 1) or "?"
    if size + #part > (limit or MAX_TEXT) then break end
    parts[#parts + 1] = part
    size = size + #part
    i = i + (n or 1)
  end
  return table.concat(parts)
end

-- BEGIN INFO (tests/test_info_widgets.py runs this block with plain Lua 5.1)
Info.MAX_POINTS = 50
Info.EXCEPTIONS = { mutespec = true, mutelobby = true, minspeed = true, maxspeed = true }

-- Map points of allies, filtered as the Zero-K widget "Point Tracker" does it (gui_point_tracker.lua).
function Info.point(playerID, cmdType, px, py, pz, label)
  if not connected or not catalogSent or #outbuf > OUT_SOFT or #Info.points >= Info.MAX_POINTS then return end
  if cmdType ~= "point" then return end
  local spectator, fullView = Spring.GetSpectatingState()
  local _, _, isSpec, teamID = Spring.GetPlayerInfo(playerID, false)
  if not teamID or label == "Start " .. teamID
    or not (Spring.ArePlayersAllied(Spring.GetMyPlayerID(), playerID) or (spectator and fullView)) then return end
  local r, g, b = Spring.GetTeamColor(isSpec and Spring.GetGaiaTeamID() or teamID)
  if not (r and px and py and pz) then return end
  local fields = { field("pos", jsonPos(px, py, pz)),
    field("color", jsonList({ jsonNum(r), jsonNum(g), jsonNum(b) })) }
  local text = cleanText(label or "", 16)
  if text ~= "" then fields[#fields + 1] = field("label", jsonStr(text)) end
  Info.points[#Info.points + 1] = jsonObj(fields)
end

function Info.take()
  if #Info.points == 0 then return nil end
  local list = Info.points
  Info.points = {}
  return jsonList(list)
end

-- Changed mod options as the Zero-K widget "Chili Custom Modoptions Info" lists them
-- (gui_custommodoptions_info.lua); nil where that widget shows no window.
function Info.modoptions()
  if VFS.FileExists("mission.lua") or Spring.GetGameFrame() > 1800 then return nil end
  local set = Spring.GetModOptions() or {}
  if set.singleplayercampaignbattleid then return nil end
  local show, hide, notes, list = false, false, nil, {}
  for _, option in ipairs(VFS.Include("ModOptions.lua")) do
    local kind = option.type
    if kind == "bool" or kind == "number" or kind == "string" or kind == "list" then
      local default, value = option.def, set[option.key]
      if option.key == "option_notes" then notes = value end
      if kind == "bool" then
        default = (default and 1) or 0
        value = tonumber(value) or default
      elseif kind == "number" then
        value = tonumber(value) or default
      else
        default = default or ""
        value = value or default
      end
      if value and value ~= default then
        show = show or not Info.EXCEPTIONS[option.key]
        hide = hide or option.key == "hidemodoptionswindow"
        list[#list + 1] = jsonObj({ field("name", jsonStr(cleanText(option.name))),
          field("value", jsonStr(cleanText(value))), field("desc", jsonStr(cleanText(option.desc, 512))) })
      end
    end
  end
  local handicap = Spring.GetGameRulesParam("econ_mult_auto_value")
  if handicap then
    list[#list + 1] = jsonObj({
      field("name", jsonStr("Handicap Value: " .. math.floor(handicap * 100 + 0.5) .. "%")),
      field("value", jsonStr(tostring(math.floor(handicap * 1000 + 0.5) / 1000))),
      field("desc", jsonStr("The income multipler for the lower rated player.")) })
  end
  if hide or not show then return nil end
  local fields = { field("changed", jsonList(list)) }
  if notes and notes ~= "" then fields[#fields + 1] = field("notes", jsonStr(cleanText(notes, 4000))) end
  return jsonObj(fields)
end

-- The optional field of "hello"; a failure must not cost the greeting.
function Info.hello()
  local ok, result = pcall(Info.modoptions)
  if ok then return result and field("modoptions", result) end
  Spring.Echo("ZKG Bridge: mod options not readable: " .. tostring(result))
end
-- END INFO

-- Aktueller Wert und Zustandstexte eines Zustandsknopfs, sonst nil.
local function stateOf(desc)
  if desc.type ~= CMDTYPE.ICON_MODE or type(desc.params) ~= "table" or #desc.params < 2 then return nil end
  local value = tonumber(desc.params[1])
  if not value then return nil end
  local labels = {}
  for i = 2, #desc.params do labels[#labels + 1] = cleanText(desc.params[i]) end
  return value, labels
end

local function unitDesc(unitID, cmdID)
  local index = Spring.FindUnitCmdDesc(unitID, cmdID)
  if not index then return nil end
  local list = Spring.GetUnitCmdDescs(unitID, index, index)
  return list and list[1]
end

-- Widgeteigene Knoepfe (CommandsChanged) fehlen in GetUnitCmdDescs; sie gelten fuer die
-- aktuelle Engine-Auswahl.
local function widgetDescs()
  callHandler("CommandsChanged")
  local list, byID = {}, {}
  for _, desc in ipairs(widgetHandler.customCommands or {}) do
    if type(desc) == "table" and isInteger(desc.id) and desc.id >= 0 and not byID[desc.id] then
      byID[desc.id] = desc
      list[#list + 1] = desc
    end
  end
  return list, byID
end

local function collectDescs(units)
  local order, byID = {}, {}
  local function entry(desc, source)
    local e = byID[desc.id]
    if not e then
      e = { desc = desc, source = source, units = {} }
      e.value, e.labels = stateOf(desc)
      byID[desc.id] = e
      order[#order + 1] = e
    end
    return e
  end
  for _, unitID in ipairs(units) do
    for _, desc in ipairs(Spring.GetUnitCmdDescs(unitID) or {}) do
      -- Negative IDs sind Bauoptionen: die stehen im Katalog (build_options).
      if isInteger(desc.id) and desc.id >= 0 then
        local e = entry(desc, "unit")
        if not desc.disabled then
          e.units[#e.units + 1] = unitID
          local value = stateOf(desc)
          if #e.units == 1 then e.value = value elseif value ~= e.value then e.mixed = true end
        end
      end
    end
  end
  if #units > 0 then
    for _, desc in ipairs((widgetDescs())) do
      if not byID[desc.id] then
        local e = entry(desc, "widget")
        if not desc.disabled then e.units = units end
        e.mixed = desc.mixed -- a widget state button reports differing units itself
      end
    end
  end
  return order
end

local function numberList(list)
  local items = {}
  for i, n in ipairs(list) do items[i] = jsonNum(n) end
  return jsonList(items)
end

local function descJson(e)
  local desc = e.desc
  local fields = {
    field("id", jsonNum(desc.id)),
    field("name", jsonStr(cleanText(desc.name))),
    field("action", jsonStr(cleanText(desc.action))),
    field("type", jsonStr(CMD_TYPE_NAMES[desc.type] or "unknown")),
    field("tooltip", jsonStr(cleanText(desc.tooltip))),
    field("hidden", jsonBool(desc.hidden)),
    field("disabled", jsonBool(#e.units == 0)),
    field("source", jsonStr(e.source)),
    field("units", numberList(e.units)),
  }
  if e.value and e.labels then
    fields[#fields + 1] = field("states", jsonStrList(e.labels))
    fields[#fields + 1] = field("value", jsonNum(e.value))
    fields[#fields + 1] = field("mixed", jsonBool(e.mixed))
  end
  return jsonObj(fields)
end

-- Befehlskatalog der gespiegelten Auswahl: nach jedem select, sonst nur bei Aenderung.
-- force ist die Antwort auf select und geht immer raus, auch bei vollem Sendepuffer (wie status und
-- error; Grenze ist OUT_HARD). Nur die ungefragten Aenderungsmeldungen warten.
local function sendDescs(force)
  if not force and (not mirrored or not catalogSent or #outbuf > OUT_SOFT) then return end
  local units = ownUnits(mirrored)
  local commands = {}
  for i, e in ipairs(collectDescs(units)) do
    if i > MAX_DESCS then break end
    commands[i] = descJson(e)
  end
  local body = { field("units", numberList(units)), field("commands", jsonList(commands)) }
  local key = table.concat(body, ",")
  if not force and key == lastDescs then return end
  lastDescs = key
  table.insert(body, 1, field("frame", jsonNum(math.max(0, Spring.GetGameFrame()))))
  queueLine(message("command_descs", body))
end

---------------------------------------------------------------------------
-- Befehle
---------------------------------------------------------------------------

local function rememberId(id)
  idPos = idPos % MAX_IDS + 1
  if idRing[idPos] then seenIds[idRing[idPos]] = nil end
  idRing[idPos] = id
  seenIds[id] = true
end

local ENGINE_CMD = { move = "MOVE", fight = "FIGHT", patrol = "PATROL", attack = "ATTACK",
                     stop = "STOP", repair = "REPAIR" }
local NEEDS_GROUND = { move = true, fight = true, patrol = true }
local COMMAND_TYPES = { move = true, fight = true, patrol = true, attack = true, stop = true,
                        repair = true, build = true, factory = true, cmd = true }
-- Typen, die der Client auch per Rechtsklick auf die Karte sendet: sie tragen dann "right", damit
-- ZK-Widgets ihn erkennen (cmd_no_duplicate_orders.lua).
local RIGHT_TYPES = { move = true, fight = true, patrol = true, attack = true, repair = true }
-- Befehlstypen, deren einzelner Parameter eine Einheit bezeichnen kann.
local UNIT_TARGET_TYPES = {}
for _, name in ipairs({ "ICON_UNIT", "ICON_UNIT_OR_MAP", "ICON_UNIT_OR_AREA",
                        "ICON_UNIT_FEATURE_OR_AREA", "ICON_UNIT_OR_RECTANGLE" }) do
  if CMDTYPE[name] then UNIT_TARGET_TYPES[CMDTYPE[name]] = true end
end

local function parseUnits(list, least)
  if type(list) ~= "table" or type(list.n) ~= "number" or list.n < least or list.n > MAX_UNITS then return nil end
  local ids, seen = {}, {}
  for i = 1, list.n do
    local id = list[i]
    if not (isInteger(id) and id >= 0) or seen[id] then return nil end
    seen[id] = true
    ids[i] = id
  end
  return ids
end

local function parseTarget(t)
  if type(t) ~= "table" or t.n ~= 3 or not (isFinite(t[1]) and isFinite(t[2]) and isFinite(t[3])) then return nil end
  if t[1] < 0 or t[1] > Game.mapSizeX or t[3] < 0 or t[3] > Game.mapSizeZ then return nil end
  return t[1], t[2], t[3]
end

local function parseParams(list)
  if list == nil then return {} end
  if type(list) ~= "table" or type(list.n) ~= "number" or list.n > MAX_PARAMS then return nil end
  local params = {}
  for i = 1, list.n do
    if not isFinite(list[i]) then return nil end
    params[i] = list[i]
  end
  return params
end

-- Nur gemeldete Ziele: repair eigene und verbuendete, attack Gegner in Sicht oder Radar.
local function allowedTarget(id, kind)
  if not isUnitID(id) then return false end
  local visibility = visibilityOf(id, ownTeam(), Spring.GetMyAllyTeamID())
  if not visibility or Spring.GetUnitIsDead(id) then return false end
  if kind == "repair" then return visibility == "own" or visibility == "ally" end
  return visibility == "enemy" or visibility == "radar"
end

local function capable(unitID, kind, buildDefID)
  local ud = UnitDefs[Spring.GetUnitDefID(unitID) or -1]
  if not ud then return false end
  if kind == "build" or kind == "factory" then
    return (ud.isFactory and true or false) == (kind == "factory")
      and contains(ud.buildOptions or {}, buildDefID)
  end
  return contains(ordersOf(ud), kind)
end

-- Optionen je Aufruf: count zerlegt in 20er (Ctrl), 5er (Shift) und einzelne.
local function factorySteps(count, base)
  local steps = {}
  for _, step in ipairs({ { 20, CMD.OPT_CTRL }, { 5, CMD.OPT_SHIFT }, { 1, 0 } }) do
    while count >= step[1] do
      count = count - step[1]
      steps[#steps + 1] = base + step[2]
    end
  end
  return steps
end

-- Optionstabelle, wie ZK-Widgets sie bekommen (cmd_customformations2.lua, GetCmdOpts).
local function commandOptions(coded)
  local function has(bit) return coded % (2 * bit) >= bit end
  return {
    alt = has(CMD.OPT_ALT), ctrl = has(CMD.OPT_CTRL), meta = has(CMD.OPT_META),
    shift = has(CMD.OPT_SHIFT), right = has(CMD.OPT_RIGHT), internal = false, coded = coded,
  }
end

-- While the Zero-K menu hides roam and return fire (its default), cmd_state_reverse_toggle.lua
-- replaces these values with others. The client sends absolute target values.
local REMOVED_STATE_FLAGS = {
  [CMD.FIRE_STATE] = "RemoveReturnFireState",
  [CMD.MOVE_STATE] = "RemoveRoamState",
}

-- The right press with which "Ferry Points" discards the route being placed (widget:MousePress); true when done,
-- false without the widget, nil on an error.
function ZkState.discard()
  local widget = ZkState.widget("Ferry Points")
  if not (widget and widget.MousePress) then return false end
  local ok, err = pcall(widget.MousePress, widget, 0, 0, 3)
  if ok then return true end
  Spring.Echo("ZKG Bridge: MousePress error: " .. tostring(err))
  return nil
end

-- "Newton Firezone" handles its commands without claiming them.
function ZkState.handles(cmdID, params)
  return ZkState.widget("Newton Firezone") ~= nil and (cmdID == ZkState.STOP_FIREZONE
    or cmdID == ZkState.FIREZONE and #params > 3 and params[4] ~= 0)
end

-- Wie ZK (GiveNotifyingOrder): erst alle Widgets fragen; selbst ausgeben nur, wenn keines
-- den Befehl uebernimmt. Die Widgets lesen die Einheiten aus der Engine-Auswahl.
-- Rueckgabe: uebernommen, Optionen fuer die eigene Ausgabe. nil bei einem Fehler: ein Widget kann
-- dann schon befohlen haben, deshalb gibt die Bridge nicht selbst aus (keine Doppelwirkung).
local function notifyWidgets(cmdID, params, coded)
  -- "setferry" without params (only with "right", see handleCommand) is no command of the widget but its right press.
  if cmdID == ZkState.FERRY and #params == 0 then return ZkState.discard(), coded end
  if not widgetHandler.CommandNotify then return false, coded end
  local options = commandOptions(coded)
  -- Allowed for this call only; the setting of the Zero-K menu stays.
  local flag, hidden = WG and REMOVED_STATE_FLAGS[cmdID], nil
  if flag then hidden, WG[flag] = WG[flag], false end
  local ok, taken = pcall(widgetHandler.CommandNotify, widgetHandler, cmdID, params, options)
  if flag then WG[flag] = hidden end
  if not ok then
    Spring.Echo("ZKG Bridge: CommandNotify-Fehler: " .. tostring(taken))
    return nil
  end
  return (taken or ZkState.handles(cmdID, params)) and true or false, options.coded
end

-- ZK "Guard Remove" arms itself on a Shift key press and drops guard and patrol of the selected constructors at the
-- next queued command. The engine window of the bridge gets no keys: the client reports the press with a command.
local function pressShift()
  local widget = widgetHandler.FindWidget and widgetHandler:FindWidget("Guard Remove")
  if not (widget and widget.KeyPress) then return end
  local ok, err = pcall(widget.KeyPress, widget, 304, { shift = true }, false) -- 304: KEYSYMS.LSHIFT (keysym.lua)
  if not ok then Spring.Echo("ZKG Bridge: KeyPress error: " .. tostring(err)) end
end

-- ZK "Wanted Speed" (unit_wanted_speed.lua) and the single unload of the engine have no command button:
-- the bridge accepts them although no unit offers them.
local CMD_WANTED_SPEED = 38825

local function slowest(units)
  local speed = 99999
  for _, unitID in ipairs(units) do
    local ud = UnitDefs[Spring.GetUnitDefID(unitID) or -1]
    local own = ud and (ud.speed or 0) * (Spring.GetUnitRulesParam(unitID, "totalMoveSpeedChange") or 1) or 0
    if own > 0 and own < speed then speed = own end
  end
  return speed
end

-- params [] with ctrl: the slowest of the units (including earlier "more" messages), without ctrl: clear
-- (-1); params [v]: that value. Same command path as any other order (W12): selection mirrored, widgets asked.
local function handleSpeed(id, msg, ids, params, myTeam)
  local own, skipped = {}, {}
  for _, unitID in ipairs(ids) do
    if isOwnAlive(unitID, myTeam) then own[#own + 1] = unitID else skipped[#skipped + 1] = unitID end
  end
  local pending = pacedUnits
  for _, unitID in ipairs(own) do
    if #pending < MAX_PACED then pending[#pending + 1] = unitID end
  end
  local takenByWidget = false
  if not msg.more then
    pacedUnits = {}
    local units = ownUnits(pending)
    if #units > 0 then
      local value = params[1] or (msg.ctrl and slowest(units) or -1)
      applySelection(units)
      local taken = notifyWidgets(CMD_WANTED_SPEED, { value }, 0)
      if taken == false then
        -- The game rules consume the command: the engine's return value says nothing.
        for _, unitID in ipairs(units) do Spring.GiveOrderToUnit(unitID, CMD_WANTED_SPEED, { value }, 0) end
      end
      restoreSelection()
      if taken == nil then return sendError("widget_error", "widget error: not given by the bridge, effect unknown", id) end
      takenByWidget = taken
    end
  end
  if #own == 0 then return sendError("not_own_unit", "no own unit in units", id) end
  local fields = {
    field("text", jsonStr("accepted")), field("command_id", jsonStr(id)),
    field("frame", jsonNum(Spring.GetGameFrame())),
    field("via", jsonStr(takenByWidget and "widget" or "engine")),
    field(takenByWidget and "offered" or "units", jsonNum(#own)),
  }
  if #skipped > 0 then fields[#fields + 1] = field("skipped", numberList(skipped)) end
  queueLine(message("status", fields))
end

local function handleCommand(msg)
  local id = msg.id
  if type(id) ~= "string" or #id < 1 or #id > MAX_ID_LEN or not id:match("^[A-Za-z0-9_%.:%-]+$") then
    return sendError("bad_id", "id: 1-64 Zeichen aus A-Z a-z 0-9 _ . : -")
  end
  if seenIds[id] then return sendError("duplicate_id", "id schon verwendet", id) end
  local seq = msg.seq
  if not isInteger(seq) or seq <= lastSeq or seq > MAX_SEQ then
    return sendError("bad_seq", "seq muss eine aufsteigende Ganzzahl ab 1 sein", id)
  end
  lastSeq = seq
  rememberId(id)
  local kind = msg.type
  if type(kind) ~= "string" or not COMMAND_TYPES[kind] then return sendError("bad_type", "unbekannter type", id) end
  local myTeam = ownTeam()
  if not myTeam or phase() ~= "running" then
    return sendError("not_running", "Befehle nur im laufenden Spiel und nicht als Zuschauer", id)
  end
  local ids = parseUnits(msg.units, 1)
  if not ids then return sendError("bad_units", "units: 1-256 verschiedene ganze Zahlen ab 0", id) end

  local ground = NEEDS_GROUND[kind] or kind == "build"
  if kind == "attack" then
    if (msg.target ~= nil) == (msg.target_unit ~= nil) then
      return sendError("bad_target", "attack braucht genau eines von target und target_unit", id)
    end
    ground = msg.target ~= nil
  end
  local x, y, z
  if ground then
    x, y, z = parseTarget(msg.target)
    if not x then return sendError("bad_target", "target: drei endliche Zahlen innerhalb der Karte", id) end
  end
  local targetUnit
  if kind == "repair" or (kind == "attack" and not ground) then
    targetUnit = msg.target_unit
    if not allowedTarget(targetUnit, kind) then
      return sendError("bad_target_unit", "kein erlaubtes sichtbares Ziel", id)
    end
  end
  local buildDef
  if kind == "build" or kind == "factory" then
    buildDef = type(msg.def) == "string" and UnitDefNames[msg.def]
    if not buildDef then return sendError("bad_def", "def fehlt oder ist unbekannt", id) end
  end
  if kind == "cmd" and not (isInteger(msg.cmd) and msg.cmd >= 0 and msg.cmd < 2 ^ 31) then
    return sendError("bad_cmd", "cmd: Befehls-ID als ganze Zahl ab 0", id)
  end
  local flags = (kind == "factory" and { "queue", "remove", "front", "behind" })
    or (kind == "cmd" and { "queue", "alt", "ctrl", "meta", "right", "more" })
    or (kind == "build" and { "queue", "start_only" })
    or (RIGHT_TYPES[kind] and { "queue", "right" }) or { "queue" }
  flags[#flags + 1] = "shift_press"
  for _, name in ipairs(flags) do
    if msg[name] ~= nil and type(msg[name]) ~= "boolean" then
      return sendError("bad_param", name .. " muss ein bool sein", id)
    end
  end
  local facing, count = msg.facing, msg.count
  if facing == nil then facing = 0 end
  if count == nil then count = 1 end
  if kind == "build" and not (isInteger(facing) and facing >= 0 and facing <= 3) then
    return sendError("bad_param", "facing: 0 bis 3", id)
  end
  local height = msg.height
  if kind == "build" and height ~= nil and not (type(height) == "number" and height >= -ZkState.MAX_HEIGHT
      and height <= ZkState.MAX_HEIGHT) then
    return sendError("bad_param", "height: number from -10000 to 10000", id)
  end
  if kind == "factory" and not (isInteger(count) and count >= 1 and count <= MAX_COUNT) then
    return sendError("bad_param", "count: 1 bis 100", id)
  end
  if kind == "factory" and msg.behind and (msg.remove or msg.front) then
    return sendError("bad_param", "behind nicht mit remove oder front", id)
  end

  local cmdParams
  if kind == "cmd" then
    cmdParams = parseParams(msg.params)
    if not cmdParams then
      return sendError("bad_param", "params: hoechstens " .. MAX_PARAMS .. " endliche Zahlen", id)
    end
  end

  -- The ZK widgets read these params unchecked: a place (x, y, z), or the discarding right press without any;
  -- a firezone is a rectangle (x1, y1, z1, x2, y2, z2).
  if kind == "cmd" and msg.cmd == ZkState.FERRY and #cmdParams ~= 3 and not (#cmdParams == 0 and msg.right) then
    return sendError("bad_param", "setferry: params [x, y, z], or none with right", id)
  end
  if kind == "cmd" and msg.cmd == ZkState.FIREZONE and #cmdParams ~= 6 then
    return sendError("bad_param", "setfirezone: params [x1, y1, z1, x2, y2, z2]", id)
  end
  if kind == "cmd" and msg.cmd == CMD_WANTED_SPEED then
    if #cmdParams > 1 then return sendError("bad_param", "WANTED_SPEED: hoechstens ein Wert", id) end
    return handleSpeed(id, msg, ids, cmdParams, myTeam)
  end
  local buttonID = msg.cmd
  if kind == "cmd" and msg.cmd == CMD.UNLOAD_UNIT then buttonID = CMD.UNLOAD_UNITS end

  -- Gleiche Antwort fuer fremde, unsichtbare und nicht vorhandene Einheiten.
  local own, able, skipped = {}, {}, {}
  for _, unitID in ipairs(ids) do
    local usable = false
    if isOwnAlive(unitID, myTeam) then
      own[#own + 1] = unitID
      if kind == "cmd" then
        local desc = unitDesc(unitID, buttonID)
        usable = desc ~= nil and not desc.disabled
      else
        usable = capable(unitID, kind, buildDef and buildDef.id)
      end
    end
    if usable then able[#able + 1] = unitID else skipped[#skipped + 1] = unitID end
  end
  -- Widgeteigener Befehl: kein Eintrag an den Einheiten, nur ein Widget kann ihn ausfuehren.
  local widgetDesc
  if kind == "cmd" and #able == 0 and #own > 0 then
    applySelection(own)
    local _, byID = widgetDescs()
    local desc = byID[msg.cmd]
    if desc and not desc.disabled then
      widgetDesc = desc
      able, skipped = own, {}
      for _, unitID in ipairs(ids) do
        if not contains(own, unitID) then skipped[#skipped + 1] = unitID end
      end
    else
      restoreSelection()
    end
  end
  if #able == 0 then
    if #own > 0 then return sendError("not_capable", "keine eigene Einheit kann den Befehl", id) end
    return sendError("not_own_unit", "keine eigene Einheit in units", id)
  end

  -- Ab hier kann bei widgeteigenen Befehlen die Auswahl schon umgestellt sein.
  local function reject(code, text)
    if widgetDesc then restoreSelection() end
    return sendError(code, text, id)
  end

  local params, level = {}, nil
  local options = { queue = msg.queue, alt = msg.alt, ctrl = msg.ctrl, meta = msg.meta, right = msg.right }
  local isState = false
  if kind == "cmd" then
    local desc = widgetDesc or unitDesc(able[1], buttonID)
    params = cmdParams
    local _, labels = stateOf(desc)
    if labels then
      -- Zustaende sind absolute Zielwerte; Optionen wuerden ZK die Richtung drehen lassen.
      isState = true
      local value = params[1]
      if #params ~= 1 or not (isInteger(value) and value >= 0 and value < #labels)
        or msg.alt or msg.ctrl or msg.meta or msg.right then
        return reject("bad_value", "Zustand: params [Wert 0 bis " .. (#labels - 1) .. "], ohne alt/ctrl/meta/right")
      end
      if msg.cmd == CMD_RETREAT and value == 0 then options.right = true end
    elseif UNIT_TARGET_TYPES[desc.type] and #params == 1 and isUnitID(params[1])
      and not visibilityOf(params[1], myTeam, Spring.GetMyAllyTeamID()) then
      return reject("bad_target_unit", "kein erlaubtes sichtbares Ziel")
    end
  elseif kind == "build" then
    if height then level = ZkState.buildLevel(buildDef, x, z, facing, height) end
    if level then
      if not (WG and WG.CommandInsert and WG.Terraform_GetNextTag) then
        return reject("order_rejected", "terraform widgets of the game missing")
      end
      y = Spring.GetGroundHeight(x, z)
    else
      x, y, z = Spring.Pos2BuildPos(buildDef.id, x, Spring.GetGroundHeight(x, z), z, facing)
      if not x or Spring.TestBuildOrder(buildDef.id, x, y, z, facing) == 0 then
        return sendError("build_blocked", "Bauplatz nicht bebaubar", id)
      end
    end
    params = { x, y, z, facing }
  elseif targetUnit then
    params = { targetUnit }
  elseif ground then
    params = { x, Spring.GetGroundHeight(x, z), z }
  end

  -- ZK "Alt Inserts Behind" (gui_chili_integral_menu.lua, ClickFunc): ohne Dauerauftrag der ersten
  -- Fabrik hinter deren laufenden Bau (Position 1), nur in diese; mit Dauerauftrag Engine-Alt fuer alle.
  local behind, repeating = false, false
  if kind == "factory" and msg.behind then
    repeating = select(4, Spring.GetUnitStates(able[1], false, true)) and true or false
    behind = not repeating
    if behind then
      for i = #able, 2, -1 do skipped[#skipped + 1] = table.remove(able, i) end
    end
  end

  local engineID
  if kind == "cmd" then engineID = msg.cmd
  else engineID = buildDef and -buildDef.id or CMD[ENGINE_CMD[kind]] end
  local coded = 0
  for _, name in ipairs({ "alt", "ctrl", "meta", "right" }) do
    if kind == "cmd" and options[name] then coded = coded + CMD["OPT_" .. name:upper()] end
  end
  if msg.right and RIGHT_TYPES[kind] then coded = coded + CMD.OPT_RIGHT end
  if msg.queue then coded = coded + CMD.OPT_SHIFT end
  local steps = { coded }
  if behind then
    -- Wie ZK je Stueck ein Einfuegen; Ctrl am INSERT meint die Bauschlange (nicht den Sammelpunkt).
    params, engineID, steps = { 1, engineID, 0 }, CMD.INSERT, {}
    for i = 1, count do steps[i] = CMD.OPT_ALT + CMD.OPT_CTRL end
  elseif kind == "factory" then
    steps = factorySteps(count, (msg.remove and CMD.OPT_RIGHT or 0)
      + ((msg.front or repeating) and CMD.OPT_ALT or 0))
  end
  -- Auswahl spiegeln (W12): waehrend des Befehls sind genau seine Einheiten gewaehlt, danach
  -- wieder die Auswahl des Clients.
  -- Zustaende: ZK merkt sich kurz den letzten Wert und zaehlt dann weiter, statt den Zielwert zu
  -- nehmen; eine neu aufgebaute Auswahl verwirft diesen Merker.
  if isState then applySelection({}) end
  applySelection(able)
  if msg.shift_press then pressShift() end -- before CommandNotify, as the key goes down before the click
  local reached, takenByWidget, failed = {}, false, false
  if level then
    local ok, err = pcall(ZkState.terraform, buildDef, x, z, facing, level, able, msg.queue)
    if ok then
      takenByWidget = true
    else
      Spring.Echo("ZKG Bridge: terraform error: " .. tostring(err))
      failed = true
    end
    steps = {}
  end
  for _, stepOptions in ipairs(steps) do
    local taken, ownOptions = notifyWidgets(engineID, params, stepOptions)
    if taken == nil then
      failed = true
      break
    elseif taken then
      takenByWidget = true
      Spring.Echo("ZKG Bridge: Befehl " .. id .. " von einem Widget uebernommen")
    elseif not widgetDesc then
      for _, unitID in ipairs(able) do
        if Spring.GiveOrderToUnit(unitID, engineID, params, ownOptions) then reached[unitID] = true end
      end
    end
  end
  restoreSelection()
  if failed then
    -- factory: fruehere Schritte kann die Bridge schon selbst ausgegeben haben.
    return sendError("widget_error", next(reached)
      and "Widgetfehler: Teil schon ausgegeben, Rest nicht, Wirkung unbekannt"
      or "Widgetfehler: nicht selbst ausgegeben, Wirkung unbekannt", id)
  end
  local done = 0
  for _, unitID in ipairs(able) do
    if reached[unitID] then done = done + 1
    elseif not takenByWidget then skipped[#skipped + 1] = unitID end
  end
  if done == 0 and not takenByWidget then
    return sendError("order_rejected", widgetDesc and "kein Widget hat den Befehl uebernommen"
      or "Engine lehnt den Befehl ab", id)
  end

  if kind == "build" and not level then ZkState.noteBuild(x, z, msg.start_only) end

  -- Uebernimmt ein Widget, ist unbekannt, welche Einheit einen Befehl bekam: dann nur offered.
  local fields = {
    field("text", jsonStr("accepted")), field("command_id", jsonStr(id)),
    field("frame", jsonNum(Spring.GetGameFrame())),
    field("via", jsonStr(takenByWidget and "widget" or "engine")),
    takenByWidget and field("offered", jsonNum(#able)) or field("units", jsonNum(done)),
  }
  if #skipped > 0 then fields[#fields + 1] = field("skipped", numberList(skipped)) end
  if kind == "build" then fields[#fields + 1] = field("pos", jsonPos(x, y, z)) end
  queueLine(message("status", fields))
end

local function handleSelect(msg)
  if not ownTeam() then return sendError("not_running", "Zuschauer waehlen nichts") end
  local ids = parseUnits(msg.units, 0)
  if not ids then return sendError("bad_units", "units: 0-256 verschiedene ganze Zahlen ab 0") end
  mirrored = ownUnits(ids)
  applySelection(mirrored)
  sendDescs(true)
end

-- Kontrollgruppen 0-9 fuehrt die Engine (wie Ctrl+Ziffer, UI/Groups/GroupHandler.cpp); ihre Mitgliedschaft
-- kommt mit dem Snapshot zurueck. add=false ersetzt die Mitglieder, group -1 nimmt die Einheiten aus ihrer Gruppe.
local function handleGroup(msg)
  if not ownTeam() then return sendError("not_running", "Zuschauer haben keine Gruppen") end
  local group = msg.group
  if not (isInteger(group) and group >= -1 and group <= 9) then
    return sendError("bad_param", "group: ganze Zahl von -1 bis 9")
  end
  if type(msg.add) ~= "boolean" then return sendError("bad_param", "add: true oder false") end
  local replace = group >= 0 and not msg.add
  local ids = parseUnits(msg.units, replace and 0 or 1)
  if not ids then return sendError("bad_units", "units: bis 256 verschiedene ganze Zahlen ab 0, leer nur zum Leeren") end
  if replace then
    for _, unitID in ipairs(Spring.GetGroupUnits(group) or {}) do Spring.SetUnitGroup(unitID, -1) end
  end
  for _, unitID in ipairs(ownUnits(ids)) do Spring.SetUnitGroup(unitID, group) end
end

---------------------------------------------------------------------------
-- Commanderwahl vor Spielbeginn (wie LuaUI/Widgets/init_startup_info_selector.lua)
---------------------------------------------------------------------------

-- Angebot des eigenen Spielers: seine eigenen Commander und die Trainer, nach Profil-ID sortiert. Leer
-- bei festem Commander des Teams (staticcomm) und in Missionen; solange die API fehlt, nicht gemerkt.
local function commanderOptions(teamID)
  if commanderCache then return commanderCache end
  local api = WG and WG.ModularCommAPI
  if not api then return {} end
  local list = {}
  local teamInfo = select(7, Spring.GetTeamInfo(teamID, true))
  local mission = Spring.GetModOptions().singleplayercampaignbattleid
    or Spring.GetGameRulesParam("is_mod_mission") == 1
  if not (teamInfo and teamInfo.staticcomm) and not mission then
    for id, profile in pairs(api.GetPlayerCommProfiles(Spring.GetMyPlayerID(), true) or {}) do
      local ud = profile.baseUnitDefID and UnitDefs[profile.baseUnitDefID]
      if ud then
        list[#list + 1] = { id = tostring(id), name = cleanText(profile.name or id), def = ud.name,
                            defID = ud.id, chassis = cleanText(profile.chassis or "") }
      end
    end
    table.sort(list, function(a, b) return a.id < b.id end)
  end
  commanderCache = list
  return list
end

-- Team und Angebot, solange gewaehlt werden kann: eigener Spieler (kein Zuschauer, keine
-- Wiederholung) vor Spielbeginn, Commander noch nicht aufgestellt. Sonst nil.
local function commanderWindow()
  local teamID = ownTeam()
  if not teamID or Spring.IsReplay() or phase() ~= "pregame"
    or Spring.GetTeamRulesParam(teamID, "commSpawned") == 1 then return nil end
  local options = commanderOptions(teamID)
  if #options == 0 then return nil end
  return teamID, options
end

-- commanders bei jeder Aenderung; chosen ist die von den Spielregeln bestaetigte Wahl.
function updateCommanders()
  local teamID, options = commanderWindow()
  if not teamID then
    if lastCommanders and lastCommanders ~= "closed" then
      lastCommanders = "closed"
      queueLine(message("commanders", { field("open", jsonBool(false)), field("options", "[]") }))
    end
    return
  end
  local picked = Spring.GetTeamRulesParam(teamID, "commChoice")
  local items, chosen, default = {}, nil, nil
  for _, o in ipairs(options) do
    if o.defID == picked then chosen = o.id end
    if o.id == DEFAULT_COMMANDER then default = o.id end
    items[#items + 1] = jsonObj({ field("id", jsonStr(o.id)), field("name", jsonStr(o.name)),
      field("def", jsonStr(o.def)), field("chassis", jsonStr(o.chassis)) })
  end
  local key = "open|" .. tostring(chosen)
  if key == lastCommanders then return end
  lastCommanders = key
  local fields = { field("open", jsonBool(true)), field("options", jsonList(items)) }
  if default then fields[#fields + 1] = field("default", jsonStr(default)) end
  if chosen then fields[#fields + 1] = field("chosen", jsonStr(chosen)) end
  queueLine(message("commanders", fields))
end

-- SendLuaRulesMsg wirkt immer fuer den eigenen Spieler; fuer andere kann niemand waehlen.
local function handleCommander(msg)
  local teamID, options = commanderWindow()
  if not teamID then
    return sendError("no_choice", "Commanderwahl nur als Spieler vor Spielbeginn")
  end
  for _, o in ipairs(options) do
    if o.id == msg.commander then
      Spring.SendLuaRulesMsg("customcomm:" .. o.id)
      Spring.SendCommands("say a:I choose: " .. (o.name:gsub("%c", " ")) .. "!")
      return
    end
  end
  sendError("bad_commander", "commander: eine id aus commanders.options")
end

---------------------------------------------------------------------------
-- Startposition vor Spielbeginn (wie LuaUI/Widgets/minimap_startbox_new.lua) und Pause
---------------------------------------------------------------------------

-- Eigenes Team, solange die Partie eine Startposition verlangt und sie waehlbar ist (startPosType 2,
-- nicht fixedstartpos, kein Zuschauer, keine Wiederholung, vor Spielbeginn). Sonst nil.
local function startWindow()
  local teamID = ownTeam()
  if not teamID or Spring.IsReplay() or phase() ~= "pregame" or Game.startPosType ~= START_CHOOSE
    or tostring((Spring.GetModOptions() or {}).fixedstartpos) == "1" then return nil end
  return teamID
end

local function point(x, z) return jsonList({ jsonNum(x), jsonNum(z) }) end

-- Flaeche und empfohlene Punkte des eigenen Teams aus den GameRulesParams von start_boxes.lua; ohne
-- start_box_id oder mit shuffleMode "disable" ist keine Flaeche vorgeschrieben.
local function startArea(teamID)
  local boxes, points = {}, {}
  local box = Spring.GetTeamRulesParam(teamID, "start_box_id")
  if not box then return boxes, points end
  local get = Spring.GetGameRulesParam
  if get("shuffleMode") ~= "disable" then
    for i = 1, get("startbox_n_" .. box) or 0 do
      local suffix = box .. "_" .. i
      local polygon = {}
      for j = 1, get("startbox_polygon_" .. suffix) or 0 do
        local x, z = get("startbox_polygon_x_" .. suffix .. "_" .. j), get("startbox_polygon_z_" .. suffix .. "_" .. j)
        if x and z then polygon[#polygon + 1] = point(x, z) end
      end
      if #polygon >= 3 then boxes[#boxes + 1] = jsonList(polygon) end
    end
  end
  for i = 1, get("startpos_n_" .. box) or 0 do
    local x, z = get("startpos_x_" .. box .. "_" .. i), get("startpos_z_" .. box .. "_" .. i)
    if x and z then points[#points + 1] = point(x, z) end
  end
  return boxes, points
end

local function startboxMessage(open, boxes, points, chosen)
  local fields = { field("open", jsonBool(open)), field("boxes", jsonList(boxes)), field("points", jsonList(points)) }
  if chosen then fields[#fields + 1] = field("chosen", chosen) end
  return message("startbox", fields)
end

-- startbox bei jeder Aenderung; chosen ist die von den Spielregeln angenommene Position.
function updateStartbox()
  local teamID = startWindow()
  if not teamID then
    if lastStartbox and lastStartbox ~= "closed" then
      lastStartbox = "closed"
      queueLine(startboxMessage(false, {}, {}))
    end
    return
  end
  local chosen
  if Spring.GetTeamRulesParam(teamID, "valid_startpos") == 1 then
    local x, y, z = Spring.GetTeamStartPosition(teamID)
    if x and not (x == 0 and z == 0) and x >= 0 and z >= 0 then chosen = jsonPos(x, y, z) end
  end
  local boxes, points = startArea(teamID)
  local line = startboxMessage(true, boxes, points, chosen)
  if line == lastStartbox then return end
  lastStartbox = line
  queueLine(line)
end

-- ready = false: Zero-K meldet den Spieler mit Position selbst bereit (init_auto_ready.lua); bis zum
-- Start darf er neu waehlen. Ausserhalb der Flaeche verwerfen die Spielregeln (AllowStartPosition).
local function handleStartpos(msg)
  if not startWindow() then
    return sendError("no_choice", "Startposition nur vor Spielbeginn und wenn die Partie sie verlangt")
  end
  local x, _, z = parseTarget(msg.target)
  if not x then return sendError("bad_target", "target: drei endliche Zahlen innerhalb der Karte") end
  Spring.RequestStartPosition(x, Spring.GetGroundHeight(x, z), z, false)
end

-- Absoluter Wert, deshalb wiederholbar; die Bestaetigung ist game.paused.
local function handlePause(msg)
  if not ownTeam() or phase() ~= "running" then
    return sendError("not_running", "Pause nur im laufenden Spiel und nicht als Zuschauer")
  end
  if type(msg.paused) ~= "boolean" then return sendError("bad_param", "paused: true oder false") end
  Spring.SendCommands(msg.paused and "pause 1" or "pause 0")
end

-- Nutzereingabe im Client: dieselbe Meldung wie api_lag_monitor.lua, das Eingaben am Engine-Fenster sieht
-- (game_lagmonitor.lua wertet sie aus; Zuschauer uebergeht es). Je Spielsekunde hoechstens einmal.
local function handleAfk()
  local now = Spring.GetGameSeconds()  -- mit Nachkommastellen, je Frame verschieden
  local second = math.floor(now)
  if second == lastActivity then return end
  lastActivity = second
  Spring.SendLuaRulesMsg("AFK" .. now)
end

---------------------------------------------------------------------------
-- Chat and game messages (G7-008)
---------------------------------------------------------------------------

-- BEGIN CHAT (tests/test_chat.py runs this block with plain Lua 5.1)
-- MAX: bytes of an outgoing chat text, where the engine cuts too (measured headless, also inside a character).
-- JOIN: zero width space (U+200B). The engine drops everything from "//" on in a command (Recoil Action.cpp,
-- Action::Action), so it goes between two adjacent slashes of outgoing text; received lines lose it again.
-- IGNORED and INFO are the lists of gui_chili_proconsole_test.lua (v1.14.10.3):
-- console lines it hides, and engine lines it treats as chat information.
local Chat = {
  MAX = 127,
  JOIN = "\226\128\139",
  KINDS = {
    player_to_allies = "allies", spec_to_allies = "allies", replay_spec_to_allies = "allies",
    player_to_specs = "spectators", spec_to_specs = "spectators", replay_spec_to_specs = "spectators",
    player_to_everyone = "all", spec_to_everyone = "all", replay_spec_to_everyone = "all",
    player_to_player_received = "private", player_to_player_sent = "private",
    autohost = "host", game_message = "game", game_priority_message = "game", other = "console",
  },
  IGNORED = { "Error: OpenGL: source", "added point", "LuaMenuServerMessage", "GroundDetail set to" },
  INFO = { "Speed set to", "following", "Connection attempted", "exited", "is no more", "paused the game",
           "Sync error for", "Cheating is", "GodModeAction", "GlobalLosActionExecutor", "Everything-for-free",
           "resigned" },
}

local function contains(text, list)
  for _, part in ipairs(list) do
    if text:find(part, 1, true) then return true end
  end
  return false
end

-- One line of plain text: no colour codes, control characters, line or direction overrides.
function Chat.plain(text, limit)
  text = cleanText(text, limit)
  text = text:gsub("[%z\1-\31\127]", " "):gsub("\194[\128-\159]", " ")
  text = text:gsub("\226\128[\168-\174]", " "):gsub("\226\129[\166-\169]", " ")
  return text
end

-- Chat text of the client as the engine may get it: one line, never starting like a command ("/..."), and in
-- the channel "all" never redirected by the engine's prefixes "a:" and "s:", with Chat.JOIN inside "//".
-- nil and a reason: nothing left to say, or too long with the joiners (never cut silently).
function Chat.outgoing(channel, text)
  text = Chat.plain(text, Chat.MAX):gsub("^[ /]+", ""):gsub(" +$", "")
  if text == "" then return nil, "empty text" end
  text = text:gsub("//+", function(run) return ("/" .. Chat.JOIN):rep(#run - 1) .. "/" end)
  if #text > Chat.MAX then return nil, "text with // too long" end
  if channel == "allies" then return "say a:" .. text end
  return "say " .. text:gsub("^([aAsS]):", "%1 :")
end

function Chat.handle(msg)
  if (msg.channel ~= "all" and msg.channel ~= "allies") or type(msg.text) ~= "string" then
    return sendError("bad_param", "say: channel all oder allies und text als Zeichenkette")
  end
  local command, reason = Chat.outgoing(msg.channel, msg.text)
  if not command then return sendError("bad_param", "say: " .. reason) end
  Spring.SendCommands(command)
end

-- The console line of ZK unit_morph_finished.lua as a pattern: the widget morph_notice of the client writes it.
function Chat.isMorphLine(text)
  if not (WG and WG.Translate) or not ownTeam() then return false end
  local line = WG.Translate("interface", "morph_complete", { old = "\1", new = "\2" })
  if type(line) ~= "string" or not (line:find("\1", 1, true) and line:find("\2", 1, true)) then return false end
  line = line:gsub("%p", "%%%0"):gsub("[\1\2]", ".+")
  return text:find("^" .. line .. "$") ~= nil
end

function Chat.unitName(unitDefID, unitID)
  local ud = unitDefID and UnitDefs[unitDefID]
  if not ud then return nil end
  local human = Spring.Utilities and Spring.Utilities.GetHumanName
  return Chat.plain((human and human(ud, unitID)) or ud.humanName or ud.name, 128)
end

-- Own unit destroyed because it morphed (gadget unit_morph.lua sets wasMorphedTo before): both names wait for
-- the next snapshot, also while the send buffer is full.
function Chat.morphed(unitID, unitDefID, unitTeam)
  if not connected or unitTeam ~= ownTeam() then return end
  local newID = Spring.GetUnitRulesParam(unitID, "wasMorphedTo")
  if not newID then return end
  local old, new = Chat.unitName(unitDefID, unitID), Chat.unitName(Spring.GetUnitDefID(newID), newID)
  if not old or not new then return end
  Warn.morphs[#Warn.morphs + 1] = jsonObj({ field("old", jsonStr(old)), field("new", jsonStr(new)) })
end

-- chat line of a message prepared by LuaUI/chat_preprocess.lua (mute and ignore are applied before), or nil
-- for lines the player does not see in Zero-K and for the bridge's own log lines.
function Chat.line(msg)
  local kind = Chat.KINDS[msg.msgtype]
  local text = msg.text
  if not kind or type(text) ~= "string" then return nil end
  if msg.msgtype == "game_message" and Chat.isMorphLine(text) then return nil end
  if kind == "console" then
    if text:find("ZKG Bridge", 1, true) then return nil end  -- own log lines, never a player's chat
    if contains(text, Chat.IGNORED) then return nil end
    if contains(text, Chat.INFO) or (text:find("left the game", 1, true) and text:find("Player", 1, true)) then
      kind = "game"
    end
  end
  local name
  if msg.playername and msg.argument and msg.msgtype ~= "player_to_player_sent" then
    name, text = Chat.plain(msg.playername), msg.argument
  elseif kind == "host" then
    text = msg.argument or text
  end
  text = Chat.plain(text)
  local joined
  repeat text, joined = text:gsub("/" .. Chat.JOIN .. "/", "//") until joined == 0
  if not text:find("%S") then return nil end
  return kind, text, name, name and msg.player and msg.player.spec == true
end

-- Dropped, not queued, while the send buffer is full.
function Chat.report(msg)
  if not connected or #outbuf > OUT_SOFT then return end
  local kind, text, name, spec = Chat.line(msg)
  if not kind then return end
  local fields = { field("frame", jsonNum(math.max(0, Spring.GetGameFrame()))), field("kind", jsonStr(kind)),
                   field("text", jsonStr(text)) }
  if name then
    fields[#fields + 1] = field("name", jsonStr(name))
    fields[#fields + 1] = field("spectator", jsonBool(spec))
  end
  queueLine(message("chat", fields))
end
-- END CHAT

-- BEGIN SHARE (tests/test_share.py runs this block with plain Lua 5.1)
-- Player list and sharing with allies after gui_chili_crudeplayerlist.lua and gui_chili_share.lua (v1.14.10.3).
-- One list of rows decides both what the client may show as possible and what the bridge accepts. Only IDs,
-- bounded numbers and fixed words reach the engine; the only free text is the announcement, which goes
-- through Chat.outgoing.
local Share = {
  INTERVAL = 1.0,           -- seconds between two looks at the players
  MAX_AMOUNT = 10000000,    -- metal or energy of one gift (also: everything in the storage)
  LAG = 2,                  -- seconds of ping from which a player counts as lagging
  ACTIONS = { units = true, metal = true, energy = true, invite = true, accept = true, kick = true, leave = true },
}

-- Mod option sharemode: "invite" (default), "all" (merging is permanent), "none".
function Share.mode()
  local mode = (Spring.GetModOptions() or {}).sharemode
  if mode == nil or mode == "" then return "invite" end
  return tostring(mode)
end

-- Open squad invitations to this player: inviting player -> seconds left.
function Share.invites(me)
  local list = {}
  for i = 1, Spring.GetPlayerRulesParam(me, "commshare_invitecount") or 0 do
    local id = Spring.GetPlayerRulesParam(me, "commshare_invite_" .. i .. "_id")
    local left = Spring.GetPlayerRulesParam(me, "commshare_invite_" .. i .. "_timeleft")
    if id and left and left > 1 then list[id] = left end
  end
  return list
end

-- What this player may do with a row now.
function Share.actions(row, my)
  local list = {}
  if not my.playing or row.state == "dead" or row.ally ~= my.ally then return list end
  local function add(...)
    for _, action in ipairs({ ... }) do list[#list + 1] = action end
  end
  if row.player == my.player then
    if my.mode == "invite" and not row.leader and row.squad > 1 then add("leave") end
  elseif row.team == my.team then
    -- game_share_mode.lua forbids unmerging with "all"; Zero-K offers kick in "invite" only.
    if my.mode == "invite" and my.leader and row.player >= 0 then add("kick") end
  elseif row.ai then
    add("units", "metal", "energy")
  elseif row.leader then
    if my.mode ~= "none" then add(row.invite and "accept" or "invite") end
    add("units", "metal", "energy")
  end
  return list
end

-- One row per player that is not a spectator, one per team without such a player (AI, or gone: dead). A team
-- emptied by joining a squad (isCommsharing, game_share_mode.lua) gets none: its player has a row already.
function Share.rows()
  local me, myTeam = Spring.GetMyPlayerID(), Spring.GetMyTeamID()
  local playing = ownTeam() ~= nil and phase() == "running"
  local invites = playing and Share.invites(me) or {}
  local members = {}
  for _, id in ipairs(Spring.GetPlayerList() or {}) do
    local name, active, spec, teamID, _, ping, cpu = Spring.GetPlayerInfo(id, false)
    if name and not spec then
      members[teamID] = members[teamID] or {}
      table.insert(members[teamID], { id = id, name = name, active = active, ping = ping or 0, cpu = cpu or 0 })
    end
  end
  local my = { player = me, team = myTeam, ally = Spring.GetMyAllyTeamID(), playing = playing, mode = Share.mode(),
               leader = select(2, Spring.GetTeamInfo(myTeam, false)) == me }
  local gaia, rows = Spring.GetGaiaTeamID(), {}
  for _, teamID in ipairs(Spring.GetTeamList()) do
    if teamID ~= gaia then
      local _, leader, dead, isAI, _, ally = Spring.GetTeamInfo(teamID, false)
      dead = dead or Spring.GetTeamRulesParam(teamID, "isDead") == 1
      local ai = (isAI or Spring.GetTeamRulesParam(teamID, "initAI")) and true or false
      local list = members[teamID] or {}
      if #list == 0 and not Spring.GetTeamRulesParam(teamID, "isCommsharing") then
        local name
        if ai then
          name = select(2, Spring.GetAIInfo(teamID)) or Spring.GetTeamRulesParam(teamID, "initAIName")
        else
          if not leader or leader < 0 then leader = Spring.GetTeamRulesParam(teamID, "initLeaderID") end
          name = leader and Spring.GetPlayerInfo(leader, false)
        end
        rows[#rows + 1] = { player = -1, team = teamID, ally = ally, ai = ai, name = name or ("Team " .. teamID),
                            leader = false, squad = 0, state = (dead or not ai) and "dead" or "" }
      end
      for _, p in ipairs(list) do
        local state = ""
        if dead then state = "dead"
        elseif not p.active then state = "waiting"
        elseif p.ping > Share.LAG then state = "lagging"
        elseif (Spring.GetPlayerRulesParam(p.id, "lagmonitor_lagging") or 0) == 1 then state = "afk" end
        rows[#rows + 1] = { player = p.id, team = teamID, ally = ally, ai = false, name = p.name,
                            leader = p.id == leader, squad = #list, state = state, ping = p.ping, cpu = p.cpu,
                            invite = invites[p.id] }
      end
    end
  end
  for _, row in ipairs(rows) do
    row.me = row.player == me
    row.actions = Share.actions(row, my)
  end
  table.sort(rows, function(a, b)
    if a.team ~= b.team then return a.team < b.team end
    return a.player < b.player
  end)
  return rows
end

function Share.encode(row)
  local actions = {}
  for i, action in ipairs(row.actions) do actions[i] = jsonStr(action) end
  local fields = {
    field("player", jsonNum(row.player)), field("team", jsonNum(row.team)), field("ally_team", jsonNum(row.ally)),
    field("name", jsonStr(Chat.plain(row.name, 64))), field("ai", jsonBool(row.ai)),
    field("me", jsonBool(row.me)), field("leader", jsonBool(row.leader)), field("state", jsonStr(row.state)),
    field("actions", jsonList(actions)),
  }
  if row.ping then
    -- Rounded, so that jitter alone does not send the list again.
    fields[#fields + 1] = field("ping", jsonNum(math.floor(math.max(0, row.ping) * 100 + 0.5) * 10))
    fields[#fields + 1] = field("cpu", jsonNum(math.floor(math.max(0, row.cpu) * 20 + 0.5) * 5))
  end
  if row.invite then fields[#fields + 1] = field("invite", jsonNum(math.floor(row.invite))) end
  return jsonObj(fields)
end

-- players on connect and on every change; left out while the send buffer is full.
function Share.report()
  Share.wait = 0
  if #outbuf > OUT_SOFT then return end
  local list = {}
  for i, row in ipairs(Share.rows()) do list[i] = Share.encode(row) end
  local text = jsonList(list)
  if text == Share.last then return end
  Share.last = text
  queueLine(message("players", { field("players", text) }))
end

function Share.update(dt)
  Share.wait = (Share.wait or 0) + dt
  if Share.wait >= Share.INTERVAL then Share.report() end
end

-- Chat note to the allies as Zero-K writes it; with a name too long for the engine the team number stands for it.
function Share.announce(before, row, after)
  local name = Chat.plain(row.name, 40) .. (row.squad > 1 and "'s squad" or "")
  local command = Chat.outgoing("allies", before .. name .. after)
    or Chat.outgoing("allies", before .. "team " .. row.team .. after)
  if command then Spring.SendCommands(command) end
end

-- All given units must be own, living and exactly the engine selection, which is what the engine hands over.
function Share.units(msg, row)
  local ids = parseUnits(msg.units, 1)
  if not ids or #ownUnits(ids) ~= #ids then
    return sendError("bad_units", "units: 1-256 different own living units")
  end
  applySelection(ids)
  if not isSelected(ids) then
    restoreSelection()
    return sendError("bad_units", "units: the engine selection differs, nothing given")
  end
  Share.announce("I gave " .. #ids .. (#ids == 1 and " unit to " or " units to "), row, ".")
  Spring.ShareResources(row.team, "units")
  local given, kept = {}, {}
  for _, unitID in ipairs(ids) do given[unitID] = true end
  for _, unitID in ipairs(mirrored or {}) do
    if not given[unitID] then kept[#kept + 1] = unitID end
  end
  mirrored = kept
  restoreSelection()
end

function Share.resource(msg, row)
  local kind, amount = msg.action, msg.amount
  if not (isInteger(amount) and amount >= 1 and amount <= Share.MAX_AMOUNT) then
    return sendError("bad_param", "share: amount is an integer from 1 to " .. Share.MAX_AMOUNT)
  end
  local current = Spring.GetTeamResources(Spring.GetMyTeamID(), kind)
  local give = math.min(amount, current or 0)
  if give < 1 then return sendError("bad_param", "share: no " .. kind .. " to give") end
  Share.announce("I gave " .. math.floor(give) .. " " .. kind .. " to ", row, ".")
  Spring.ShareResources(row.team, kind, give)
end

function Share.handle(msg)
  if not ownTeam() or phase() ~= "running" then
    return sendError("not_running", "sharing needs a running match and a player")
  end
  local action = msg.action
  if type(action) ~= "string" or not Share.ACTIONS[action] then
    return sendError("bad_param", "share: unknown action")
  end
  if not (isInteger(msg.team) and isInteger(msg.player)) then
    return sendError("bad_param", "share: team and player are integers")
  end
  local rows, row, mine = Share.rows(), nil, nil
  for _, entry in ipairs(rows) do
    if entry.team == msg.team and entry.player == msg.player then row = entry end
    if entry.me then mine = entry end
  end
  local allowed = false
  for _, entry in ipairs(row and row.actions or {}) do allowed = allowed or entry == action end
  if not allowed then return sendError("bad_param", "share: " .. action .. " is not possible with this player now") end
  Share.wait = Share.INTERVAL  -- report soon
  if action == "units" then return Share.units(msg, row) end
  if action == "metal" or action == "energy" then return Share.resource(msg, row) end
  -- Squad control: LuaRules/Gadgets/game_share_mode.lua checks again; the IDs are those of the row found above.
  if action == "invite" then
    local leads = row.squad > 1
    local text = Chat.plain(row.name, 40)
    local command = Chat.outgoing("allies", leads and ("I invited " .. text .. "'s squad to a merger.")
      or ("I invited " .. text .. " to join my squad."))
    if command then Spring.SendCommands(command) end
    Spring.SendLuaRulesMsg(string.format("sharemode invite %d", row.player))
  elseif action == "accept" then
    Spring.SendLuaRulesMsg(string.format("sharemode accept %d", row.player))
  elseif action == "kick" then
    local command = Chat.outgoing("allies", "I kicked " .. Chat.plain(row.name, 40) .. " from my squad.")
    if command then Spring.SendCommands(command) end
    Spring.SendLuaRulesMsg(string.format("sharemode kick %d", row.player))
  else
    local leader = select(2, Spring.GetTeamInfo(mine.team, false))
    local name = leader and leader >= 0 and Spring.GetPlayerInfo(leader, false)
    local command = Chat.outgoing("allies", "I left " .. Chat.plain(name or ("team " .. mine.team), 40) .. "'s squad.")
    if command then Spring.SendCommands(command) end
    Spring.SendLuaRulesMsg("sharemode unmerge")
  end
end
-- END SHARE

local function handleLine(line)
  local ok, msg = pcall(jsonDecode, line)
  if not ok or type(msg) ~= "table" or msg == NULL or not line:match("^%s*{") then
    return sendError("bad_json", "Zeile ist kein JSON-Objekt")
  end
  if msg.protocol_version ~= PROTOCOL_VERSION then
    return sendError("bad_version", "protocol_version muss " .. PROTOCOL_VERSION .. " sein")
  end
  if msg.msg == "command" then return handleCommand(msg) end
  if msg.msg == "select" then return handleSelect(msg) end
  if msg.msg == "group" then return handleGroup(msg) end
  if msg.msg == "commander" then return handleCommander(msg) end
  if msg.msg == "startpos" then return handleStartpos(msg) end
  if msg.msg == "pause" then return handlePause(msg) end
  if msg.msg == "afk" then return handleAfk() end
  if msg.msg == "say" then return Chat.handle(msg) end
  if msg.msg == "share" then return Share.handle(msg) end
  sendError("bad_message", "only command, select, group, commander, startpos, pause, say, share and afk are allowed")
end

local function receive()
  local closed = false
  if #inbuf < MAX_IN then
    local ok, data, err, partial = pcall(function() return client:receive(MAX_IN - #inbuf) end)
    if not ok then closeClient(); return end
    inbuf = inbuf .. (data or partial or "")
    closed = not data and err ~= "timeout"
  end
  for _ = 1, MAX_LINES_PER_UPDATE do
    if not connected then return end
    local i = inbuf:find("\n", 1, true)
    if (i and i - 1 > MAX_LINE) or (not i and #inbuf > MAX_LINE) then
      sendError("line_too_long", "Zeile laenger als " .. MAX_LINE .. " Bytes")
      flush()
      closeClient()
      return
    end
    if not i then break end
    local line = inbuf:sub(1, i - 1)
    inbuf = inbuf:sub(i + 1)
    local ok, err = pcall(handleLine, line)
    if not ok then
      Spring.Echo("ZKG Bridge: Befehlsfehler: " .. tostring(err))
      sendError("internal", "Befehl nicht verarbeitet")
    end
  end
  if closed then closeClient() end
end

---------------------------------------------------------------------------
-- Verbindung und Takt
---------------------------------------------------------------------------

-- Fehlgeschlagener Verbindungsaufbau (Client nicht gestartet, TCPAllowConnect, ...).
local function connectFailed(reason)
  logOnce("offline", string.format("keine Verbindung zu %s:%d (%s), neuer Versuch alle %d s",
    HOST, PORT, tostring(reason), RECONNECT_INTERVAL))
  closeClient()
end

local function onConnected()
  resetSession()
  connecting, connected = false, true
  logOnce("connected", string.format("verbunden mit %s:%d", HOST, PORT))
  greet()
  Share.last = nil
  Share.report()
end

local function tryConnect()
  if not (socket and socket.tcp) then
    logOnce("nosocket", "kein socket.tcp in LuaUI, keine Verbindung moeglich")
    return
  end
  if not client then
    local c, cerr = socket.tcp()
    if not c then return connectFailed(cerr) end
    c:settimeout(0)
    client = c
    connecting = true
    -- Nur beim ersten Versuch: so ist auch ein haengender Aufbau sichtbar.
    if not logState then logOnce("connecting", string.format("verbinde mit %s:%d", HOST, PORT)) end
    local ok, err = c:connect(HOST, PORT)
    if ok == 1 then
      onConnected()
      return
    elseif err ~= "timeout" and err ~= "Operation already in progress" then
      return connectFailed(err)
    end
  end
  if connecting then
    local _, writable = socket.select(nil, { client }, 0)
    if writable and writable[1] then
      local ok, err = client:connect(HOST, PORT)
      if ok == 1 or err == "already connected" then
        onConnected()
      else
        connectFailed(err)
      end
    end
  end
end

-- Both call-ins come from the Zero-K gadget "Missile Warning" (unit_missilewarn.lua).
function widget:MissileFired(proID, proOwnerID, weaponDefID, impactX, impactY, impactZ, impactFrame, targetID)
  Marks.guarded("fired", proID, weaponDefID, impactX, impactY, impactZ, impactFrame, targetID)
end

function widget:MissileDestroyed(proID)
  Marks.guarded("destroyed", proID)
end

-- Map features may appear only now (gui_highlight_geos.lua rebuilds here as well).
function widget:GamePreload()
  mexCache, mexSent = nil, false
end

-- Console and chat lines, already parsed by Zero-K's widget handler. A failure must not remove the widget.
function widget:AddConsoleMessage(msg)
  pcall(Chat.report, msg)
end

function widget:Update(dt)
  if connected then
    receive()
    if not connected then return end
    updateGame()
    updateCommanders()
    updateStartbox()
    Share.update(dt)
    if not mexSent then
      sinceMex = sinceMex + dt
      if sinceMex >= MEX_INTERVAL then sinceMex = 0; sendMexSpots() end
    end
    sinceStatus = sinceStatus + dt
    if sinceStatus >= STATUS_INTERVAL then
      sinceStatus = 0
      sendStatus()
    end
    local used = sampleSensors(dt)
    used = used + sampleSight(dt, Tuning.SAMPLE_BUDGET - used)
    sensing.together = math.max(sensing.together, used)
    sinceSnapshot = sinceSnapshot + dt
    Features.elapsed = (Features.elapsed or 0) + dt
    if sinceSnapshot >= snapshotInterval then
      sinceSnapshot = sinceSnapshot - snapshotInterval
      if sinceSnapshot >= snapshotInterval then sinceSnapshot = 0 end -- kein Nachholen
      sendSnapshot()
      sendEvents()
    end
    sinceDescs = sinceDescs + dt
    if sinceDescs >= DESC_INTERVAL then
      sinceDescs = 0
      sendDescs(false)
    end
    flush()
  else
    sinceTry = sinceTry + dt
    if connecting or sinceTry >= RECONNECT_INTERVAL then
      if not connecting then sinceTry = 0 end
      local ok, err = pcall(tryConnect)
      if not ok then connectFailed(err) end
    end
  end
end

---------------------------------------------------------------------------
-- Start phase before the match
---------------------------------------------------------------------------

-- game.start (PROTOCOL.md) with the cases of the start text in LuaRules/Gadgets/init_auto_ready.lua.
-- label: engine text ("Choose start pos", "Waiting for players...", "Starting in <seconds>").
-- Returns nil where Zero-K draws no text (mod option fixedstartpos).
local function encodeStart(label, playerStates)
  if tostring((Spring.GetModOptions() or {}).fixedstartpos) == "1" then return nil end
  local nums = {}
  for num in pairs(playerStates) do nums[#nums + 1] = num end
  table.sort(nums) -- stable order: game is sent on change only
  local waiting = {}
  for _, num in ipairs(nums) do
    local name, active, spec, teamID = Spring.GetPlayerInfo(num, false)
    if name and not spec and not select(4, Spring.GetTeamInfo(teamID, false)) then
      local x = Spring.GetTeamStartPosition(teamID)
      local state
      if not active then
        state = "missing"
      elseif playerStates[num] ~= "ready" and not (x and x > 0) then
        state = "notready"
      end
      if state then
        waiting[#waiting + 1] = jsonObj({ field("name", jsonStr(cleanText(name))), field("state", jsonStr(state)) })
      end
    end
  end
  local alone = #(Spring.GetPlayerList() or {}) <= 1
  local choosing = label:find("Choose", 1, true) ~= nil
  local seconds = tonumber(label:match("^Starting in (%d+)"))
  local stage
  if #waiting > 0 and (alone or choosing) then
    stage = "choose"
  elseif choosing then
    stage = "starting"
  elseif seconds then
    stage = "countdown"
  else
    stage = "waiting"
  end
  local fields = { field("stage", jsonStr(stage)) }
  if stage == "countdown" then fields[#fields + 1] = field("countdown", jsonNum(seconds)) end
  if #waiting > 0 and not alone then fields[#fields + 1] = field("waiting", jsonList(waiting)) end
  return jsonObj(fields)
end

---------------------------------------------------------------------------
-- Call-ins der Engine
---------------------------------------------------------------------------

-- Called every drawn frame until the countdown has run out. Must return nothing: a true result would keep
-- the call from LuaRules, where Zero-K marks players ready and forces the start.
function widget:GameSetup(label, ready, playerStates)
  local ok, result = pcall(encodeStart, tostring(label), playerStates or {})
  if ok then
    startField = result
  elseif not startFailed then
    startFailed = true
    Spring.Echo("ZKG Bridge: start phase not readable: " .. tostring(result))
  end
end

function widget:CommandsChanged()
  Avoid.guarded("commandsChanged")
end

function widget:CommandNotify(cmdID, params)
  return Avoid.guarded("commandNotify", cmdID, params)
end

-- A failure of the building starter must not remove the widget.
function ZkState.guarded(name, ...)
  local ok, err = pcall(ZkState[name], ...)
  if not ok and not ZkState.failed[name] then
    ZkState.failed[name] = true
    Spring.Echo("ZKG Bridge: " .. name .. " error: " .. tostring(err))
  end
end

function widget:GameFrame(frame)
  Avoid.guarded("gameFrame", frame)
  ZkState.guarded("removeStarted", frame)
end

function widget:UnitCreated(unitID, unitDefID, unitTeam)
  ZkState.guarded("unitCreated", unitID, unitTeam)
end

function widget:UnitFinished()
  ZkState.guarded("dropStarted")
end

function widget:UnitTaken(unitID)
  Avoid.guarded("taken", unitID)
end

function widget:Initialize()
  Avoid.guarded("init")
  Spring.Echo("ZKG Bridge: Befehlsweg ueber widgetHandler:CommandNotify "
    .. (widgetHandler.CommandNotify and "aktiv" or "FEHLT, Befehle gehen an den Widgets vorbei"))
end

function widget:GameOver(winningAllyTeams)
  if connected then winners = winningAllyTeams or {} end
end

function widget:UnitDestroyed(unitID, unitDefID, unitTeam)
  sensing.values[unitID] = nil -- die ID kann neu vergeben werden
  if sensing.found then sensing.found[unitID] = nil end
  unitDestroyed(unitID, unitTeam)
  pcall(Chat.morphed, unitID, unitDefID, unitTeam)
  Avoid.guarded("forget", unitID)
  ZkState.guarded("dropStarted")
end

function widget:UnitDamaged(unitID, unitDefID, unitTeam, damage)
  Warn.damaged(unitID, unitDefID, unitTeam, damage)
end

-- Returns nothing: a true result would keep the point from the widgets behind this one.
function widget:MapDrawCmd(playerID, cmdType, px, py, pz, label)
  Info.point(playerID, cmdType, px, py, pz, label)
end

-- Beide Call-ins liefert das Zero-K-Gadget "Explosion and muzzle fire events".
function widget:Barrelfire(px, py, pz, weaponID, ownerID)
  addEvent("muzzle", px, py, pz, weaponID, ownerID)
end

function widget:VisibleExplosion(px, py, pz, weaponID, ownerID)
  addEvent("impact", px, py, pz, weaponID, ownerID)
end

function widget:Shutdown()
  Avoid.guarded("shutdown")
  closeClient()
end
