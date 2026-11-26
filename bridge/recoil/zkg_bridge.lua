-- ZKG Bridge (M2/M3): Loopback-TCP zum Godot-Client. Sendet hello, status, snapshot,
-- unit_created, unit_removed; nimmt command (move) fuer eigene Einheiten an.
-- Nur LuaUI, nichts Synchronisiertes, keine festen Pfade. Protokoll: protocol/PROTOCOL.md (v0).

function widget:GetInfo()
  return {
    name    = "ZKG Bridge",
    desc    = "Zustand an den Godot-Client (127.0.0.1) und move-Befehle zurueck",
    author  = "ZKG",
    date    = "2026-11-26",
    license = "see repository",
    layer   = 0,
    enabled = true,
  }
end

local HOST = "127.0.0.1"
local PORT = 47800
local PROTOCOL_VERSION = 0
local STATUS_INTERVAL = 1.0
local SNAPSHOT_INTERVAL = 0.1
local RECONNECT_INTERVAL = 2.0

local MAX_LINE = 4096                 -- laengste Client-Zeile
local MAX_IN = 8192                   -- Empfangspuffer
local MAX_LINES_PER_UPDATE = 32
local OUT_SOFT = 256 * 1024           -- darueber: Snapshot-Zyklus auslassen
local OUT_HARD = 4 * 1024 * 1024      -- darueber: Verbindung trennen
local MAX_ID_LEN = 64
local MAX_IDS = 4096                  -- gemerkte command-ids je Verbindung
local MAX_SEQ = 2 ^ 53

local client = nil
local connecting = false
local connected = false
local sinceStatus = 0
local sinceSnapshot = 0
local sinceTry = RECONNECT_INTERVAL

-- Zustand je Verbindung
local inbuf, outbuf = "", ""
local known = {}                      -- unitID -> true: dem Client gemeldet
local lastSeq = 0
local seenIds, idRing, idPos = {}, {}, 0

-- Verbindungszustand ins infolog, je Wechsel genau einmal: die Wiederholung alle 2 s bleibt still.
local logState = nil
local function logOnce(state, text)
  if state == logState then return end
  logState = state
  Spring.Echo("ZKG Bridge: " .. text)
end

local function resetSession()
  inbuf, outbuf = "", ""
  known = {}
  lastSeq = 0
  seenIds, idRing, idPos = {}, {}, 0
  sinceStatus, sinceSnapshot = 0, 0
end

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
      if text:sub(pos, pos) == close then pos = pos + 1; return result end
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
    if text:find("^null", pos) then pos = pos + 4; return nil end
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
  local extra = commandId and (',"command_id":' .. jsonStr(commandId)) or ""
  queueLine(string.format('{"protocol_version":%d,"msg":"error","code":%s,"text":%s%s}',
    PROTOCOL_VERSION, jsonStr(code), jsonStr(text), extra))
end

local function sendHello()
  local game = (Game and Game.gameName) or "unknown"
  local map = (Game and Game.mapName) or "unknown"
  local engine = (Engine and ("Recoil " .. tostring(Engine.version))) or "Recoil"
  queueLine(string.format(
    '{"protocol_version":%d,"msg":"hello","protocol":%d,"engine":%s,"game":%s,"map":%s,"map_size":[%d,%d]}',
    PROTOCOL_VERSION, PROTOCOL_VERSION, jsonStr(engine), jsonStr(game), jsonStr(map),
    Game.mapSizeX, Game.mapSizeZ))
end

local function sendStatus()
  local frame = Spring.GetGameFrame()
  queueLine(string.format(
    '{"protocol_version":%d,"msg":"status","text":%s,"frame":%d}',
    PROTOCOL_VERSION, jsonStr("frame " .. frame), frame))
end

---------------------------------------------------------------------------
-- Einheiten
---------------------------------------------------------------------------

-- Eigenes steuerbares Team oder nil (Zuschauer steuert nichts).
local function ownTeam()
  if Spring.GetSpectatingState() then return nil end
  return Spring.GetMyTeamID()
end

local function unitJson(id, visibility)
  local x, y, z = Spring.GetUnitPosition(id)
  if not x then return nil end
  local defName, team, dir = "", -1, 0
  -- Radar-Kontakte bleiben anonym: Typ, Team und Richtung gibt nur Sicht preis.
  if visibility ~= "radar" then
    local defID = Spring.GetUnitDefID(id)
    if defID and UnitDefs[defID] then defName = UnitDefs[defID].name end
    team = Spring.GetUnitTeam(id) or -1
    local fx, _, fz = Spring.GetUnitDirection(id)
    if fx then dir = math.atan2(fx, fz) end
  end
  return string.format('{"id":%d,"defid":%s,"team":%d,"pos":[%.2f,%.2f,%.2f],"dir":%.3f,"visibility":"%s"}',
    id, jsonStr(defName), team, x, y, z, dir, visibility)
end

