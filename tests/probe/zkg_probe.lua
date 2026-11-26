function widget:GetInfo()
  return { name = "ZKG Probe", desc = "ZKG-71: liest den Chili-Baum nur lesend aus und misst ihn", layer = 2000, enabled = true }
end

-- Nur lesend: keine Befehle, keine Auswahl, kein Schreiben in Chili-Objekte. Ausgabe: zkg_probe.jsonl und
-- zkg_tree_<phase>.json im Schreibordner. Nie in einer Spielinstallation verwenden.
local PERIOD = 0.1
local FIELDS = { "x", "y", "width", "height", "padding", "clientArea", "scrollPosX", "scrollPosY", "caption", "text",
  "file", "file2", "tooltip", "value", "min", "max", "checked", "color", "backgroundColor", "bars" }
local STATES = { "pressed", "hovered", "chosen", "enabled", "focused", "checked" }

local timer = Spring.GetTimerMicros or Spring.GetTimer
-- Recoil (Linux, gemessen in ZKG-71): DiffTimers zweier Mikrosekunden-Timer liefert Millisekunden, sonst Sekunden
local SCALE = Spring.GetTimerMicros and 1 or 1000
local function ms(a) return Spring.DiffTimers(timer(), a) * SCALE end

local ids, nextId = setmetatable({}, { __mode = "k" }), 0
local prev, last, lastPhase, lastDump = {}, nil, nil, nil
local counts = { update = 0, genesis = 0, screen = 0 }
local out, start, badUtf

local function utf8ok(s)
  local i, n = 1, #s
  while i <= n do
    local c = s:byte(i)
    local len = c < 128 and 1 or (c >= 194 and c < 224) and 2 or (c >= 224 and c < 240) and 3 or (c >= 240 and c < 245) and 4
    if not len or i + len - 1 > n then return false end
    for j = i + 1, i + len - 1 do
      local d = s:byte(j)
      if d < 128 or d > 191 then return false end
    end
    i = i + len
  end
  return true
end

local function str(s)
  local pat = '[%c"\\]'
  if s:find("[\128-\255]") and not utf8ok(s) then
    badUtf = badUtf + 1
    pat = '[%c"\\\128-\255]'
  end
  return '"' .. s:gsub(pat, function(c) return string.format("\\u%04x", c:byte()) end) .. '"'
end

