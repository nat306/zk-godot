function widget:GetInfo()
  return { name = "ZKG Behaviour Probe", desc = "Only for tests/couple_run.py behaviour: cheats, test units, engine state",
    layer = 0, enabled = true }
end

-- Turns cheats on, spawns the scene of tests/behaviour_check.py and writes the ground height of its marks and
-- the engine state of the own test units as ZKGB lines into the infolog. Scenes with report = true (targets) also
-- get wrecks, a jump group at ground too steep to jump onto, carriers, manual fire weapons and the wrecks left.
-- Never use in a game installation.
local scene = VFS.Include("zkg_scene.lua", nil, VFS.RAW)
local cheated, spawnedOwn, spawnedTargets = false, false, false
local removed, spawnedLate = false, false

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

-- Spot nearest to (group.x, group.z) the game refuses as jump target (unit_jumpjets.lua ValidJumpLocation: no move
-- order possible and the ground normal below 0.6) with flat ground for a group of count jumpers 260 elmos away
-- (the grid they spawn in and the targets 140 elmos further). The widest flat area wins. Only the slope is tested:
-- in a widget TestMoveOrder is false for every spot the team does not see.
local function jumpGroup(group)
  local function walkable(x, z, normal)
    return select(2, Spring.GetGroundNormal(x, z)) > normal
  end
  local function area(x, z, half, normal)
    for ox = -half, half, 40 do
      for oz = -half, half, 40 do
        if not walkable(x + ox, z + oz, normal) then return false end
      end
    end
    return true
  end
  local steep = {}
  for x = 400, Game.mapSizeX - 400, 24 do
    for z = 400, Game.mapSizeZ - 400, 24 do
      if select(2, Spring.GetGroundNormal(x, z)) < 0.55 then
        steep[#steep + 1] = { x, z, (x - group.x) ^ 2 + (z - group.z) ^ 2 }
      end
    end
  end
  table.sort(steep, function(a, b) return a[3] < b[3] end)
  for _, flat in ipairs({ { 200, 0.95 }, { 160, 0.9 }, { 120, 0.85 }, { 120, 0.75 } }) do
    for _, s in ipairs(steep) do
      for k = 0, 15 do
        local dx, dz = math.cos(k * math.pi / 8), math.sin(k * math.pi / 8)
        local cx, cz = math.floor(s[1] + 260 * dx), math.floor(s[2] + 260 * dz)
        if area(cx, cz, flat[1], flat[2]) and area(math.floor(cx + 140 * dx), math.floor(cz + 140 * dz), 120, flat[2]) then
          Spring.Echo(string.format("ZKGB jumpspot half=%d normal=%.2f", flat[1], flat[2]))
          return s[1], s[2], cx, cz
        end
      end
    end
  end
  Spring.Echo(string.format("ZKGB nojumpgroup steep=%d", #steep))
end

local function report(frame, id, name, x, y, z)
  local manual = {}
  local ud = UnitDefs[Spring.GetUnitDefID(id)]
  for i, w in ipairs(ud.weapons or {}) do
    if WeaponDefs[w.weaponDef].manualFire or i == tonumber(ud.customParams.air_manual_fire_weapon) then
      manual[#manual + 1] = tostring(Spring.GetUnitWeaponState(id, i, "reloadState"))
    end
  end
  Spring.Echo(string.format("ZKGB x frame=%d id=%d def=%s x=%.0f z=%.0f alt=%.0f carrier=%s manual=%s noammo=%s",
    frame, id, name, x, z, y - Spring.GetGroundHeight(x, z), tostring(Spring.GetUnitTransporter(id) or 0),
    #manual > 0 and table.concat(manual, ",") or "-", tostring(Spring.GetUnitRulesParam(id, "noammo") or 0)))
end

-- First commands of the queue (6, or scene.queue_limit) as command:options:parameters, for tests/avoid_check.py
-- and client/gestures_couple_test.gd.
local function queue(frame, id)
  local list = {}
  for i = 1, scene.queue_limit or 6 do
    local command = { Spring.GetUnitCurrentCommand(id, i) }
    if not command[1] then break end
    list[#list + 1] = command[1] .. ":" .. command[2] .. ":" .. table.concat(command, ",", 4)
  end
  Spring.Echo(string.format("ZKGB q frame=%d id=%d q=%s", frame, id, table.concat(list, ";")))
end

function widget:GameFrame(frame)
  if frame % 15 ~= 0 then return end
  if scene.disable then -- counter run: Zero-K widgets switched off, as "/luaui disablewidget <name>" does
    for _, name in ipairs(scene.disable) do
      Spring.SendCommands("luaui disablewidget " .. name)
      Spring.Echo("ZKGB disabled " .. name)
    end
    scene.disable = nil
  end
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
    spawn(scene.wrecks or {}, Spring.GetMyTeamID())
    if scene.group then
      local sx, sz, cx, cz = jumpGroup(scene.group)
      if sx then
        local list = {}
        for i = 0, scene.group.count - 1 do
          list[#list + 1] = { scene.group.def, cx - 90 + 60 * (i % 4), cz - 60 + 60 * math.floor(i / 4) }
        end
        spawn(list, Spring.GetMyTeamID())
        Spring.Echo(string.format("ZKGB group x=%d z=%d steepx=%d steepz=%d", cx, cz, sx, sz))
      end
    end
    for _, m in ipairs(scene.marks) do
      Spring.Echo(string.format("ZKGB ground x=%d z=%d y=%.0f", m[1], m[2], Spring.GetGroundHeight(m[1], m[2])))
    end
    return
  end
  -- Scene "gadgets" (tests/gadgets_check.py): the counter run removes Zero-K gadgets once asked to, which the
  -- gadget handler allows with cheats; afterwards an extractor appears beside a metal spot.
  if not removed and VFS.FileExists("zkg_disable.flag", VFS.RAW) and Spring.IsCheatingEnabled() then
    removed = true
    for _, name in ipairs(scene.gadgets or {}) do
      Spring.SendCommands("luarules disablegadget " .. name)
      Spring.Echo("ZKGB disabled gadget " .. name)
    end
    return
  end
  if scene.mex and not spawnedLate and VFS.FileExists("zkg_late.flag", VFS.RAW) then
    spawnedLate = true
    local best, bx, bz
    for i = 1, Spring.GetGameRulesParam("mex_count") or 0 do
      local x, z = Spring.GetGameRulesParam("mex_x" .. i), Spring.GetGameRulesParam("mex_z" .. i)
      local d = (x - scene.mex.x) ^ 2 + (z - scene.mex.z) ^ 2
      if not best or d < best then best, bx, bz = d, x, z end
    end
    if best then
      Spring.Echo(string.format("ZKGB mexspot x=%d z=%d", bx, bz))
      spawn({ { "staticmex", bx + scene.mex.offset, bz } }, Spring.GetMyTeamID())
    end
  end
  if scene.extra and cheated then -- metal and energy must not limit what is judged
    Spring.SendCommands("atm")
  end
  if scene.report then
    if scene.wrecks then
      -- Wrecks come from real units: "give" of a feature yields only one feature in this engine.
      local dying = {}
      for _, w in ipairs(scene.wrecks) do
        for _, id in ipairs(Spring.GetUnitsInCylinder(w[2], w[3], 30, Spring.GetMyTeamID())) do
          if UnitDefs[Spring.GetUnitDefID(id)].name == w[1] then dying[#dying + 1] = id end
        end
      end
      -- The engine's "destroy" command takes the selected units.
      Spring.SelectUnitArray(dying)
      Spring.SendCommands("destroy")
      Spring.SelectUnitArray({})
      scene.wrecks = nil
    end
    for _, id in ipairs(Spring.GetAllFeatures()) do
      local def = FeatureDefs[Spring.GetFeatureDefID(id)]
      if def and def.name:match("_dead$") then
        local x, _, z = Spring.GetFeaturePosition(id)
        Spring.Echo(string.format("ZKGB f frame=%d id=%d def=%s x=%.0f z=%.0f", frame, id, def.name, x, z))
      end
    end
    Spring.Echo(string.format("ZKGB end frame=%d", frame))
  end
  if not spawnedTargets and VFS.FileExists("zkg_targets.flag", VFS.RAW) then
    spawnedTargets = true
    spawn(scene.targets, 1)
  end
  for _, id in ipairs(Spring.GetTeamUnits(Spring.GetMyTeamID())) do
    local name = UnitDefs[Spring.GetUnitDefID(id)].name
    if scene.report then
      local x, y, z = Spring.GetUnitPosition(id)
      report(frame, id, name, x, y, z)
    elseif not name:match("^dyn") then
      if scene.queues then queue(frame, id) end
      local x, y, z = Spring.GetUnitPosition(id)
      local s = Spring.GetUnitStates(id) or {}
      local hp, maxhp = Spring.GetUnitHealth(id)
      local aim = Spring.GetUnitRulesParam(id, "target_type") == 2 and Spring.GetUnitRulesParam(id, "target_id")
      local _, _, tag = Spring.GetUnitCurrentCommand(id)
      local more = ""
      if scene.extra then
        local ud = UnitDefs[Spring.GetUnitDefID(id)]
        local ready = ud.weapons[1] and Spring.GetUnitWeaponState(id, 1, "reloadState")
        local kind, weaponAim -- the unit the first weapon aims at (target type 1), 0 without one
        if ud.weapons[1] then
          local a, _, c = Spring.GetUnitWeaponTarget(id, 1)
          kind, weaponAim = a, c
        end
        more = string.format(" weapon=%s aim=%s autoland=%s noammo=%s income=%s", tostring(ready or 0),
          tostring(kind == 1 and weaponAim or 0), tostring(s.autoland),
          tostring(Spring.GetUnitRulesParam(id, "noammo") or 0),
          tostring((Spring.GetUnitRulesParam(id, "mexIncome"))))
      end
      if scene.support then -- tests/support_check.py: set target, teleporter and airpad states
        local function param(key) return tostring((Spring.GetUnitRulesParam(id, key))) end
        local function whole(key)
          local value = Spring.GetUnitRulesParam(id, key)
          return value and string.format("%.0f", value) or "nil"
        end
        more = more .. string.format(" ttype=%s tx=%s tz=%s towards=%s deploy=%s teleportiee=%s excluded=%s",
          param("target_type"), whole("target_x"), whole("target_z"), whole("target_towards"), param("deploy"),
          whole("teleportiee"), param("padExcluded" .. Spring.GetMyTeamID()))
      end
      Spring.Echo(string.format(
        "ZKGB s frame=%d id=%d def=%s x=%.0f z=%.0f alt=%.0f cloaked=%s active=%s firestate=%s movestate=%s repeat=%s jumping=%s hp=%.3f target=%s tag=%s retreat=%s reload=%s",
        frame, id, name, x, z, y - Spring.GetGroundHeight(x, z), tostring(Spring.GetUnitIsCloaked(id)),
        tostring(s.active), tostring(s.firestate), tostring(s.movestate), tostring(s["repeat"]),
        tostring(Spring.GetUnitRulesParam(id, "is_jumping") or 0),
        (hp or 0) / (maxhp or 1), tostring(aim or nil), tostring(tag), tostring((Spring.GetUnitRulesParam(id, "retreat"))),
        tostring((Spring.GetUnitRulesParam(id, "jumpReload")))) .. more) -- no value if unset
    end
  end
end
