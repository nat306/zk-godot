--------------------------------------------------------------------------------
--  Constructor Rescue: mobile constructors step out of the way of armed
--  enemies and then carry on with their command queue.
--
--  Licensed under the terms of the GNU GPL, v2 or later.
--------------------------------------------------------------------------------

function widget:GetInfo()
	return {
		name    = "Constructor Rescue",
		desc    = "Constructors evade armed enemies, wait at a safe distance and then resume their queue.",
		author  = "zk-godot project",
		date    = "2026",
		license = "GNU GPL, v2 or later",
		layer   = -1, -- See user commands early, before other widgets can consume them.
		enabled = true,
	}
end

--------------------------------------------------------------------------------
-- Constants

local sp = Spring

local CMD_RAW_MOVE  = 31109
local CMD_RAW_BUILD = 31110
local CMD_AREA_MEX  = 30100
local CMD_JUMP      = 38521
local CMD_EVADE     = 39871 -- Command ID of the toggle button.

local INTERNAL = CMD.OPT_INTERNAL

local UPDATE_FRAMES   = 10   -- Threat check about three times per second.
local ORDER_GAP       = 30   -- Minimum frames between two orders to one unit.
local CONFIRM_FRAMES  = 90   -- Time an order may take to show up in the queue.
local CLEANUP_FRAMES  = 45   -- Time to catch own orders which were still in flight.
local SCAN_DEPTH      = 8    -- Queue entries searched for own commands.
local MAX_SPEED_PAD   = 300  -- Upper limit of the speed dependent reserve.
local MAX_RANGE       = 1500 -- Longer weapon ranges are treated as this.
local COMM_RANGE      = 300  -- Enemy commander whose weapons are unknown.
local RADAR_SPEED     = 20   -- Elmos per second above which a radar dot is moving.
local MAP_EDGE        = 48

local ICON_ON  = "LuaUI/Images/commands/Bold/retreat.png"
local ICON_OFF = "LuaUI/Images/commands/states/retreat_off.png"

local queueCommands = {
	[CMD.STOP] = true, [CMD.WAIT] = true, [CMD.TIMEWAIT] = true, [CMD.GATHERWAIT] = true,
	[CMD.SQUADWAIT] = true, [CMD.DEATHWAIT] = true, [CMD.MOVE] = true, [CMD.PATROL] = true,
	[CMD.FIGHT] = true, [CMD.ATTACK] = true, [CMD.AREA_ATTACK] = true, [CMD.GUARD] = true,
	[CMD.REPAIR] = true, [CMD.RECLAIM] = true, [CMD.RESTORE] = true, [CMD.RESURRECT] = true,
	[CMD.CAPTURE] = true, [CMD.LOAD_ONTO] = true, [CMD.LOAD_UNITS] = true,
	[CMD.UNLOAD_UNIT] = true, [CMD.UNLOAD_UNITS] = true, [CMD.MANUALFIRE] = true,
	[CMD.INSERT] = true,
	[CMD_RAW_MOVE] = true, [CMD_RAW_BUILD] = true, [CMD_AREA_MEX] = true, [CMD_JUMP] = true,
}

--------------------------------------------------------------------------------
-- Options

options_path = "Settings/Unit Behaviour/Constructor Rescue"
options_order = {
	"defaultOn", "commandersOn", "reserve", "leadTime", "clearMargin", "waitTime",
	"manualPause", "evadeStatic", "radarContacts", "radarRange",
}
options = {
	defaultOn = {
		name = "Constructors evade by default",
		type = "bool", value = true, noHotkey = true,
		desc = "Applies to every constructor whose button has not been used.",
	},
	commandersOn = {
		name = "Commanders evade by default",
		type = "bool", value = false, noHotkey = true,
	},
	reserve = {
		name = "Safety reserve beyond weapon range (elmos)",
		type = "number", value = 100, min = 0, max = 500, step = 10,
	},
	leadTime = {
		name = "Extra reserve: seconds of enemy movement",
		type = "number", value = 2, min = 0, max = 5, step = 0.5,
	},
	clearMargin = {
		name = "Extra distance before work resumes (elmos)",
		type = "number", value = 150, min = 50, max = 600, step = 10,
	},
	waitTime = {
		name = "Quiet time before work resumes (seconds)",
		type = "number", value = 3, min = 1, max = 30, step = 1,
	},
	manualPause = {
		name = "No evasion after a manual order (seconds)",
		type = "number", value = 5, min = 0, max = 60, step = 1,
	},
	evadeStatic = {
		name = "Also evade stationary defences",
		type = "bool", value = false, noHotkey = true,
		desc = "Off: building close to turrets is left alone.",
	},
	radarContacts = {
		name = "Evade unidentified moving radar dots",
		type = "bool", value = true, noHotkey = true,
	},
	radarRange = {
		name = "Radar dot danger distance (elmos)",
		type = "number", value = 400, min = 100, max = 1000, step = 50,
	},
}