local function enc(v, depth)
  local t = type(v)
  if t == "string" then return str(v) end
  if t == "number" then
    if v ~= v or v == math.huge or v == -math.huge then return "null" end
    if v % 1 == 0 then return string.format("%d", v) end
    return string.format("%.3f", v)
  end
  if t == "boolean" then return tostring(v) end
  if t ~= "table" or depth > 3 then return "null" end
  local parts = {}
  if #v > 0 then
    for i = 1, #v do parts[i] = enc(v[i], depth + 1) end
    return "[" .. table.concat(parts, ",") .. "]"
  end
  local keys = {}
  for k, x in pairs(v) do
    if type(k) == "string" and type(x) ~= "function" and type(x) ~= "userdata" then keys[#keys + 1] = k end
  end
  table.sort(keys)
  for i, k in ipairs(keys) do parts[i] = str(k) .. ":" .. enc(v[k], depth + 1) end
  return "{" .. table.concat(parts, ",") .. "}"
end

-- Schritt 1: Baum ablaufen und Rohwerte sammeln
local function walk(obj, parent, index, depth, list, st)
  local id = ids[obj]
  if not id then
    nextId = nextId + 1
    id = nextId
    ids[obj] = id
  end
  local r = { id = id, parent = parent, index = index, cls = obj.classname, name = obj.name }
  for i = 1, #FIELDS do
    local v = obj[FIELDS[i]]
    local t = type(v)
    if t == "string" or t == "number" or t == "boolean" or t == "table" then r[FIELDS[i]] = v end
  end
  local s = obj.state
  if type(s) == "table" then
    for i = 1, #STATES do
      if s[STATES[i]] ~= nil and type(s[STATES[i]]) ~= "table" then r["state_" .. STATES[i]] = s[STATES[i]] end
    end
  end
  local font = rawget(obj, "font")
  if type(font) == "table" or type(font) == "userdata" then r.fontsize = font.size end
  list[#list + 1] = r
  st.depth = math.max(st.depth, depth)
  if rawget(obj, "__inUpdateQueue") or rawget(obj, "_realignRequested") then st.pending = st.pending + 1 end
  if rawget(obj, "DrawControl") or rawget(obj, "Draw") then
    st.custom = st.custom + 1
    st.customCls[r.cls or "?"] = (st.customCls[r.cls or "?"] or 0) + 1
  end
  if (tonumber(r.width) or 0) <= 0 or (tonumber(r.height) or 0) <= 0 then st.zero = st.zero + 1 end
  local hidden = obj.children_hidden
  if type(hidden) == "table" then
    for child in pairs(hidden) do st.hidden[#st.hidden + 1] = child end
  end
  local children = obj.children
  if type(children) == "table" then
    for i = 1, #children do
      local c = WG.Chili.UnlinkSafe(children[i])
      if type(c) == "table" then walk(c, id, i, depth + 1, list, st) end
    end
  end
end

local function countHidden(obj, seen)
  obj = WG.Chili.UnlinkSafe(obj)
  if type(obj) ~= "table" or seen[obj] then return 0 end
  seen[obj] = true
  local n = 1
  for i = 1, #(obj.children or {}) do n = n + countHidden(obj.children[i], seen) end
  for child in pairs(obj.children_hidden or {}) do n = n + countHidden(child, seen) end
  return n
end

local function sample(now, phase)
  local screen = WG.Chili and WG.Chili.Screen0
  if not screen then return end
  badUtf = 0
  local list, st = {}, { depth = 0, pending = 0, custom = 0, zero = 0, hidden = {}, customCls = {} }
  local t0 = timer()
  walk(WG.Chili.UnlinkSafe(screen), 0, 1, 0, list, st)
  local walkMs = ms(t0)

  -- Schritt 2: alles serialisieren (je Feld, damit der Vergleich feldgenau ist)
  local t1 = timer()
  local cur, full = {}, {}
  for i = 1, #list do
    local r = list[i]
    local keys = {}
    for k in pairs(r) do keys[#keys + 1] = k end
    table.sort(keys)
    local f, parts = {}, {}
    for j = 1, #keys do
      local k = keys[j]
      f[k] = enc(r[k], 0)
      parts[j] = '"' .. k .. '":' .. f[k]
    end
    local json = "{" .. table.concat(parts, ",") .. "}"
    cur[r.id] = { f = f, json = json, cls = r.cls }
    full[i] = json
  end
  local tree = "[" .. table.concat(full, ",") .. "]"
  local encMs = ms(t1)

  -- Schritt 3: Unterschied zum vorigen Stand
  local t2 = timer()
  local added, removed, changed, diffBytes, fieldBytes = 0, 0, 0, 0, 0
  local fields, clsChanged = {}, {}
  for id, c in pairs(cur) do
    local p = prev[id]
    if not p then
      added = added + 1
      diffBytes = diffBytes + #c.json + 1
      fieldBytes = fieldBytes + #c.json + 1
    elseif p.json ~= c.json then
      changed = changed + 1
      diffBytes = diffBytes + #c.json + 1
      fieldBytes = fieldBytes + 12
      for k, v in pairs(c.f) do
        if p.f[k] ~= v then
          fields[k] = (fields[k] or 0) + 1
          fieldBytes = fieldBytes + #k + #v + 4
        end
      end
      for k in pairs(p.f) do
        if c.f[k] == nil then
          fields[k] = (fields[k] or 0) + 1
          fieldBytes = fieldBytes + #k + 8
        end
      end
      clsChanged[c.cls or "?"] = (clsChanged[c.cls or "?"] or 0) + 1
    end
  end
  for id in pairs(prev) do
    if not cur[id] then
      removed = removed + 1
      diffBytes = diffBytes + 8
      fieldBytes = fieldBytes + 8
    end
  end
  prev = cur
  local diffMs = ms(t2)

  local classes, bytesCls, bytesField = {}, {}, {}
  for _, c in pairs(cur) do
    local k = c.cls or "?"
    classes[k] = (classes[k] or 0) + 1
    bytesCls[k] = (bytesCls[k] or 0) + #c.json + 1
  end
  local extra
  if phase ~= lastPhase or not lastDump or now - lastDump > 5 then
    lastDump = now
    for _, c in pairs(cur) do
      for k, v in pairs(c.f) do bytesField[k] = (bytesField[k] or 0) + #k + #v + 4 end
    end
    local seen, nh = {}, 0
    for i = 1, #st.hidden do nh = nh + countHidden(st.hidden[i], seen) end
    local windows = {}
    for i = 1, #list do
      local r = list[i]
      if r.parent == list[1].id then
        windows[#windows + 1] = { name = r.name, cls = r.cls, w = r.width, h = r.height, x = r.x, y = r.y }
      end
    end
    extra = { classes = classes, bytes_cls = bytesCls, bytes_field = bytesField, hidden = nh, windows = windows,
      custom_cls = st.customCls }
    local f = io.open("zkg_tree_" .. phase .. ".json", "w")
    if f then
      f:write(tree)
      f:close()
    end
  end
  lastPhase = phase

  local vsx, vsy = Spring.GetViewGeometry()
  local line = { t = now, phase = phase, frame = Spring.GetGameFrame(), n = #list, bytes = #tree, depth = st.depth,
    pending = st.pending, zero = st.zero, custom = st.custom, badutf = badUtf, added = added, removed = removed,
    changed = changed, diff_bytes = diffBytes, field_diff_bytes = fieldBytes, fields = fields,
    cls_changed = clsChanged, walk_ms = walkMs, enc_ms = encMs, diff_ms = diffMs, total_ms = ms(t0),
    updates = counts.update, genesis = counts.genesis, drawscreen = counts.screen, selected = Spring.GetSelectedUnitsCount(),
    fps = Spring.GetFPS(), vsx = vsx, vsy = vsy, luamem_kb = collectgarbage("count"), extra = extra }
  counts.update, counts.genesis, counts.screen = 0, 0, 0
  out:write(enc(line, 0), "\n")
  out:flush()
end

function widget:Initialize()
  out = assert(io.open("zkg_probe.jsonl", "w"))
  start = timer()
  Spring.Echo("ZKGPROBE bereit, Timer " .. (Spring.GetTimerMicros and "micros" or "ms"))
end

function widget:Update()
  counts.update = counts.update + 1
  local now = ms(start) / 1000
  if last and now - last < PERIOD then return end
  last = now
  sample(now, WG.zkgPhase or "vorlauf")
end

function widget:DrawGenesis() counts.genesis = counts.genesis + 1 end
function widget:DrawScreen() counts.screen = counts.screen + 1 end

function widget:Shutdown()
  if out then out:close() end
end
