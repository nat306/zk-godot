-- ZKG Bridge (M1): Loopback-TCP zum Godot-Client, sendet hello und je Sekunde status.
-- Nichts Synchronisiertes, keine festen Pfade. Protokoll: protocol/PROTOCOL.md (v0).

function widget:GetInfo()
  return {
    name    = "ZKG Bridge",
    desc    = "Sendet hello und status per TCP an den Godot-Client (127.0.0.1)",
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
local RECONNECT_INTERVAL = 2.0

local client = nil
local connecting = false
local connected = false
local sinceStatus = 0
local sinceTry = RECONNECT_INTERVAL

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

local function closeClient()
  if client then pcall(function() client:close() end) end
  client, connecting, connected = nil, false, false
end

local function sendLine(line)
  if not connected then return end
  local ok, sent, err = pcall(function() return client:send(line .. "\n") end)
  if not ok or (sent == nil and err ~= "timeout") then closeClient() end
end

local function sendHello()
  local game = (Game and Game.gameName) or "unknown"
  local map = (Game and Game.mapName) or "unknown"
  local engine = (Engine and ("Recoil " .. tostring(Engine.version))) or "Recoil"
  sendLine(string.format(
    '{"protocol_version":%d,"msg":"hello","protocol":%d,"engine":%s,"game":%s,"map":%s}',
    PROTOCOL_VERSION, PROTOCOL_VERSION, jsonStr(engine), jsonStr(game), jsonStr(map)))
end

local function sendStatus()
  local frame = Spring.GetGameFrame()
  sendLine(string.format(
    '{"protocol_version":%d,"msg":"status","text":%s,"frame":%d}',
    PROTOCOL_VERSION, jsonStr("frame " .. frame), frame))
end

local function tryConnect()
  if not (socket and socket.tcp) then return end
  if not client then
    local c = socket.tcp()
    if not c then return end
    c:settimeout(0)
    client = c
    connecting = true
    local ok, err = c:connect(HOST, PORT)
    if ok == 1 then
      connecting, connected = false, true
      sendHello()
      return
    elseif err ~= "timeout" and err ~= "Operation already in progress" then
      closeClient()
      return
    end
  end
  if connecting then
    local _, writable = socket.select(nil, { client }, 0)
    if writable and writable[1] then
      local ok, err = client:connect(HOST, PORT)
      if ok == 1 or err == "already connected" then
        connecting, connected = false, true
        sendHello()
      else
        closeClient()
      end
    end
  end
end

function widget:Update(dt)
  if connected then
    sinceStatus = sinceStatus + dt
    if sinceStatus >= STATUS_INTERVAL then
      sinceStatus = 0
      sendStatus()
    end
  else
    sinceTry = sinceTry + dt
    if connecting or sinceTry >= RECONNECT_INTERVAL then
      if not connecting then sinceTry = 0 end
      local ok = pcall(tryConnect)
      if not ok then closeClient() end
    end
  end
end

function widget:Shutdown()
  closeClient()
end
