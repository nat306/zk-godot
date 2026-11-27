function widget:GetInfo()
	return { name = "ZKG Rescue Probe", desc = "Only for tests/rescue_run.py: cheats, scenes and judgements",
		layer = 10, enabled = true, handler = true }
end

-- Test scenes for zk-widgets/constructor_rescue on the real engine. It cheats (spawns units, controls the
-- opponent): never use in a game installation. Writes "CR" lines into the infolog; every judgement is one
-- "CR RESULT <scene>.<check> PASS|FAIL <measurement>" line, the end of all scenes is "CR DONE".
-- crscene.lua (written by the runner) selects the run.
local run = VFS.Include("crscene.lua", nil, VFS.RAW)

local CMD_RAW_MOVE, CMD_RAW_BUILD, CMD_EVADE = 31109, 31110, 39871
local frame = 0

local function log(...)
	Spring.Echo("CR " .. string.format(...))
end

local function result(name, ok, ...)
	log("RESULT %s %s %s", name, ok and "PASS" or "FAIL", string.format(...))
end

--------------------------------------------------------------------------------
-- Coroutine helpers

local function wait(frames)
	local untilFrame = frame + frames
	repeat coroutine.yield() until frame >= untilFrame
end

local function waitFor(seconds, test)
	local untilFrame = frame + seconds * 30
	while frame < untilFrame do
		if test() then return true end
		coroutine.yield()
	end
	return false
end

local claimed = {}

local function spawn(name, team, x, z)
	local y = Spring.GetGroundHeight(x, z)
	Spring.SendCommands(string.format("give 1 %s %d @%d,%d,%d", name, team, x, y, z))
	local found
	waitFor(10, function()
		for _, id in ipairs(Spring.GetAllUnits()) do
			local ux, _, uz = Spring.GetUnitPosition(id)
			local udid = Spring.GetUnitDefID(id)
			local match = Spring.GetUnitTeam(id) == team and udid and UnitDefs[udid].name == name
			-- Without global line of sight a new opponent is only an unidentified radar dot.
			match = match or (team == 1 and not run.globallos and not udid and not Spring.IsUnitAllied(id))
			if not claimed[id] and match and ux and math.abs(ux - x) < 250 and math.abs(uz - z) < 250 then
				found = id
				return true
			end
		end
	end)
	assert(found, "spawn failed: " .. name)
	claimed[found] = true
	log("spawn %s team=%d id=%d x=%d z=%d", name, team, found, x, z)
	return found
end

local function pos(id)
	local x, _, z = Spring.GetUnitPosition(id)
	return x, z
end

local function distTo(id, x, z)
	local ux, uz = pos(id)
	return math.sqrt((ux - x)^2 + (uz - z)^2)
end

local function dist(a, b)
	return distTo(a, pos(b))
end

local function order(id, cmd, params, opts)
	Spring.GiveOrderToUnit(id, cmd, params, opts or 0)
end

-- Nearest spot to x,z where the engine allows the building.
local function buildSpot(name, x, z)
	local udid = UnitDefNames[name].id
	for r = 0, 320, 32 do
		for dx = -r, r, 32 do
			for dz = -r, r, 32 do
				local bx, by, bz = Spring.Pos2BuildPos(udid, x + dx, Spring.GetGroundHeight(x + dx, z + dz), z + dz)
				if Spring.TestBuildOrder(udid, bx, by, bz, 0) == 2 then
					return bx, bz
				end
			end
		end
	end
	error("no build spot for " .. name)
end

local function buildOrder(id, name, x, z, opts)
	order(id, -UnitDefNames[name].id, { x, Spring.GetGroundHeight(x, z), z, 0 }, opts)
end

local function moveOrder(id, x, z, opts)
	order(id, CMD_RAW_MOVE, { x, Spring.GetGroundHeight(x, z), z }, opts)
end

-- Opponent: passive (hold fire, hold position) so that only its presence counts.
local function enemy(name, x, z)
	local id = spawn(name, 1, x, z)
	order(id, CMD.FIRE_STATE, { 0 })
	order(id, CMD.MOVE_STATE, { 0 })
	return id
end

local function queue(id)
	return Spring.GetUnitCommands(id, -1) or {}
end

-- The commands the widget gives: internal move and internal wait.
local function isOwn(c)
	return c.options.internal and (c.id == CMD_RAW_MOVE or c.id == CMD.WAIT)
end

