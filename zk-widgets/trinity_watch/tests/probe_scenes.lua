-- Test only: cheats, spawns and destroys units and controls the opponent. Only for tests/run.py.
function widget:GetInfo()
	return { name = "Trinity Watch Probe", desc = "Test only", layer = -1000, enabled = true, handler = true }
end

local ok, selected = pcall(VFS.Include, "twscenes.lua", nil, VFS.RAW_FIRST)
selected = ok and selected or {}

local NAME = "Trinity Watch"
local frame, co, scene = 0, nil, "setup"
local units, warnings, marks = {}, {}, {}
local function log(...) Spring.Echo("TW " .. string.format(...)) end
local function result(name, good, ...)
	log("RESULT %s.%s %s %s", scene, name, good and "PASS" or "FAIL", string.format(...))
end
local function wait(n)
	local untilFrame = frame + n
	repeat coroutine.yield() until frame >= untilFrame
end
local function waitFor(seconds, test)
	local untilFrame = frame + seconds * 30
	repeat
		if test() then return true end
		coroutine.yield()
	until frame >= untilFrame
	return false
end
local function alive(id) return Spring.ValidUnitID(id) and not Spring.GetUnitIsDead(id) end
local function spawn(name, team, x, z)
	local seen = {}
	for _, id in ipairs(Spring.GetAllUnits()) do seen[id] = true end
	Spring.SendCommands(string.format("give 1 %s %d @%d,%d,%d", name, team, x, Spring.GetGroundHeight(x, z), z))
	for _ = 1, 600 do
		coroutine.yield()
		for _, id in ipairs(Spring.GetAllUnits()) do
			if not seen[id] and Spring.GetUnitDefID(id) == UnitDefNames[name].id then
				units[#units + 1] = id
				return id
			end
		end
	end
	error("spawn failed " .. name)
end
local function destroy(id) Spring.SendCommands("luarules destroyunit " .. id) end
local function stock(id) return (Spring.GetUnitStockpile(id)) end

function widget:AddConsoleLine(line)
	local at = line:find("Trinity Watch: ", 1, true)
	-- The probe's own lines quote warnings and do not count.
	if at and not line:find("TW ", 1, true) then warnings[#warnings + 1] = { frame = frame, text = line:sub(at) } end
end
function widget:MapDrawCmd(playerID, cmdType, x, y, z, label)
	if cmdType == "point" then marks[#marks + 1] = { frame = frame, x = x, z = z, label = label } end
end

-- The probe's own reading of the pose, relative to the base piece.
local function pose(id)
	local map = Spring.GetUnitPieceMap(id)
	if not map then return end -- The engine refuses the piece list of a unit out of sight.
	local _, by = Spring.GetUnitPiecePosition(id, map.base)
	local lx = Spring.GetUnitPiecePosition(id, map.doorl)
	local rx = Spring.GetUnitPiecePosition(id, map.doorr)
	local _, ty = Spring.GetUnitPiecePosition(id, map.tower)
	if not (by and lx and rx and ty) then return end
	return lx, rx, ty - by
end
local function text(id)
	local l, r, t = pose(id)
	if not l then return "nil" end
	return string.format("doorl_x=%.2f doorr_x=%.2f tower_y=%.2f", l, r, t)
end

local function setWidget(on)
	if on then widgetHandler:EnableWidget(NAME) else widgetHandler:DisableWidget(NAME) end
	wait(2)
end
local function reset()
	warnings, marks = {}, {}
end
local function loaded()
	for _, w in ipairs(widgetHandler.widgets) do
		if w.whInfo.name == NAME then return true end
	end
	return false
end

-- An enemy silo next to an own unit which sees it.
local function scene_silo(x, z)
	local spotter = spawn("cloakcon", 0, x - 280, z)
	wait(15)
	local silo = spawn("staticnuke", 1, x, z)
	Spring.GiveOrderToUnit(silo, CMD.FIRE_STATE, { 0 }, 0)
	wait(60)
	return silo, spotter
end

-- Openness from the probe's own reading, relative to a reading of the closed silo.
local function openness(id, closed)
	local l, r, t = pose(id)
	if not l then return end
	return (math.abs(l - closed[1]) + math.abs(r - closed[2])) / 2 + (t - closed[3])
end

-- Starts one missile and follows the silo until it has moved and stands open. Returns the frames of: first movement,
-- stock ready (readable for own silos only).
local function build(silo, trace)
	local closed = { pose(silo) }
	local before = stock(silo)
	Spring.GiveOrderToUnit(silo, CMD.STOCKPILE, {}, 0)
	local ready, moved
	assert(waitFor(100, function()
		if not ready and before and stock(silo) > before then ready = frame end
		local o = openness(silo, closed)
		if o and o >= 0.2 then moved = frame end
		return moved
	end), "silo never moved")
	for i = 1, 180 do
		coroutine.yield()
		if not ready and before and stock(silo) > before then ready = frame end
		if trace and i % 15 == 0 then log("trace movement+%d %s", frame - moved, text(silo)) end
	end
	return moved, ready
end

local function fire(silo)
	local at = Spring.GetGameFrame()
	Spring.GiveOrderToUnit(silo, CMD.ATTACK, { 3500, Spring.GetGroundHeight(3500, 3500), 3500 }, 0)
	assert(waitFor(40, function() return Spring.GetGameRulesParam("recentNukeLaunch") == 1 end), "no launch")
	log("fired order_frame=%d launch_frame=%d", at, frame)
	return frame
end

local scenes = {}

function scenes.opening()
	local silo = scene_silo(1500, 1700)
	assert(Spring.IsUnitInLos(silo, 0), "silo not in sight")
	local map = Spring.GetUnitPieceMap(silo)
	for _, n in ipairs({ "base", "doorl", "doorr", "tube", "tower" }) do
		local info = Spring.GetUnitPieceInfo(silo, map[n])
		local x, y, z = Spring.GetUnitPiecePosition(silo, map[n])
		log("piece %s parent=%s offset=%.2f,%.2f,%.2f closed_position=%.2f,%.2f,%.2f", n, tostring(info.parent), info.offset[1], info.offset[2],
			info.offset[3], x, y, z)
	end
	-- Reference with an own silo: the stockpile of an enemy cannot be read by a player.
	local own = spawn("staticnuke", 0, 1500, 2200)
	Spring.GiveOrderToUnit(own, CMD.FIRE_STATE, { 0 }, 0)
	reset()
	wait(150)
	result("closed_silent", #warnings == 0 and #marks == 0, "warnings=%d marks=%d", #warnings, #marks)
	local ownMoved, ownReady = build(own)
	log("timing reference own silo: ready=%s first_movement=%d", tostring(ownReady), ownMoved)
	result("reference", ownReady ~= nil and math.abs(ownMoved - ownReady) <= 2 and #warnings == 0 and #marks == 0,
		"movement_after_ready=%s own_warnings=%d", tostring(ownReady and ownMoved - ownReady), #warnings)
	destroy(own)
	log("enemy stockpile readable=%s", tostring(stock(silo) ~= nil))
	local moved = build(silo, true)
	wait(450)
	local w, m = warnings[1], marks[1]
	local sx, _, sz = Spring.GetUnitPosition(silo)
	log("timing opening first_movement=%d warning=%s", moved, tostring(w and w.frame))
	result("warns_once", #warnings == 1 and #marks == 1, "warnings=%d marks=%d text=%s", #warnings, #marks, tostring(w and w.text))
	result("marker", m ~= nil and m.label == "trinity opening" and math.abs(m.x - sx) < 1 and math.abs(m.z - sz) < 1, "label=%s", tostring(m and m.label))
	result("early", w ~= nil and w.text:find("is opening") ~= nil and w.frame - moved >= -2 and w.frame - moved <= 45, "after_first_movement=%s frames",
		tostring(w and w.frame - moved))
	local launch = fire(silo)
	wait(300)
	log("timing launch warning_to_launch=%s frames closed %s", tostring(w and launch - w.frame), text(silo))
	result("before_launch", w ~= nil and w.frame < launch, "warning=%s launch=%d", tostring(w and w.frame), launch)
	result("closing_silent", #warnings == 1 and #marks == 1, "warnings=%d marks=%d", #warnings, #marks)
	Spring.GiveOrderToUnit(silo, CMD.STOP, {}, 0)
	local moved2 = build(silo)
	wait(150)
	result("second_opening", #warnings == 2 and #marks == 2 and warnings[2].frame >= moved2 - 2, "warnings=%d after_first_movement=%s", #warnings,
		tostring(warnings[2] and warnings[2].frame - moved2))
end

function scenes.alreadyopen()
	setWidget(false)
	local silo = scene_silo(1500, 1700)
	build(silo)
	reset()
	setWidget(true)
	wait(300)
	result("is_open_once", #warnings == 1 and #marks == 1 and warnings[1].text:find("is open!") ~= nil and marks[1].label == "trinity opening",
		"warnings=%d text=%s", #warnings, tostring(warnings[1] and warnings[1].text))
	-- First look while the silo is closing after a launch (after the half second in which it still stands open).
	setWidget(false)
	local launch = fire(silo)
	waitFor(5, function() return frame >= launch + 24 end)
	reset()
	setWidget(true)
	log("enabled during closing launch+%d %s", frame - launch, text(silo))
	wait(240)
	result("closing_first_sight_silent", #warnings == 0 and #marks == 0, "warnings=%d %s", #warnings, tostring(warnings[1] and warnings[1].text))
end

-- The silo opens while it is only on radar.
function scenes.nosight()
	local silo, spotter = scene_silo(2900, 1700)
	local radar = spawn("staticradar", 0, 1950, 1700)
	spawn("staticradar", 0, 2900, 2650)
	spawn("staticradar", 0, 2900, 750)
	for _ = 1, 6 do spawn("energysolar", 0, 1500, 1300 + 90 * _) end
	wait(90)
	-- The raw piece query of a silo seen once, to compare with the answers on radar.
	local seenMap = Spring.GetUnitPieceMap(silo)
	log("closed in sight: %s", text(silo))
	destroy(spotter)
	wait(90)
	local sx, sy, sz = 2900, Spring.GetGroundHeight(2900, 1700), 1700
	log("radar coverage at silo place=%s los=%s", tostring(Spring.IsPosInRadar(sx, sy + 20, sz, 0)), tostring(Spring.IsPosInLos(sx, sy, sz, 0)))
	reset()
	Spring.GiveOrderToUnit(silo, CMD.STOCKPILE, {}, 0)
	wait(30)
	local los = Spring.IsUnitInLos(silo, 0)
	local radarContact = Spring.IsUnitInRadar(silo, 0)
	local typed = Spring.GetUnitDefID(silo)
	log("radar position=%s own radar alive=%s active=%s", tostring((Spring.GetUnitPosition(silo))), tostring(alive(radar)),
		tostring(Spring.GetUnitIsActive(radar)))
	local seen = {}
	for i = 1, 45 do
		wait(150)
		local x, y, z = Spring.GetUnitPiecePosition(silo, seenMap.doorl)
		seen[string.format("piece_map=%s doorl=%s,%s,%s", tostring(Spring.GetUnitPieceMap(silo) ~= nil), tostring(x), tostring(y), tostring(z))] = true
		if Spring.IsUnitInLos(silo, 0) then los = true end
	end
	local readings = {}
	for k in pairs(seen) do readings[#readings + 1] = k end
	log("radar only: in_los=%s in_radar=%s def_known=%s engine_piece_query=%s", tostring(los), tostring(radarContact), tostring(typed ~= nil),
		table.concat(readings, " | "))
	result("silent_without_sight", not los and radarContact and #warnings == 0 and #marks == 0, "in_los=%s radar=%s warnings=%d marks=%d",
		tostring(los), tostring(radarContact), #warnings, #marks)
	-- Control: it really is open, and the widget says so as soon as it is in sight.
	spawn("cloakcon", 0, 2620, 1700)
	wait(90)
	local _, _, tower = pose(silo)
	result("open_when_seen", tower ~= nil and tower > 60 and #warnings == 1 and warnings[1].text:find("is open!") ~= nil, "warnings=%d %s",
		#warnings, text(silo))
end

-- Public drawings for the team mate probe: only the line at the end may arrive there.
function scenes.net()
	local silo = scene_silo(1500, 1700)
	reset()
	build(silo)
	wait(60)
	result("warned", #warnings == 1 and #marks == 1, "warnings=%d marks=%d", #warnings, #marks)
	-- Zero-K turns every mark of a widget into a local one.
	Spring.MarkerAddPoint(800, 0, 800, "probe asks for a public point", false)
	wait(60)
	Spring.MarkerAddLine(700, 0, 700, 900, 0, 900, false)
	wait(150)
end

-- The shortest warning time: the attack order is already there when the missile becomes ready.
function scenes.instant()
	local silo = scene_silo(1500, 1700)
	local closed = { pose(silo) }
	reset()
	Spring.GiveOrderToUnit(silo, CMD.ATTACK, { 3500, Spring.GetGroundHeight(3500, 3500), 3500 }, 0)
	wait(15)
	Spring.GiveOrderToUnit(silo, CMD.STOCKPILE, {}, 0)
	local moved, launch
	assert(waitFor(120, function()
		local o = openness(silo, closed)
		if not moved and o and o >= 0.2 then moved = frame end
		if not launch and Spring.GetGameRulesParam("recentNukeLaunch") == 1 then launch = frame end
		return launch
	end), "no launch")
	local w = warnings[1]
	log("timing instant first_movement=%s warning=%s launch=%d warning_to_launch=%s", tostring(moved), tostring(w and w.frame), launch,
		tostring(w and launch - w.frame))
	result("warned_before_launch", moved ~= nil and w ~= nil and w.frame < launch, "movement_to_launch=%s", tostring(moved and launch - moved))
end

-- An open silo which leaves the sight: no repeat after a short while, a reminder after a long one.
function scenes.resight()
	local silo, spotter = scene_silo(1500, 1700)
	reset()
	build(silo)
	local function away(frames)
		destroy(spotter)
		-- A destroyed unit keeps seeing for a few seconds.
		local lost = waitFor(15, function() return not Spring.IsUnitInLos(silo, 0) end)
		log("sight lost=%s after_destroy_frame=%d", tostring(lost), frame)
		wait(frames)
		spotter = spawn("cloakcon", 0, 1220, 1700)
		wait(60)
		return lost and Spring.IsUnitInLos(silo, 0) == true
	end
	local seen = away(300)
	result("short_absence_silent", seen and #warnings == 1, "lost_and_seen=%s warnings=%d", tostring(seen), #warnings)
	seen = away(1000)
	result("long_absence_reminds", seen and #warnings == 2 and warnings[2].text:find("is open!") ~= nil, "lost_and_seen=%s warnings=%d",
		tostring(seen), #warnings)
end

function scenes.spectator()
	local silo = scene_silo(1500, 1700)
	Spring.SendCommands("spectator")
	assert(waitFor(10, function() return Spring.GetSpectatingState() end), "not spectating")
	reset()
	Spring.SendCommands("specfullview 1")
	wait(15)
	Spring.GiveOrderToUnit(silo, CMD.STOCKPILE, {}, 0)
	local opened = waitFor(400, function() local _, _, t = pose(silo) return t ~= nil and t > 60 end)
	wait(180)
	local _, full = Spring.GetSpectatingState()
	log("spectator full_view=%s stock=%s %s", tostring(full), tostring(stock(silo)), text(silo))
	result("silent", opened and #warnings == 0 and #marks == 0, "opened=%s warnings=%d", tostring(opened), #warnings)
end

local all = { "opening", "instant", "alreadyopen", "resight", "nosight", "spectator" }

local function run()
	wait(30)
	for _, c in ipairs({ "cheat 1", "godmode 3", "setmaxspeed 20", "setminspeed 20" }) do Spring.SendCommands(c) end
	for _ = 1, 600 do
		if Spring.IsCheatingEnabled() then break end
		coroutine.yield()
	end
	wait(10)
	Spring.SendCommands("luarules nocost")
	-- Game widgets which queue missiles for own silos would disturb the reference measurement.
	local disturbing = {}
	for _, w in ipairs(widgetHandler.widgets) do
		local file = w.whInfo.basename
		if file == "unit_stockpile.lua" or file == "unit_start_state.lua" then disturbing[#disturbing + 1] = w.whInfo.name end
	end
	for _, name in ipairs(disturbing) do widgetHandler:DisableWidget(name) end
	log("setup disabled=%s", table.concat(disturbing, ", "))
	log("setup widget_loaded=%s sound_exists=%s", tostring(loaded()), tostring(VFS.FileExists("sounds/reply/alarm.wav")))
	for _, name in ipairs(#selected > 0 and selected or all) do
		scene = name
		log("%s start frame=%d", name, frame)
		Spring.SendCommands("atm")
		scenes[name]()
		log("%s end frame=%d", name, frame)
		for _, id in ipairs(units) do
			if alive(id) then destroy(id) end
		end
		units = {}
		wait(150)
	end
	log("DONE")
end

-- With a second player the headless game waits for a ready click which nobody makes.
local loadedAt, forced = nil, false
function widget:Update()
	if selected[1] ~= "net" or forced or Spring.GetGameFrame() > 0 then return end
	loadedAt = loadedAt or Spring.GetTimer()
	if Spring.DiffTimers(Spring.GetTimer(), loadedAt) > 8 then
		forced = true
		Spring.SendCommands("forcestart")
	end
end

function widget:GameFrame(n)
	frame = n
	co = co or coroutine.create(run)
	if coroutine.status(co) ~= "dead" then
		local good, err = coroutine.resume(co)
		if not good then
			result("crash", false, "%s", tostring(err))
			log("DONE")
		end
	end
end
