function widget:GetInfo()
	return { name = "ZKG151 Scene Probe", desc = "Test only: cheats, scenes and judgements", layer = 10,
		enabled = true, handler = true }
end

-- Scenes for the evade behaviour of "Constructor Rescue" on the real engine. Run through tests/run.py.
-- Enemies hold fire and hold position and stay where they are until a scene removes them.
local selected = VFS.Include("gpscenes.lua", nil, VFS.RAW)
local CMD_RAW_MOVE, CMD_EVADE = 31109, 39871
local frame, co = 0
local function log(...) Spring.Echo("GP " .. string.format(...)) end

local scene = "setup"
local function result(name, ok, ...)
	log("RESULT %s.%s %s %s", scene, name, ok and "PASS" or "FAIL", string.format(...))
end

local function wait(n)
	local untilFrame = frame + n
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

local units = {} -- spawned in the current scene

local function spawn(name, team, x, z)
	local seen = {}
	for _, id in ipairs(Spring.GetAllUnits()) do seen[id] = true end
	Spring.SendCommands(string.format("give 1 %s %d @%d,%d,%d", name, team, x, Spring.GetGroundHeight(x, z), z))
	local found
	waitFor(15, function()
		for _, id in ipairs(Spring.GetAllUnits()) do
			local udid = Spring.GetUnitDefID(id)
			if not seen[id] and udid and UnitDefs[udid].name == name and Spring.GetUnitTeam(id) == team then
				found = id
				return true
			end
		end
	end)
	assert(found, "spawn failed: " .. name)
	units[#units + 1] = found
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

local function order(id, cmd, params, opts)
	Spring.GiveOrderToUnit(id, cmd, params, opts or 0)
end

local function enemy(x, z)
	local id = spawn("cloakraid", 1, x, z)
	order(id, CMD.FIRE_STATE, { 0 })
	order(id, CMD.MOVE_STATE, { 0 })
	return id
end

local function buildSpot(name, x, z)
	local udid = UnitDefNames[name].id
	for r = 0, 320, 32 do
		for dx = -r, r, 32 do
			for dz = -r, r, 32 do
				local bx, by, bz = Spring.Pos2BuildPos(udid, x + dx, Spring.GetGroundHeight(x + dx, z + dz), z + dz)
				if Spring.TestBuildOrder(udid, bx, by, bz, 0) == 2 then return bx, bz end
			end
		end
	end
	error("no build spot for " .. name)
end

-- A queued job with its success test.
local function build(x, z)
	local bx, bz = buildSpot("energywind", x, z)
	return {
		label = string.format("build@%d,%d", bx, bz), x = bx, z = bz,
		give = function(id, opts) order(id, -UnitDefNames.energywind.id, { bx, Spring.GetGroundHeight(bx, bz), bz, 0 }, opts) end,
		done = function()
			for _, u in ipairs(Spring.GetTeamUnits(0)) do
				if UnitDefs[Spring.GetUnitDefID(u)].name == "energywind" and distTo(u, bx, bz) < 40 then
					local _, _, _, _, p = Spring.GetUnitHealth(u)
					return p >= 1
				end
			end
		end,
	}
end

local function move(x, z)
	return {
		label = string.format("move@%d,%d", x, z), x = x, z = z,
		give = function(id, opts) order(id, CMD_RAW_MOVE, { x, Spring.GetGroundHeight(x, z), z }, opts) end,
		done = function(id) return distTo(id, x, z) < 110 end,
	}
end

local function give(id, jobs)
	for i, job in ipairs(jobs) do job.give(id, i > 1 and CMD.OPT_SHIFT or 0) end
end

local function queue(id) return Spring.GetUnitCommands(id, -1) or {} end

local function show(id)
	local out = {}
	for _, c in ipairs(queue(id)) do
		out[#out + 1] = string.format("%d%s(%s)", c.id, c.options.internal and "i" or "",
			c.params[3] and string.format("%.0f,%.0f", c.params[1], c.params[3]) or tostring(c.params[1] or ""))
	end
	return "[" .. table.concat(out, " ") .. "]"
end

local function hasWait(id, internalOnly)
	for _, c in ipairs(queue(id)) do
		if c.id == CMD.WAIT and (c.options.internal or not internalOnly) then return true end
	end
	return false
end

-- Messages of the widget which give up on evading, per scene.
local gaveUp = 0
function widget:AddConsoleLine(line)
	if string.find(line, "Constructor Rescue: ", 1, true) and string.find(line, "no safe order left", 1, true) then
		gaveUp = gaveUp + 1
	end
end

-- Every order to an own unit.
local moves, waits = {}, {}
function widget:UnitCommand(id, _, team, cmd, params, _, _, _, fromSynced)
	if team ~= 0 then return end
	if cmd == CMD.INSERT and params[2] == CMD_RAW_MOVE then moves[id] = (moves[id] or 0) + 1 end
	if (cmd == CMD.WAIT or (cmd == CMD.INSERT and params[2] == CMD.WAIT)) and not fromSynced then
		waits[id] = (waits[id] or 0) + 1
	end
end

-- Follows a builder until all jobs are done (in any order); returns the order of completion.
local function follow(con, jobs, seconds, every)
	local finished, count, longestWait, waitSince = {}, 0, 0
	local done = {}
	waitFor(seconds, function()
		if every then every() end
		for i, job in ipairs(jobs) do
			if not done[i] and job.done(con) then
				done[i] = frame
				count = count + 1
				finished[#finished + 1] = i
				log("%s job %d %s done at %.0f s queue %s", scene, i, job.label, frame / 30, show(con))
			end
		end
		if hasWait(con) then
			waitSince = waitSince or frame
			longestWait = math.max(longestWait, frame - waitSince)
		else
			waitSince = nil
		end
		return count == #jobs
	end)
	log("%s end queue %s at %d,%d inserted_moves=%d wait_orders=%d longest_wait=%.0fs", scene, show(con),
		math.floor(select(1, pos(con))), math.floor(select(2, pos(con))), moves[con] or 0, waits[con] or 0,
		longestWait / 30)
	return table.concat(finished, ","), count, longestWait / 30
end

local function judge(con, jobs, seconds, wantOrder, maxMoves)
	local finished, count, longest = follow(con, jobs, seconds)
	result("all_jobs_done", count == #jobs, "%d of %d within %d s, order %s, queue %s", count, #jobs, seconds,
		finished, show(con))
	if wantOrder then result("order", finished == wantOrder, "completion order %s, wanted %s", finished, wantOrder) end
	result("never_waits", (waits[con] or 0) == 0 and longest == 0, "wait orders=%d longest wait in queue=%.0f s",
		waits[con] or 0, longest)
	result("gives_up_once", gaveUp <= 1, "messages=%d", gaveUp)
	if maxMoves then
		result("bounded", (moves[con] or 0) <= maxMoves, "evade moves inserted=%d, allowed %d", moves[con] or 0, maxMoves)
	end
end

local scenes = {}

-- The enemy stays where the first job is.
function scenes.origin()
	local con = spawn("cloakcon", 0, 1500, 900)
	local jobs = { build(1600, 900), build(2900, 900), move(2900, 1600) }
	give(con, jobs)
	wait(30)
	enemy(1450, 700)
	local evaded = waitFor(15, function() return (moves[con] or 0) > 0 end)
	result("evades", evaded, "queue %s", show(con))
	judge(con, jobs, 150, "2,3,1", 14)
end

-- The enemy stays at the target of the second job.
function scenes.goal()
	local con = spawn("cloakcon", 0, 900, 900)
	enemy(3400, 900)
	wait(15)
	local jobs = { move(1500, 900), build(3150, 900), build(1500, 1600) }
	give(con, jobs)
	judge(con, jobs, 170, "1,3,2", 14)
end

-- Only one job and the enemy stays next to it: bounded evasions, then it is carried out.
function scenes.single()
	local con = spawn("cloakcon", 0, 1500, 900)
	local jobs = { build(1600, 900) }
	give(con, jobs)
	wait(30)
	local foe = enemy(1450, 700)
	local evaded = waitFor(15, function() return (moves[con] or 0) > 0 end)
	result("evades", evaded, "queue %s", show(con))
	judge(con, jobs, 150, "1", 8)
end

-- The enemy goes away again: same order as before, nothing changes in the queue.
function scenes.leaves()
	local con = spawn("cloakcon", 0, 1500, 900)
	local jobs = { build(1600, 900), move(1600, 1500) }
	give(con, jobs)
	wait(30)
	local foe = enemy(1400, 750)
	local evaded = waitFor(15, function() return (moves[con] or 0) > 0 end)
	local nearest = distTo(con, pos(foe))
	waitFor(6, function() return false end)
	local away = distTo(con, pos(foe))
	result("evades", evaded and away > nearest + 100, "distance to enemy %.0f -> %.0f queue %s", nearest, away, show(con))
	units[#units] = nil
	Spring.SendCommands("luarules destroyunit " .. foe)
	judge(con, jobs, 90, "1,2", 3)
end

-- Both goals are safe, the way leads past an enemy.
function scenes.path()
	local con = spawn("cloakcon", 0, 900, 900)
	enemy(2200, 1250)
	wait(15)
	local jobs = { move(3500, 900) }
	give(con, jobs)
	judge(con, jobs, 150, "1", 10)
end

-- No job: step away and stay there.
function scenes.idle()
	local con = spawn("cloakcon", 0, 1500, 900)
	wait(15)
	local foe = enemy(1300, 900)
	local before = distTo(con, 1300, 900)
	waitFor(20, function() return false end)
	local x, z = pos(con)
	local away = distTo(con, 1300, 900)
	waitFor(10, function() return false end)
	result("steps_away_and_stays", away > before + 150 and distTo(con, x, z) < 20 and #queue(con) == 0,
		"distance %.0f -> %.0f, drift in 10 s %.0f, queue %s", before, away, distTo(con, x, z), show(con))
	result("never_waits", (waits[con] or 0) == 0 and not hasWait(con), "wait orders=%d", waits[con] or 0)
end

-- The game restarts units by switching the wait state twice, also during an evasion.
function scenes.gamewait()
	local con = spawn("cloakcon", 0, 1500, 900)
	local jobs = { build(1600, 900), move(1600, 1500) }
	give(con, jobs)
	wait(30)
	local foe = enemy(1400, 750)
	waitFor(15, function() return (moves[con] or 0) > 0 end)
	wait(20)
	log("gamewait before double wait %s", show(con))
	order(con, CMD.WAIT, {})
	order(con, CMD.WAIT, {})
	wait(60)
	result("no_wait_left", not hasWait(con), "queue %s", show(con))
	units[#units] = nil
	Spring.SendCommands("luarules destroyunit " .. foe)
	waits[con] = 0 -- those two came from the probe
	judge(con, jobs, 90)
end

-- A wait order of the player stays and is not duplicated.
function scenes.userwait()
	local con = spawn("cloakcon", 0, 1500, 900)
	local job = move(1600, 1500)
	order(con, CMD.WAIT, {})
	job.give(con, CMD.OPT_SHIFT)
	wait(30)
	waits[con] = 0
	local foe = enemy(1300, 900)
	local before = distTo(con, 1300, 900)
	waitFor(20, function() return false end)
	local q = queue(con)
	result("evades_and_keeps_user_wait", distTo(con, 1300, 900) > before + 150 and #q == 2 and q[1].id == CMD.WAIT
		and not q[1].options.internal and (waits[con] or 0) == 0, "distance %.0f -> %.0f queue %s", before,
		distTo(con, 1300, 900), show(con))
end

-- Wait orders left behind by the previous version (internal, parameter 39871).
function scenes.residue()
	local a = spawn("cloakcon", 0, 900, 900)
	local b = spawn("cloakcon", 0, 900, 1300)
	local c = spawn("cloakcon", 0, 900, 1700)
	wait(15)
	widgetHandler:DisableWidget("Constructor Rescue")
	wait(15)
	local ja, jb, jc = move(1700, 900), move(1700, 1300), move(1700, 1700)
	order(a, CMD.INSERT, { 0, CMD.WAIT, CMD.OPT_INTERNAL, CMD_EVADE }, CMD.OPT_ALT)
	ja.give(a, CMD.OPT_SHIFT)
	order(b, CMD.INSERT, { 0, CMD.WAIT, 0 }, CMD.OPT_ALT) -- the player's own wait
	jb.give(b, CMD.OPT_SHIFT)
	wait(30)
	local ax, az = pos(a)
	local bx, bz = pos(b)
	wait(90)
	result("setup_stuck", hasWait(a, true) and distTo(a, ax, az) < 5, "drift %.0f queue %s", distTo(a, ax, az),
		show(a))
	local present = false
	widgetHandler:EnableWidget("Constructor Rescue")
	for _, w in ipairs(widgetHandler.widgets) do
		if w.whInfo.name == "Constructor Rescue" then present = true end
	end
	waits[a], waits[b] = 0, 0
	local removed = waitFor(5, function() return not hasWait(a) end)
	result("removed_at_start", present and removed, "widget=%s queue %s", tostring(present), show(a))
	order(c, CMD.INSERT, { 0, CMD.WAIT, CMD.OPT_INTERNAL, CMD_EVADE }, CMD.OPT_ALT) -- arrives late
	jc.give(c, CMD.OPT_SHIFT)
	waits[c] = 0
	local both = 0
	waitFor(60, function()
		both = (ja.done(a) and 1 or 0) + (jc.done(c) and 1 or 0)
		return both == 2
	end)
	result("moves_on", both == 2, "done=%d queues %s %s", both, show(a), show(c))
	result("user_wait_kept", hasWait(b) and distTo(b, bx, bz) < 5, "drift %.0f queue %s", distTo(b, bx, bz),
		show(b))
end

local function select1(id)
	Spring.SelectUnitArray({ id })
	wait(20)
	assert(Spring.GetSelectedUnits()[1] == id, "selection failed")
end

-- A manual order wins over a running evasion.
function scenes.manual()
	local con = spawn("cloakcon", 0, 1500, 900)
	wait(15)
	local foe = enemy(1300, 900)
	waitFor(15, function() return (moves[con] or 0) > 0 end)
	wait(15)
	local job = move(1500, 1200)
	select1(con)
	local params = { job.x, Spring.GetGroundHeight(job.x, job.z), job.z }
	if not widgetHandler:CommandNotify(CMD_RAW_MOVE, params, { coded = 0 }) then job.give(con, 0) end
	Spring.SelectUnitArray({})
	wait(30)
	local q = queue(con)
	result("user_order_in_front", #q == 1 and not q[1].options.internal, "queue %s", show(con))
	local n = moves[con]
	wait(90)
	result("pause", moves[con] == n, "evade moves during the pause: %d", moves[con] - n)
end

-- The button switches one constructor off and on again.
function scenes.toggle()
	local off = spawn("cloakcon", 0, 1500, 900)
	local on = spawn("cloakcon", 0, 1500, 1100)
	wait(15)
	select1(off)
	local taken = widgetHandler:CommandNotify(CMD_EVADE, {}, { coded = 0 })
	Spring.SelectUnitArray({})
	local foe = enemy(1300, 1000)
	waitFor(8, function() return false end)
	result("off_stays", taken and (moves[off] or 0) == 0 and (moves[on] or 0) > 0, "moves off=%d on=%d",
		moves[off] or 0, moves[on] or 0)
	select1(off)
	widgetHandler:CommandNotify(CMD_EVADE, {}, { coded = 0 })
	Spring.SelectUnitArray({})
	local evades = waitFor(8, function() return (moves[off] or 0) > 0 end)
	result("on_again", evades, "moves=%d", moves[off] or 0)
end

local all = { "origin", "goal", "single", "leaves", "path", "idle", "gamewait", "userwait", "residue", "manual", "toggle" }

local function run()
	wait(30)
	for _, c in ipairs({ "cheat 1", "godmode 3", "globallos", "setmaxspeed 8", "setminspeed 8" }) do Spring.SendCommands(c) end
	wait(10)
	local loaded = false
	for _, w in ipairs(widgetHandler.widgets) do
		if w.whInfo.name == "Constructor Rescue" then loaded = true end
	end
	log("setup widget_loaded=%s", tostring(loaded))
	for _, name in ipairs(#selected > 0 and selected or all) do
		scene = name
		log("%s start at %.0f s", name, frame / 30)
		Spring.SendCommands("atm")
		gaveUp = 0
		scenes[name]()
		for _, id in ipairs(units) do
			if Spring.ValidUnitID(id) then Spring.SendCommands("luarules destroyunit " .. id) end
		end
		for _, id in ipairs(Spring.GetTeamUnits(0)) do
			if UnitDefs[Spring.GetUnitDefID(id)].name == "energywind" then
				Spring.SendCommands("luarules destroyunit " .. id)
			end
		end
		units = {}
		wait(150) -- wrecks and orders of the scene
	end
	log("DONE")
end

function widget:GameFrame(n)
	frame = n
	co = co or coroutine.create(run)
	if coroutine.status(co) ~= "dead" then
		local ok, err = coroutine.resume(co)
		if not ok then
			result("crash", false, "%s", tostring(err))
			log("DONE")
		end
	end
end