local function ownCount(id)
	local n = 0
	for _, c in ipairs(queue(id)) do
		if isOwn(c) then n = n + 1 end
	end
	return n
end

-- The user's part of the queue. RAW_BUILD is Zero-K's own approach order in front of a build.
local function userQueue(id)
	local out = {}
	for _, c in ipairs(queue(id)) do
		if not isOwn(c) and c.id ~= CMD_RAW_BUILD then
			local p = {}
			for i = 1, #c.params do p[i] = string.format("%.0f", c.params[i]) end
			out[#out + 1] = c.id .. "(" .. table.concat(p, ",") .. ")"
		end
	end
	return table.concat(out, " ")
end

local function fullQueue(id)
	local out = {}
	for _, c in ipairs(queue(id)) do
		out[#out + 1] = c.id .. (c.options.internal and "i" or "")
	end
	return "[" .. table.concat(out, " ") .. "]"
end

-- Every order the engine accepts for an own unit, to count how often the widget interferes.
local orders = {}

function widget:UnitCommand(id, _, _, cmd, params)
	if cmd == CMD.INSERT and params[2] == CMD_RAW_MOVE then
		orders[id] = orders[id] or {}
		table.insert(orders[id], frame)
	end
end

local function ordersSince(id, since)
	local n = 0
	for _, f in ipairs(orders[id] or {}) do
		if f >= since then n = n + 1 end
	end
	return n
end

local function unitsOfType(name, x, z, radius)
	local out = {}
	for _, id in ipairs(Spring.GetTeamUnits(Spring.GetMyTeamID())) do
		if UnitDefs[Spring.GetUnitDefID(id)].name == name and distTo(id, x, z) < radius then
			out[#out + 1] = id
		end
	end
	return out
end

local function progress(id)
	local _, _, _, _, p = Spring.GetUnitHealth(id)
	return p
end

local function rescueWidget()
	for _, w in ipairs(widgetHandler.widgets) do
		if w.whInfo and w.whInfo.name == "Constructor Rescue" then return w end
	end
end

-- Clicks the widget's button the way the command panel does. Only one scene may use the selection at a time.
local selectionBusy = false

local function clickButton(id)
	waitFor(20, function() return not selectionBusy end)
	selectionBusy = true
	Spring.SelectUnitArray({ id })
	wait(15) -- the command descriptions of the previous selection stay for a few frames
	local index, name
	waitFor(5, function()
		for i, d in ipairs(Spring.GetActiveCmdDescs()) do
			if d.id == CMD_EVADE then index, name = i, d.name end
		end
		return index
	end)
	local after
	if index then
		Spring.SetActiveCommand(index)
		for _, sid in ipairs(Spring.GetSelectedUnits()) do
			log("button selected %d %s", sid, UnitDefs[Spring.GetUnitDefID(sid)].name)
		end
		wait(20)
		for _, d in ipairs(Spring.GetActiveCmdDescs()) do
			if d.id == CMD_EVADE then after = d.name end
		end
	end
	Spring.SelectUnitArray({})
	selectionBusy = false
	log("button unit=%d index=%s before=%s after=%s", id, tostring(index), tostring(name), tostring(after))
	return name, after
end

--------------------------------------------------------------------------------
-- Scenes

local scenes = {}

-- Full queue under construction, an enemy approaches, stays, leaves.
function scenes.queue()
	local con = spawn("cloakcon", 0, 900, 800)
	local victim = spawn("energywind", 0, 1100, 1250)
	wait(15)
	local ax, az = buildSpot("energysolar", 1050, 800)
	local bx, bz = buildSpot("energywind", 800, 1300)
	log("queue build spots solar=%d,%d wind=%d,%d", ax, az, bx, bz)
	buildOrder(con, "energysolar", ax, az)
	moveOrder(con, 900, 1100, CMD.OPT_SHIFT)
	order(con, CMD.RECLAIM, { victim }, CMD.OPT_SHIFT)
	buildOrder(con, "energywind", bx, bz, CMD.OPT_SHIFT)
	local first
	local started = waitFor(40, function()
		first = unitsOfType("energysolar", ax, az, 80)[1]
		return first and progress(first) > 0.15
	end)
	result("queue.build_started", started, "progress=%.2f at %.0f s full %s", first and progress(first) or -1,
		frame / 30, fullQueue(con))
	assert(started, "no construction to interrupt")
	local before = userQueue(con)
	local progressBefore = progress(first)
	log("queue user queue before: %s full %s", before, fullQueue(con))
	local foe = enemy("cloakraid", 2100, 800)
	local approach = frame
	moveOrder(foe, 1350, 800)
	local evading = waitFor(25, function() return ownCount(con) > 0 end)
	local triggerDist = dist(con, foe)
	result("queue.evades", evading, "enemy distance at first evasion=%.0f full %s", triggerDist, fullQueue(con))
	local changed, minAfter, samples = nil, math.huge, 0
	waitFor(20, function() return distTo(foe, 1350, 800) < 60 end)
	wait(8 * 30) -- let the constructor reach its waiting place
	local steady = frame
	local siteMin = math.huge
	waitFor(20, function()
		samples = samples + 1
		minAfter = math.min(minAfter, dist(con, foe))
		siteMin = math.min(siteMin, distTo(con, ax, az))
		if userQueue(con) ~= before then changed = userQueue(con) end
		return false
	end)
	result("queue.waits_safely", minAfter > triggerDist - 40 and ownCount(con) > 0,
		"enemy stays 20 s: min distance=%.0f, min distance to work site=%.0f, full %s", minAfter, siteMin, fullQueue(con))
	result("queue.no_oscillation", ordersSince(con, steady) == 0 and minAfter > 450,
		"move orders in 20 s of persistent threat=%d, since approach=%d", ordersSince(con, steady), ordersSince(con, approach))
	result("queue.preserved_while_evading", changed == nil, "samples=%d changed=%s", samples, tostring(changed))
	local progressWaiting = progress(first)
	moveOrder(foe, 2500, 300)
	local resumed = waitFor(30, function() return ownCount(con) == 0 end)
	local after = userQueue(con)
	result("queue.resumes_same_queue", resumed and after == before, "after: %s", after)
	local reachedMove, victimGone, firstDone, secondDone, second
	waitFor(110, function()
		if not firstDone and Spring.ValidUnitID(first) and progress(first) and progress(first) >= 1 then firstDone = frame end
		if firstDone and not reachedMove and distTo(con, 900, 1100) < 90 then reachedMove = frame end
		if not victimGone and (not Spring.ValidUnitID(victim) or Spring.GetUnitIsDead(victim)) then victimGone = frame end
		second = second or unitsOfType("energywind", bx, bz, 60)[1]
		if second and progress(second) >= 1 then secondDone = frame end
		return secondDone
	end)
	result("queue.finished_in_order", firstDone and reachedMove and victimGone and secondDone
		and firstDone <= reachedMove and reachedMove < victimGone and victimGone < secondDone,
		"build1=%s move=%s reclaim=%s build2=%s (frames)", tostring(firstDone), tostring(reachedMove),
		tostring(victimGone), tostring(secondDone))
	local solars = #unitsOfType("energysolar", ax, az, 150)
	result("queue.same_nanoframe", solars == 1 and firstDone ~= nil,
		"progress before=%.2f while waiting=%.2f, solars at the site=%d id=%d", progressBefore, progressWaiting, solars, first)
	wait(60)
	result("queue.empty_at_end", #queue(con) == 0, "full %s", fullQueue(con))
end

-- A manual order during an evasion, once through the command interface and once without it.
local function manual(name, x, z, viaInterface)
	local con = spawn("shieldcon", 0, x, z)
	wait(15)
	buildOrder(con, "energysolar", buildSpot("energysolar", x + 150, z))
	wait(60)
	local foe = enemy("shieldraid", x + 1000, z)
	moveOrder(foe, x + 450, z)
	local evading = waitFor(25, function() return ownCount(con) > 0 end)
	result(name .. ".evades", evading, "full %s", fullQueue(con))
	wait(45)
	local goalX, goalZ = x + 200, z + 350
	local params = { goalX, Spring.GetGroundHeight(goalX, goalZ), goalZ }
	local given = frame
	if viaInterface then
		selectionBusy = true
		Spring.SelectUnitArray({ con })
		if not widgetHandler:CommandNotify(CMD_RAW_MOVE, params, { coded = 0 }) then
			order(con, CMD_RAW_MOVE, params)
		end
		Spring.SelectUnitArray({})
		selectionBusy = false
	else
		order(con, CMD_RAW_MOVE, params)
	end
	local clean = waitFor(2, function()
		local q = queue(con)
		return ownCount(con) == 0 and q[1] and q[1].id == CMD_RAW_MOVE and math.abs(q[1].params[1] - goalX) < 1
	end)
	result(name .. ".manual_wins", clean, "after %d frames full %s", frame - given, fullQueue(con))
	local interfered = 0
	wait(10)
	waitFor(3.5, function() interfered = math.max(interfered, ownCount(con)) return false end)
	result(name .. ".pause_respected", interfered == 0 and ordersSince(con, given + 10) == 0,
		"own commands in 4 s after the order=%d, distance to enemy=%.0f", interfered, dist(con, foe))
	moveOrder(foe, x + 1100, z + 500)
end

function scenes.manual() manual("manual", 3000, 800, true) end
function scenes.manualdirect() manual("manualdirect", 5000, 800, false) end

-- The user's own Wait key while the constructor is waiting.
function scenes.waitkey()
	local con = spawn("shieldcon", 0, 5000, 2000)
	wait(15)
	buildOrder(con, "energysolar", buildSpot("energysolar", 5150, 2000))
	wait(60)
	local foe = enemy("cloakraid", 5900, 2000)
	moveOrder(foe, 5400, 2000)
	waitFor(25, function() return ownCount(con) > 0 end)
	local holding = waitFor(25, function() local q = queue(con) return q[1] and q[1].id == CMD.WAIT and q[1].options.internal end)
	result("waitkey.holding", holding, "full %s", fullQueue(con))
	selectionBusy = true
	Spring.SelectUnitArray({ con })
	if not widgetHandler:CommandNotify(CMD.WAIT, {}, { coded = 0 }) then
		order(con, CMD.WAIT, {})
	end
	Spring.SelectUnitArray({})
	selectionBusy = false
	wait(30)
	local q = queue(con)
	result("waitkey.user_wait_kept", ownCount(con) == 0 and q[1] and q[1].id == CMD.WAIT and not q[1].options.internal,
		"full %s", fullQueue(con))
	moveOrder(foe, 5900, 1500)
end

-- Switched off with the button: nothing happens.
function scenes.disabled()
	local con = spawn("vehcon", 0, 900, 2100)
	wait(15)
	local before, after = clickButton(con)
	result("disabled.button", before == "Evade enemies: on" and after == "Evade enemies: off",
		"before=%s after=%s", tostring(before), tostring(after))
	local sx, sz = pos(con)
	local foe = enemy("vehraid", 1900, 2100)
	moveOrder(foe, 1150, 2100)
	local own, moved = 0, 0
	waitFor(20, function()
		own = math.max(own, ownCount(con))
		moved = math.max(moved, distTo(con, sx, sz))
		return false
	end)
	result("disabled.nothing", own == 0 and moved < 40 and dist(con, foe) < 350,
		"own commands=%d moved=%.0f enemy distance=%.0f", own, moved, dist(con, foe))
	local b2, a2 = clickButton(con)
	local evades = waitFor(10, function() return ownCount(con) > 0 end)
	result("disabled.switched_on_again", a2 == "Evade enemies: on" and evades, "after=%s full %s", tostring(a2), fullQueue(con))
	local b3, a3 = clickButton(con)
	wait(30)
	result("disabled.switch_off_while_evading", a3 == "Evade enemies: off" and ownCount(con) == 0, "full %s", fullQueue(con))
	moveOrder(foe, 1900, 2600)
end

-- Idle constructor: evades and returns.
local function idle(name, conName, foeName, x, z)
	local con = spawn(conName, 0, x, z)
	wait(60)
	local sx, sz = pos(con)
	log("%s idle queue %s", name, fullQueue(con))
	local foe = enemy(foeName, x + 1100, z)
	moveOrder(foe, x + 220, z)
	local evading = waitFor(30, function() return ownCount(con) > 0 end)
	local away = 0
	waitFor(15, function() away = math.max(away, distTo(con, sx, sz)) return false end)
	result(name .. ".evades", evading and away > 100, "moved away=%.0f enemy distance=%.0f full %s", away, dist(con, foe), fullQueue(con))
	local steady = frame
	waitFor(10, function() return false end)
	result(name .. ".no_oscillation", ordersSince(con, steady) == 0 and distTo(con, sx, sz) > 100,
		"move orders in 10 s=%d distance from origin=%.0f", ordersSince(con, steady), distTo(con, sx, sz))
	moveOrder(foe, x + 1300, z + 400)
	local back = waitFor(45, function() return distTo(con, sx, sz) < 100 and #queue(con) == 0 end)
	result(name .. ".returns", back, "distance to origin=%.0f full %s", distTo(con, sx, sz), fullQueue(con))
end

function scenes.idlejump() idle("idlejump", "jumpcon", "shieldraid", 2000, 1800) end
function scenes.idleair() idle("idleair", "gunshipcon", "cloakraid", 4500, 2800) end

-- A turret is no reason to leave; an unarmed enemy neither.
function scenes.static()
	local con = spawn("tankcon", 0, 4900, 3300)
	wait(15)
	local turret = enemy("turretlaser", 5200, 3300)
	local unarmed = enemy("shieldcon", 4900, 3550)
	local own = 0
	waitFor(15, function() own = math.max(own, ownCount(con)) return false end)
	result("static.ignored", own == 0, "turret distance=%.0f unarmed distance=%.0f own commands=%d",
		dist(con, turret), dist(con, unarmed), own)
	local w = rescueWidget()
	if w then w.options.evadeStatic.value = true end
	local evades = waitFor(10, function() return ownCount(con) > 0 end)
	result("static.option_on", evades, "full %s", fullQueue(con))
	if w then w.options.evadeStatic.value = false end
end

-- The commander stays put unless its button is switched on.
function scenes.commander()
	local com
	for _, id in ipairs(Spring.GetTeamUnits(Spring.GetMyTeamID())) do
		if UnitDefs[Spring.GetUnitDefID(id)].customParams.dynamic_comm then com = id end
	end
	assert(com, "no commander")
	local x, z = pos(com)
	local side = x > Game.mapSizeX / 2 and -1 or 1
	local sx, sz = pos(com)
	local foe = enemy("cloakraid", x + side * 300, z)
	local own = 0
	waitFor(10, function() own = math.max(own, ownCount(com)) return false end)
	result("commander.off_by_default", own == 0 and distTo(com, sx, sz) < 40,
		"%s own commands=%d enemy distance=%.0f", UnitDefs[Spring.GetUnitDefID(com)].name, own, dist(com, foe))
	local before, after = clickButton(com)
	local evades = waitFor(10, function() return ownCount(com) > 0 end)
	result("commander.on_by_button", before == "Evade enemies: off" and after == "Evade enemies: on" and evades,
		"before=%s after=%s full %s", tostring(before), tostring(after), fullQueue(com))
	moveOrder(foe, x + side * 1500, z)
end

-- An opponent that keeps following: the constructor is redirected again and again, with "repeat" switched on.
function scenes.chase()
	local con = spawn("cloakcon", 0, 2600, 1500)
	order(con, CMD.REPEAT, { 1 })
	wait(15)
	buildOrder(con, "energysolar", buildSpot("energysolar", 2450, 1500))
	moveOrder(con, 2400, 1800, CMD.OPT_SHIFT)
	wait(60)
	local before = userQueue(con)
	local foe = enemy("cloakraid", 1600, 1500)
	local since, mostOwn, mostWaits, minDist, changed = frame, 0, 0, math.huge, nil
	for _ = 1, 20 do
		local cx, cz = pos(con)
		local fx, fz = pos(foe)
		local d = math.max(1, dist(con, foe))
		moveOrder(foe, cx + (fx - cx) / d * 420, cz + (fz - cz) / d * 420)
		waitFor(1, function()
			local waits = 0
			for _, c in ipairs(queue(con)) do
				if isOwn(c) and c.id == CMD.WAIT then waits = waits + 1 end
			end
			mostWaits = math.max(mostWaits, waits)
			mostOwn = math.max(mostOwn, ownCount(con))
			minDist = math.min(minDist, dist(con, foe))
			if userQueue(con) ~= before then changed = userQueue(con) end
			return false
		end)
	end
	local redirects = ordersSince(con, since)
	result("chase.redirected", redirects >= 3 and redirects <= 20 and distTo(con, 2600, 1500) > 500,
		"move orders in 20 s=%d distance travelled=%.0f min enemy distance=%.0f", redirects, distTo(con, 2600, 1500), minDist)
	result("chase.no_leftovers", mostWaits == 1 and mostOwn <= 3,
		"most own waits=%d most own commands at once=%d", mostWaits, mostOwn)
	result("chase.queue_preserved", changed == nil, "before: %s changed=%s", before, tostring(changed))
	moveOrder(foe, 1000, 600)
	local resumed = waitFor(40, function() return ownCount(con) == 0 end)
	result("chase.resumes_same_queue", resumed and userQueue(con) == before, "full %s", fullQueue(con))
end

-- Run "radar" (normal line of sight): an unidentified radar dot.
function scenes.radar()
	spawn("staticradar", 0, 2400, 2000)
	local con = spawn("cloakcon", 0, 1500, 2000)
	local w = rescueWidget()
	if w then w.options.radarRange.value = 700 end
	wait(30)
	local foe = enemy("shieldraid", 700, 2000)
	local own, seenDef = 0, false
	waitFor(8, function() own = math.max(own, ownCount(con)) return false end)
	result("radar.resting_dot_ignored", own == 0, "distance=%.0f dot visible=%s def=%s own commands=%d", dist(con, foe),
		tostring(Spring.GetUnitPosition(foe) ~= nil), tostring((Spring.GetUnitDefID(foe))), own)
	moveOrder(foe, 1050, 2000)
	local evades = waitFor(15, function()
		if ownCount(con) > 0 then
			seenDef = Spring.GetUnitDefID(foe)
			return true
		end
	end)
	result("radar.moving_dot_evaded", evades and seenDef == nil, "distance=%.0f def while triggering=%s full %s",
		dist(con, foe), tostring(seenDef), fullQueue(con))
	if w then w.options.radarRange.value = 400 end
end

function widget:UnitDestroyed(id, udid, team, attacker, attackerDef)
	if claimed[id] then
		log("destroyed id=%d %s team=%d frame=%d by=%s", id, UnitDefs[udid].name, team, frame,
			attackerDef and UnitDefs[attackerDef].name or tostring(attacker))
	end
end

--------------------------------------------------------------------------------
-- Scheduler

local threads, stage = {}, 0
local stages = run.stages

local function start(name)
	threads[#threads + 1] = { name = name, co = coroutine.create(scenes[name]) }
	log("scene start %s frame=%d", name, frame)
end

local cheated, begun, cleared = false, nil, false

-- Removes everything the previous scenes left behind, so that no old opponent disturbs the next ones.
local function clearStage()
	local doomed = {}
	for id in pairs(claimed) do
		if Spring.ValidUnitID(id) and not Spring.GetUnitIsDead(id) then
			order(id, CMD.SELFD, {})
			doomed[#doomed + 1] = id
		end
	end
	local gone = waitFor(30, function()
		for _, id in ipairs(doomed) do
			if Spring.ValidUnitID(id) and not Spring.GetUnitIsDead(id) then return false end
		end
		return true
	end)
	claimed = {}
	log("stage cleared units=%d gone=%s", #doomed, tostring(gone))
	wait(60)
end

local function commanderThere()
	for _, id in ipairs(Spring.GetTeamUnits(Spring.GetMyTeamID())) do
		if UnitDefs[Spring.GetUnitDefID(id)].customParams.dynamic_comm then return true end
	end
	return false
end

function widget:GameFrame(f)
	frame = f
	if f % 3 ~= 0 then return end
	if not cheated then
		if f >= 90 and commanderThere() then
			cheated = true
			Spring.SendCommands("cheat 1", "godmode 3")
			if run.globallos then Spring.SendCommands("globallos") end
			Spring.SendCommands("setmaxspeed " .. run.speed, "setminspeed " .. run.speed)
			begun = f + 60
			for _, id in ipairs(Spring.GetTeamUnits(Spring.GetMyTeamID())) do
				order(id, CMD.FIRE_STATE, { 0 }) -- the commander must not shoot the test opponents
				local x, z = pos(id)
				log("start unit %s at %.0f,%.0f", UnitDefs[Spring.GetUnitDefID(id)].name, x, z)
			end
			log("setup widget_loaded=%s", tostring(rescueWidget() ~= nil))
		end
		return
	end
	if f < begun then return end
	local alive = 0
	for _, t in ipairs(threads) do
		if coroutine.status(t.co) ~= "dead" then
			local ok, err = coroutine.resume(t.co)
			if not ok then
				result(t.name .. ".scene_error", false, "%s", tostring(err))
				log("trace %s", (debug.traceback(t.co):gsub("%s+", " ")))
			end
			if coroutine.status(t.co) ~= "dead" then alive = alive + 1 end
		end
	end
	if alive == 0 then
		stage = stage + 1
		if stages[stage] then
			if stage > 1 and not cleared then
				threads = { { name = "clear", co = coroutine.create(clearStage) } }
				cleared, stage = true, stage - 1
			else
				cleared = false
				for _, name in ipairs(stages[stage]) do start(name) end
			end
		elseif stage == #stages + 1 then
			log("DONE frame=%d", f)
		end
	end
end