-- Liste {id, json}: eigene ueber GetTeamUnits, fremde nur bei Verbuendeten, LOS oder Radar.
local function collectUnits()
  local list = {}
  local mine = ownTeam()
  local myAllyTeam = Spring.GetMyAllyTeamID()
  local function add(id, visibility)
    local json = unitJson(id, visibility)
    if json then list[#list + 1] = { id = id, json = json } end
  end
  if mine then
    for _, id in ipairs(Spring.GetTeamUnits(mine) or {}) do add(id, "own") end
  end
  for _, id in ipairs(Spring.GetAllUnits() or {}) do
    local team = Spring.GetUnitTeam(id)
    if not (mine and team == mine) then
      if Spring.GetUnitAllyTeam(id) == myAllyTeam then
        add(id, "ally")
      else
        local los = Spring.GetUnitLosState(id, myAllyTeam)
        if los and los.los then
          add(id, "enemy")
        elseif los and los.radar then
          add(id, "radar")
        end
      end
    end
  end
  return list
end

local function sendSnapshot()
  if #outbuf > OUT_SOFT then return end -- Client haengt: known bleibt, Differenz folgt spaeter
  local frame = Spring.GetGameFrame()
  local list = collectUnits()
  local now, units = {}, {}
  for i, u in ipairs(list) do
    now[u.id] = true
    units[i] = u.json
  end
  for id in pairs(known) do
    if not now[id] then
      queueLine(string.format('{"protocol_version":%d,"msg":"unit_removed","frame":%d,"id":%d}',
        PROTOCOL_VERSION, frame, id))
    end
  end
  for _, u in ipairs(list) do
    if not known[u.id] then
      queueLine(string.format('{"protocol_version":%d,"msg":"unit_created","frame":%d,"unit":%s}',
        PROTOCOL_VERSION, frame, u.json))
    end
  end
  known = now
  queueLine(string.format('{"protocol_version":%d,"msg":"snapshot","frame":%d,"units":[%s]}',
    PROTOCOL_VERSION, frame, table.concat(units, ",")))
end

---------------------------------------------------------------------------
-- Befehle
---------------------------------------------------------------------------

local function isFinite(n) return type(n) == "number" and n == n and n > -math.huge and n < math.huge end
local function isInteger(n) return isFinite(n) and n == math.floor(n) end

local function rememberId(id)
  idPos = idPos % MAX_IDS + 1
  if idRing[idPos] then seenIds[idRing[idPos]] = nil end
  idRing[idPos] = id
  seenIds[id] = true
end

local function handleCommand(msg)
  local id = msg.id
  if type(id) ~= "string" or #id < 1 or #id > MAX_ID_LEN or not id:match("^[%w_%.:%-]+$") then
    return sendError("bad_id", "id: 1-64 Zeichen aus A-Z a-z 0-9 _ . : -")
  end
  if seenIds[id] then return sendError("duplicate_id", "id schon verwendet", id) end
  local seq = msg.seq
  if not isInteger(seq) or seq < 1 or seq > MAX_SEQ or seq <= lastSeq then
    return sendError("bad_seq", "seq muss eine aufsteigende Ganzzahl ab 1 sein", id)
  end
  lastSeq = seq
  rememberId(id)
  if msg.type ~= "move" then return sendError("bad_type", "nur move ist erlaubt", id) end
  local unit = msg.unit
  if not isInteger(unit) or unit < 0 or unit >= Game.maxUnits then
    return sendError("bad_unit", "unit ist keine Einheiten-ID", id)
  end
  local t = msg.target
  if type(t) ~= "table" or t.n ~= 3 or not (isFinite(t[1]) and isFinite(t[2]) and isFinite(t[3])) then
    return sendError("bad_target", "target braucht drei endliche Zahlen", id)
  end
  local x, z = t[1], t[3]
  if x < 0 or x > Game.mapSizeX or z < 0 or z > Game.mapSizeZ then
    return sendError("bad_target", "target liegt ausserhalb der Karte", id)
  end
  -- Gleiche Antwort fuer fremde, unsichtbare und nicht vorhandene Einheiten.
  local mine = ownTeam()
  if not mine or Spring.GetUnitTeam(unit) ~= mine then
    return sendError("not_own_unit", "unit " .. unit .. " is not owned", id)
  end
  local y = Spring.GetGroundHeight(x, z)
  if not Spring.GiveOrderToUnit(unit, CMD.MOVE, { x, y, z }, 0) then
    return sendError("order_rejected", "Engine lehnt den Befehl ab", id)
  end
  queueLine(string.format(
    '{"protocol_version":%d,"msg":"status","text":"accepted","command_id":%s,"frame":%d}',
    PROTOCOL_VERSION, jsonStr(id), Spring.GetGameFrame()))
end

local function handleLine(line)
  local ok, msg = pcall(jsonDecode, line)
  if not ok or type(msg) ~= "table" then return sendError("bad_json", "Zeile ist kein JSON-Objekt") end
  if msg.protocol_version ~= PROTOCOL_VERSION then
    return sendError("bad_version", "protocol_version muss 0 sein")
  end
  if msg.msg ~= "command" then return sendError("bad_message", "nur command ist erlaubt") end
  handleCommand(msg)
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
  sendHello()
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

function widget:Update(dt)
  if connected then
    receive()
    if not connected then return end
    sinceStatus = sinceStatus + dt
    if sinceStatus >= STATUS_INTERVAL then
      sinceStatus = 0
      sendStatus()
    end
    sinceSnapshot = sinceSnapshot + dt
    if sinceSnapshot >= SNAPSHOT_INTERVAL then
      sinceSnapshot = sinceSnapshot - SNAPSHOT_INTERVAL
      if sinceSnapshot >= SNAPSHOT_INTERVAL then sinceSnapshot = 0 end -- kein Nachholen
      sendSnapshot()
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

function widget:Shutdown()
  closeClient()
end