--------------------------------------------------------------------------------
-- State

local myTeamID
local active = false

local builders = {}   -- unitID -> unitDefID of own mobile constructors
local overrides = {}  -- unitID -> true/false set with the button
local states = {}     -- unitID -> evasion state
local pausedUntil = {} -- unitID -> frame
local radarTracks = {} -- enemy unitID -> {x, z, frame, moving, seen}

--------------------------------------------------------------------------------
-- Unit definitions

local function IsConstructorDef(ud)
	return ud and ud.isBuilder and not ud.isImmobile and (ud.speed or 0) > 0
		and ((ud.buildOptions and #ud.buildOptions > 0) or ud.canResurrect)
end

local function IsCommanderDef(ud)
	local cp = ud.customParams
	return (cp.dynamic_comm or cp.commtype or cp.level) and true or false
end

local function IsEnabled(unitID)
	if overrides[unitID] ~= nil then
		return overrides[unitID]
	end
	local unitDefID = builders[unitID]
	if not unitDefID then
		return false
	end
	if IsCommanderDef(UnitDefs[unitDefID]) then
		return options.commandersOn.value
	end
	return options.defaultOn.value
end

local function WeaponCanHit(weapon, wd, targetDef, inWater)
	if not wd or wd.isShield or wd.type == "Shield" or wd.manualFire then
		return false
	end
	if (wd.interceptor or 0) ~= 0 then
		return false
	end
	local cp = wd.customParams or {}
	if cp.bogus or string.find(wd.name or "", "bogus") or string.find(wd.name or "", "fake") then
		return false
	end
	if wd.type == "TorpedoLauncher" and not inWater then
		return false
	end
	if weapon.onlyTargets and next(weapon.onlyTargets) then
		for category in pairs(weapon.onlyTargets) do
			if targetDef.modCategories[category] then
				return true
			end
		end
		return false
	end
	return true
end

local rangeCache = {}

-- Reach of an enemy type against one of our constructor types, nil if harmless.
local function ThreatRange(enemyID, enemyDefID, ownDefID, inWater)
	local ed = UnitDefs[enemyDefID]
	local own = UnitDefs[ownDefID]

	if ed.customParams.dynamic_comm then
		local range
		for slot = 1, 2 do
			local num = sp.GetUnitRulesParam(enemyID, "comm_weapon_num_" .. slot)
			local weapon = num and ed.weapons[num]
			local wd = weapon and WeaponDefs[weapon.weaponDef]
			if wd and WeaponCanHit(weapon, wd, own, inWater) then
				range = math.max(range or 0, wd.range)
			end
		end
		return range or COMM_RANGE
	end

	local key = enemyDefID .. ":" .. ownDefID .. (inWater and "w" or "")
	local cached = rangeCache[key]
	if cached ~= nil then
		return cached or nil
	end
	local range
	for i = 1, #ed.weapons do
		local weapon = ed.weapons[i]
		local wd = WeaponDefs[weapon.weaponDef]
		if WeaponCanHit(weapon, wd, own, inWater) then
			range = math.max(range or 0, math.min(wd.range, MAX_RANGE))
		end
	end
	if ed.canKamikaze and not own.canFly then
		local blast = WeaponDefNames[string.lower(ed.selfDExplosion or "")]
		local reach = (ed.kamikazeDistance or 0) + (blast and blast.damageAreaOfEffect or 0)
		range = math.max(range or 0, reach)
	end
	rangeCache[key] = range or false
	return range
end

--------------------------------------------------------------------------------
-- Enemies

local function RadarDotMoving(enemyID, x, z, frame)
	local track = radarTracks[enemyID]
	if not track or frame - track.seen > 3 * UPDATE_FRAMES then
		radarTracks[enemyID] = {x = x, z = z, frame = frame, seen = frame, moving = false}
		return false
	end
	track.seen = frame
	local age = frame - track.frame
	if age >= 30 then
		local dx, dz = x - track.x, z - track.z
		track.moving = math.sqrt(dx*dx + dz*dz) * 30 / age > RADAR_SPEED
		track.x, track.z, track.frame = x, z, frame
	end
	return track.moving
end

local function CollectEnemies(frame)
	local enemies = {}
	local units = sp.GetAllUnits()
	for i = 1, #units do
		local unitID = units[i]
		if not sp.IsUnitAllied(unitID) and not sp.GetUnitNeutral(unitID) then
			local x, _, z = sp.GetUnitPosition(unitID)
			if x then
				local unitDefID = sp.GetUnitDefID(unitID)
				local _, _, _, _, buildProgress = sp.GetUnitHealth(unitID)
				local enemy = {id = unitID, defID = unitDefID, x = x, z = z}
				if not unitDefID then
					enemy.moving = RadarDotMoving(unitID, x, z, frame)
					enemies[#enemies + 1] = enemy
				elseif (buildProgress or 1) >= 1 then
					enemies[#enemies + 1] = enemy
				end
			end
		end
	end
	return enemies
end

-- Danger circles for one constructor. "trigger" circles start and prolong an
-- evasion; the others are only avoided when choosing where to go.
local function DangerCircles(unitID, enemies)
	local ownDefID = builders[unitID]
	local _, y = sp.GetUnitPosition(unitID)
	local inWater = (y or 0) < -5
	local circles = {}
	for i = 1, #enemies do
		local e = enemies[i]
		if e.defID then
			local range = ThreatRange(e.id, e.defID, ownDefID, inWater)
			if range then
				local ed = UnitDefs[e.defID]
				local static = ed.isImmobile or (ed.speed or 0) <= 0
				local radius = range + options.reserve.value
				if not static then
					radius = radius + math.min(ed.speed * options.leadTime.value, MAX_SPEED_PAD)
				end
				circles[#circles + 1] = {x = e.x, z = e.z, r = radius,
					trigger = (not static) or options.evadeStatic.value}
			end
		elseif options.radarContacts.value then
			circles[#circles + 1] = {x = e.x, z = e.z,
				r = e.moving and options.radarRange.value or options.radarRange.value / 2,
				trigger = e.moving}
		end
	end
	return circles
end

local function Threatened(circles, x, z, margin)
	for i = 1, #circles do
		local c = circles[i]
		if c.trigger then
			local dx, dz = x - c.x, z - c.z
			local r = c.r + margin
			if dx*dx + dz*dz <= r*r then
				return true
			end
		end
	end
	return false
end

-- Smallest distance to the border of any danger circle (negative: inside).
local function Slack(circles, x, z)
	local best = math.huge
	for i = 1, #circles do
		local c = circles[i]
		local dx, dz = x - c.x, z - c.z
		best = math.min(best, math.sqrt(dx*dx + dz*dz) - c.r)
	end
	return best
end

--------------------------------------------------------------------------------
-- Escape destination

local ANGLES = {0, 30, -30, 60, -60, 90, -90, 120, -120, 150, -150, 180}
local DISTANCE_FACTORS = {1, 1.5, 2.2}

local function FindDestination(unitID, circles)
	local ownDefID = builders[unitID]
	local x, _, z = sp.GetUnitPosition(unitID)
	local margin = options.clearMargin.value

	local awayX, awayZ, need = 0, 0, 0
	for i = 1, #circles do
		local c = circles[i]
		local dx, dz = x - c.x, z - c.z
		local d = math.max(1, math.sqrt(dx*dx + dz*dz))
		local depth = c.r + margin + 100 - d
		if depth > 0 then
			awayX = awayX + dx / d * depth
			awayZ = awayZ + dz / d * depth
			if c.trigger then
				need = math.max(need, c.r + margin - d)
			end
		end
	end
	need = math.max(need + 80, 160)
	local baseAngle = math.atan2(awayZ, awayX)
	local slackNow = Slack(circles, x, z)
	local floor = math.min(slackNow, 0) - 24 -- The way out must not lead deeper in.

	local best, bestSlack
	for f = 1, #DISTANCE_FACTORS do
		for a = 1, #ANGLES do
			local angle = baseAngle + math.rad(ANGLES[a])
			local length = need * DISTANCE_FACTORS[f]
			local tx = math.max(MAP_EDGE, math.min(Game.mapSizeX - MAP_EDGE, x + math.cos(angle) * length))
			local tz = math.max(MAP_EDGE, math.min(Game.mapSizeZ - MAP_EDGE, z + math.sin(angle) * length))
			local ty = sp.GetGroundHeight(tx, tz)
			if UnitDefs[ownDefID].canFly or sp.TestMoveOrder(ownDefID, tx, ty, tz) then
				local clearWay = true
				for step = 1, 4 do
					local t = step / 4
					if Slack(circles, x + (tx - x) * t, z + (tz - z) * t) < floor then
						clearWay = false
						break
					end
				end
				if clearWay then
					local slack = Slack(circles, tx, tz)
					if slack >= margin * 0.5 then
						return tx, ty, tz
					end
					if not bestSlack or slack > bestSlack then
						best, bestSlack = {tx, ty, tz}, slack
					end
				end
			end
		end
	end
	if best and bestSlack > slackNow + 32 then
		return best[1], best[2], best[3]
	end
end

--------------------------------------------------------------------------------
-- Queue handling

local function IsInternal(opts)
	return opts % (2 * INTERNAL) >= INTERNAL
end

-- Positions and tags of our own commands in the queue.
local function ScanQueue(unitID, s)
	local found = {}
	for i = 1, math.min(sp.GetUnitCommandCount(unitID) or 0, SCAN_DEPTH) do
		local cmdID, opts, tag, x, _, z = sp.GetUnitCurrentCommand(unitID, i)
		if cmdID and IsInternal(opts) then
			if cmdID == CMD.WAIT and not found.waitTag then
				found.waitPos, found.waitTag = i, tag
			elseif cmdID == CMD_RAW_MOVE and x and z then
				for t = 1, #s.targets do
					local target = s.targets[t]
					if math.abs(x - target[1]) < 1 and math.abs(z - target[2]) < 1 then
						if t == #s.targets then
							found.movePos, found.moveTag = i, tag
						else
							found.oldTags = found.oldTags or {}
							found.oldTags[#found.oldTags + 1] = tag
						end
						break
					end
				end
			end
		end
	end
	return found
end

local function RemoveTags(unitID, tags)
	if #tags > 0 then
		sp.GiveOrderToUnit(unitID, CMD.REMOVE, tags, 0)
	end
end

local function RemoveOwn(unitID, found, withWait)
	local tags = {}
	if withWait and found.waitTag then
		tags[#tags + 1] = found.waitTag
	end
	if found.moveTag then
		tags[#tags + 1] = found.moveTag
	end
	for i = 1, #(found.oldTags or {}) do
		tags[#tags + 1] = found.oldTags[i]
	end
	RemoveTags(unitID, tags)
end

local function InsertMove(unitID, x, y, z)
	sp.GiveOrderToUnit(unitID, CMD.INSERT, {0, CMD_RAW_MOVE, INTERNAL, x, y, z}, CMD.OPT_ALT)
end

-- Take back everything we ordered, including orders which are still in flight.
local function Cancel(unitID, frame)
	local s = states[unitID]
	if not s or s.phase == "cleanup" then
		return
	end
	local hasWait = s.phase == "evading"
	RemoveOwn(unitID, ScanQueue(unitID, s), hasWait)
	states[unitID] = {phase = "cleanup", targets = s.targets, hadWait = hasWait,
		untilFrame = frame + CLEANUP_FRAMES, inFlight = not s.confirmed}
end

local function Override(unitID, frame)
	Cancel(unitID, frame)
	pausedUntil[unitID] = frame + options.manualPause.value * 30
end

-- True if the queue holds nothing but internally generated move orders,
-- apart from the commands whose tags are in "own".
local function IsIdle(unitID, own)
	for i = 1, sp.GetUnitCommandCount(unitID) or 0 do
		local cmdID, opts, tag = sp.GetUnitCurrentCommand(unitID, i)
		if not ((own and own[tag])
				or (IsInternal(opts) and (cmdID == CMD_RAW_MOVE or cmdID == CMD.MOVE))) then
			return false
		end
	end
	return true
end

-- Position the first command behind our own ones is heading for.
local function ResumeTarget(unitID, first)
	local cmdID, _, _, p1, p2, p3, p4, p5 = sp.GetUnitCurrentCommand(unitID, first)
	if cmdID == CMD_RAW_BUILD then
		cmdID, _, _, p1, p2, p3, p4, p5 = sp.GetUnitCurrentCommand(unitID, first + 1)
	end
	if not cmdID or not p1 then
		return
	end
	if p3 and (not p5) then
		return p1, p3
	end
	if cmdID == CMD.REPAIR or cmdID == CMD.GUARD or cmdID == CMD.CAPTURE
			or cmdID == CMD.RECLAIM or cmdID == CMD.RESURRECT then
		-- A single unit or feature, possibly followed by the area it came from.
		local x, _, z
		if p1 >= Game.maxUnits then
			x, _, z = sp.GetFeaturePosition(p1 - Game.maxUnits)
		else
			x, _, z = sp.GetUnitPosition(p1)
		end
		return x, z
	end
	if p3 then
		return p1, p3
	end
end

local function CanBeOrdered(unitID)
	if sp.GetUnitIsStunned(unitID) or sp.GetUnitTransporter(unitID) then
		return false
	end
	return sp.GetUnitRulesParam(unitID, "retreat") ~= 1
		and sp.GetUnitRulesParam(unitID, "morphing") ~= 1
end

--------------------------------------------------------------------------------
-- Behaviour

local function StartEvasion(unitID, circles, frame, previous)
	local tx, ty, tz = FindDestination(unitID, circles)
	if not tx then
		return false
	end
	local x, _, z = sp.GetUnitPosition(unitID)
	local idle = (previous and previous.idle) or (not previous and IsIdle(unitID))
	InsertMove(unitID, tx, ty, tz)
	sp.GiveOrderToUnit(unitID, CMD.INSERT, {1, CMD.WAIT, INTERNAL}, CMD.OPT_ALT)
	states[unitID] = {
		phase = "evading",
		targets = {{tx, tz}},
		originX = previous and previous.originX or x,
		originZ = previous and previous.originZ or z,
		idle = idle,
		orderFrame = frame,
		confirmed = false,
	}
	return true
end

local function Resume(unitID, s, found, frame)
	local own = {}
	if found.waitTag then
		own[found.waitTag] = true
	end
	if found.moveTag then
		own[found.moveTag] = true
	end
	for i = 1, #(found.oldTags or {}) do
		own[found.oldTags[i]] = true
	end
	-- Idle constructors go back unless they have been given work meanwhile.
	local goHome = s.idle and IsIdle(unitID, own)
	RemoveOwn(unitID, found, true)
	if not goHome then
		states[unitID] = nil
		return
	end
	local y = sp.GetGroundHeight(s.originX, s.originZ)
	InsertMove(unitID, s.originX, y, s.originZ)
	states[unitID] = {
		phase = "returning",
		targets = {{s.originX, s.originZ}},
		originX = s.originX, originZ = s.originZ,
		idle = true,
		orderFrame = frame,
		confirmed = false,
	}
end

local function UpdateEvading(unitID, s, circles, frame)
	local found = ScanQueue(unitID, s)

	if not s.confirmed then
		local moveShown = found.movePos == 1
		local arrived = found.waitPos == 1 and not found.movePos
		if (moveShown and found.waitPos == 2) or (arrived and frame - s.orderFrame > ORDER_GAP) then
			s.confirmed = true
			RemoveTags(unitID, found.oldTags or {})
		elseif frame - s.orderFrame > CONFIRM_FRAMES then
			-- Something else got in the way, take back what is there.
			Override(unitID, frame)
		end
		return
	end

	-- Our commands must still lead the queue: [move, wait, ...] or [wait, ...].
	local expected = found.movePos and (found.movePos == 1 and found.waitPos == 2)
		or (not found.movePos and found.waitPos == 1)
	if not expected then
		if found.oldTags and found.waitTag then
			return -- A replaced move order is still being removed.
		end
		Override(unitID, frame) -- Someone else gave an order.
		return
	end

	local x, _, z = sp.GetUnitPosition(unitID)
	local margin = options.clearMargin.value

	if Threatened(circles, x, z, 0) and frame - s.orderFrame >= ORDER_GAP then
		local target = s.targets[#s.targets]
		if (not found.movePos) or Slack(circles, target[1], target[2]) < 0 then
			local tx, ty, tz = FindDestination(unitID, circles)
			if tx and (math.abs(tx - target[1]) > 64 or math.abs(tz - target[2]) > 64) then
				InsertMove(unitID, tx, ty, tz)
				if found.moveTag then
					RemoveTags(unitID, {found.moveTag})
				end
				s.targets = {target, {tx, tz}}
				s.orderFrame = frame
				s.confirmed = false
				s.safeSince = nil
				return
			end
		end
	end

	local goalX, goalZ = ResumeTarget(unitID, found.waitPos + 1)
	local unsafe = Threatened(circles, x, z, margin)
		or Threatened(circles, s.originX, s.originZ, margin)
		or (goalX and goalZ and Threatened(circles, goalX, goalZ, margin))
	if unsafe then
		s.safeSince = nil
		return
	end
	s.safeSince = s.safeSince or frame
	if frame - s.safeSince >= options.waitTime.value * 30 then
		Resume(unitID, s, found, frame)
	end
end

local function UpdateReturning(unitID, s, circles, frame)
	local found = ScanQueue(unitID, s)
	if not s.confirmed then
		if found.movePos == 1 then
			s.confirmed = true
		elseif frame - s.orderFrame > CONFIRM_FRAMES then
			Cancel(unitID, frame)
		end
		return
	end
	if found.movePos ~= 1 then
		-- Arrived, or another order took over.
		RemoveOwn(unitID, found, false)
		states[unitID] = nil
		return
	end
	local x, _, z = sp.GetUnitPosition(unitID)
	if Threatened(circles, x, z, 0) and frame - s.orderFrame >= ORDER_GAP and CanBeOrdered(unitID) then
		if StartEvasion(unitID, circles, frame, s) then
			RemoveTags(unitID, {found.moveTag})
		end
	end
end

local function UpdateCleanup(unitID, s, frame)
	if s.inFlight then
		local found = ScanQueue(unitID, s)
		-- Orders sent before the cancellation may only appear now.
		RemoveOwn(unitID, found, s.hadWait)
	end
	if frame >= s.untilFrame then
		states[unitID] = nil
	end
end

local function UpdateUnit(unitID, enemies, frame)
	local s = states[unitID]
	if s and s.phase == "cleanup" then
		UpdateCleanup(unitID, s, frame)
		return
	end
	if not IsEnabled(unitID) then
		Cancel(unitID, frame)
		return
	end
	if s and sp.GetUnitRulesParam(unitID, "retreat") == 1 then
		Cancel(unitID, frame) -- Zero-K's retreat order has priority.
		return
	end
	local circles = DangerCircles(unitID, enemies)
	if not s then
		if frame < (pausedUntil[unitID] or 0) or not CanBeOrdered(unitID) then
			return
		end
		local x, _, z = sp.GetUnitPosition(unitID)
		local _, _, _, _, buildProgress = sp.GetUnitHealth(unitID)
		if x and (buildProgress or 1) >= 1 and Threatened(circles, x, z, 0) then
			StartEvasion(unitID, circles, frame)
		end
	elseif s.phase == "evading" then
		UpdateEvading(unitID, s, circles, frame)
	else
		UpdateReturning(unitID, s, circles, frame)
	end
end

--------------------------------------------------------------------------------
-- Units

local function Forget(unitID)
	builders[unitID] = nil
	overrides[unitID] = nil
	states[unitID] = nil
	pausedUntil[unitID] = nil
end

local function AddUnit(unitID, unitDefID, teamID)
	if active and teamID == myTeamID and IsConstructorDef(UnitDefs[unitDefID]) then
		builders[unitID] = unitDefID
	end
end

local function Reset()
	builders, overrides, states, pausedUntil, radarTracks = {}, {}, {}, {}, {}
	myTeamID = sp.GetMyTeamID()
	active = not (sp.GetSpectatingState() or sp.IsReplay())
	if not active then
		return
	end
	local units = sp.GetTeamUnits(myTeamID)
	for i = 1, #units do
		AddUnit(units[i], sp.GetUnitDefID(units[i]), myTeamID)
	end
end

function widget:Initialize()
	Reset()
end

function widget:PlayerChanged()
	local nowActive = not (sp.GetSpectatingState() or sp.IsReplay())
	if sp.GetMyTeamID() ~= myTeamID or nowActive ~= active then
		Reset()
	end
end

function widget:Shutdown()
	local frame = sp.GetGameFrame()
	for unitID in pairs(states) do
		Cancel(unitID, frame)
	end
end

function widget:UnitCreated(unitID, unitDefID, teamID)
	AddUnit(unitID, unitDefID, teamID)
end

function widget:UnitGiven(unitID, unitDefID, newTeam)
	Forget(unitID)
	AddUnit(unitID, unitDefID, newTeam)
end

function widget:UnitTaken(unitID)
	Forget(unitID)
end

function widget:UnitDestroyed(unitID)
	Forget(unitID)
	radarTracks[unitID] = nil
end

function widget:GameFrame(frame)
	if not active or frame % UPDATE_FRAMES ~= 0 then
		return
	end
	local enemies
	for unitID in pairs(builders) do
		if IsEnabled(unitID) or states[unitID] then
			enemies = enemies or CollectEnemies(frame)
			UpdateUnit(unitID, enemies, frame)
		end
	end
end

--------------------------------------------------------------------------------
-- Button and manual orders

function widget:CommandsChanged()
	if not active then
		return
	end
	local selected = sp.GetSelectedUnits()
	local any, allOn = false, true
	for i = 1, #selected do
		if builders[selected[i]] then
			any = true
			allOn = allOn and IsEnabled(selected[i])
		end
	end
	if not any then
		return
	end
	widgetHandler:AddLayoutCommand({
		id      = CMD_EVADE,
		type    = CMDTYPE.ICON,
		name    = allOn and "Evade enemies: on" or "Evade enemies: off",
		tooltip = "Evade enemies: " .. (allOn and "ON" or "OFF") .. "\nClick to switch the selected constructors.",
		action  = "evadeenemies",
		texture = allOn and ICON_ON or ICON_OFF,
		params  = {},
	})
end

function widget:CommandNotify(cmdID, cmdParams, cmdOptions)
	if not active then
		return false
	end
	local selected = sp.GetSelectedUnits()
	local frame = sp.GetGameFrame()

	if cmdID == CMD_EVADE then
		local allOn = true
		for i = 1, #selected do
			if builders[selected[i]] then
				allOn = allOn and IsEnabled(selected[i])
			end
		end
		for i = 1, #selected do
			local unitID = selected[i]
			if builders[unitID] then
				overrides[unitID] = not allOn
				pausedUntil[unitID] = nil
				if allOn then
					Cancel(unitID, frame)
				end
			end
		end
		sp.ForceLayoutUpdate()
		return true
	end

	-- A manual order wins at once. Queued (shift) orders are only appended and do
	-- not disturb an evasion.
	if (cmdID < 0 or queueCommands[cmdID]) and (cmdID == CMD.INSERT or not cmdOptions.shift) then
		for i = 1, #selected do
			if states[selected[i]] then
				Override(selected[i], frame)
			end
		end
	end
	return false
end
