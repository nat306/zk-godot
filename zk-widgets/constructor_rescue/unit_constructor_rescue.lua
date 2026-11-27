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
local WAIT_MARK     = CMD_EVADE -- Parameter which tells our wait orders from all others.

local INTERNAL = CMD.OPT_INTERNAL

local UPDATE_FRAMES   = 10   -- Threat check about three times per second.
local SEARCH_BUDGET   = 2    -- Escape searches per frame, the other constructors follow in the next one.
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
	[CMD.INSERT] = true, [CMD.REMOVE] = true,
	[CMD_RAW_MOVE] = true, [CMD_RAW_BUILD] = true, [CMD_AREA_MEX] = true, [CMD_JUMP] = true,
	-- Zero-K commands (LuaRules/Configs/customcmds.lua): area guard, orbit, area mex with terraform, transport,
	-- rearm, one-click weapon, beacons and terraform.
	[13922] = true, [13923] = true, [30101] = true, [31200] = true, [31202] = true, [31203] = true,
	[31204] = true, [33410] = true, [33411] = true, [35000] = true, [35170] = true, [35171] = true,
	[39734] = true, [39736] = true, [39737] = true, [39738] = true, [39739] = true, [39740] = true,
	[39801] = true,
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
local gameOver = false

local builders = {}   -- unitID -> unitDefID of own mobile constructors
local commanders = {} -- unitID -> true for the commanders among them
local overrides = {}  -- unitID -> true/false set with the button
local states = {}     -- unitID -> evasion state
local pausedUntil = {} -- unitID -> frame
local userWaitAt = {}  -- unitID -> frame of the last wait order of the player
local gameWaitAt = {}  -- unitID -> frame of the last wait order given by the game
local released = {}    -- unitID -> our wait order which was taken back recently
local sweptAt = {}     -- unitID -> frame of the last removal of a stray wait order
local radarTracks = {} -- enemy unitID -> {x, z, frame, moving, seen}

-- Round robin over the constructors, spread over the frames between two looks at the enemies.
local roster, rosterPos = {}, {} -- index -> unitID and back
local cursor = 0
local checkedAt = {}  -- unitID -> frame
local searches = 0    -- Escape searches in the current frame.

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
	if not builders[unitID] then
		return false
	end
	if commanders[unitID] then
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

-- Reach of an enemy type against one of our constructor types, false if harmless. "ownKey" is the unit
-- definition of the constructor times two, plus one while it is in the water.
local function ComputeRange(info, ownKey)
	local ed = UnitDefs[info.defID]
	local inWater = ownKey % 2 == 1
	local own = UnitDefs[(ownKey - ownKey % 2) / 2]

	if info.comm then
		local range
		for slot = 1, 2 do
			local weapon = info[-slot] and ed.weapons[info[-slot]]
			local wd = weapon and WeaponDefs[weapon.weaponDef]
			if wd and WeaponCanHit(weapon, wd, own, inWater) then
				range = math.max(range or 0, wd.range)
			end
		end
		return range or COMM_RANGE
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
	return range or false
end

--------------------------------------------------------------------------------
-- Enemies

local defData = {}   -- enemy unitDefID -> {comm, static, speed}
local rangeInfo = {} -- enemy type (and commander weapons) -> {defID, comm, [ownKey] = reach}

-- Snapshot of the enemies, the tables are reused.
local enemies, enemyCount = {}, 0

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

local function DefData(unitDefID)
	local data = defData[unitDefID]
	if not data then
		local ud = UnitDefs[unitDefID]
		data = {comm = ud.customParams.dynamic_comm and true or false,
			static = (ud.isImmobile or (ud.speed or 0) <= 0) and true or false, speed = ud.speed or 0}
		defData[unitDefID] = data
	end
	return data
end

local function RangeInfo(unitID, unitDefID, comm)
	local key, w1, w2 = unitDefID, nil, nil
	if comm then
		w1 = sp.GetUnitRulesParam(unitID, "comm_weapon_num_1")
		w2 = sp.GetUnitRulesParam(unitID, "comm_weapon_num_2")
		key = unitDefID + 100000 * ((w1 or 0) + 1000 * (w2 or 0))
	end
	local info = rangeInfo[key]
	if not info then
		info = {defID = unitDefID, comm = comm, [-1] = w1, [-2] = w2}
		rangeInfo[key] = info
	end
	return info
end

local function CollectEnemies(frame)
	local reserve, leadTime = options.reserve.value, options.leadTime.value
	local evadeStatic, radarContacts = options.evadeStatic.value, options.radarContacts.value
	local radarRange = options.radarRange.value
	local count = 0
	local units = sp.GetAllUnits()
	for i = 1, #units do
		local unitID = units[i]
		if not sp.IsUnitAllied(unitID) and not sp.GetUnitNeutral(unitID) then
			local x, _, z = sp.GetUnitPosition(unitID)
			if x then
				local unitDefID = sp.GetUnitDefID(unitID)
				local info, extra, trigger
				if unitDefID then
					local _, _, _, _, buildProgress = sp.GetUnitHealth(unitID)
					if (buildProgress or 1) >= 1 then
						local data = DefData(unitDefID)
						info = RangeInfo(unitID, unitDefID, data.comm)
						extra = reserve
						if not data.static then
							extra = extra + math.min(data.speed * leadTime, MAX_SPEED_PAD)
						end
						trigger = (not data.static) or evadeStatic
					end
				elseif radarContacts then
					trigger = RadarDotMoving(unitID, x, z, frame)
					extra = trigger and radarRange or radarRange / 2
				end
				if extra then
					count = count + 1
					local e = enemies[count]
					if not e then
						e = {}
						enemies[count] = e
					end
					e.x, e.z, e.info, e.extra, e.trigger = x, z, info, extra, trigger
				end
			end
		end
	end
	enemyCount = count
end

-- Radius of the danger circle around an enemy for one constructor, nil if it is harmless.
local function Radius(e, ownKey)
	local info = e.info
	if not info then
		return e.extra -- radar dot
	end
	local range = info[ownKey]
	if range == nil then
		range = ComputeRange(info, ownKey)
		info[ownKey] = range
	end
	return range and range + e.extra
end

local function OwnKey(unitID)
	local _, y = sp.GetUnitPosition(unitID)
	return builders[unitID] * 2 + (((y or 0) < -5) and 1 or 0)
end

-- True if a circle which starts and prolongs an evasion covers the spot.
local function Threatened(ownKey, x, z, margin)
	for i = 1, enemyCount do
		local e = enemies[i]
		if e.trigger then
			local r = Radius(e, ownKey)
			if r then
				local dx, dz = x - e.x, z - e.z
				r = r + margin
				if dx*dx + dz*dz <= r*r then
					return true
				end
			end
		end
	end
	return false
end

--------------------------------------------------------------------------------
-- Escape destination

local ANGLES = {0, 30, -30, 60, -60, 90, -90, 120, -120, 150, -150, 180}
local DISTANCE_FACTORS = {1, 1.5, 2.2}

-- The circles near enough to matter for one search.
local nearX, nearZ, nearR, nearCount = {}, {}, {}, 0

-- Distance to the border of the nearest circle (negative: inside), at most "cap". Stops as soon as the
-- result is known to be "stop" or less.
local function Slack(x, z, cap, stop)
	local best = cap
	for i = 1, nearCount do
		local dx, dz = x - nearX[i], z - nearZ[i]
		local limit = nearR[i] + best
		if limit > 0 then
			local d2 = dx*dx + dz*dz
			if d2 < limit*limit then
				best = math.sqrt(d2) - nearR[i]
				if best <= stop then
					return best
				end
			end
		end
	end
	return best
end

-- True if the spot is deeper in some circle than "floor" (a negative distance to its border) allows.
local function Deeper(x, z, floor)
	for i = 1, nearCount do
		local limit = nearR[i] + floor
		if limit > 0 then
			local dx, dz = x - nearX[i], z - nearZ[i]
			if dx*dx + dz*dz < limit*limit then
				return true
			end
		end
	end
	return false
end

local function FindDestination(unitID)
	searches = searches + 1
	local ownDefID = builders[unitID]
	local ownKey = OwnKey(unitID)
	local x, _, z = sp.GetUnitPosition(unitID)
	local margin = options.clearMargin.value

	local awayX, awayZ, need = 0, 0, 0
	for i = 1, enemyCount do
		local e = enemies[i]
		local r = Radius(e, ownKey)
		if r then
			local dx, dz = x - e.x, z - e.z
			local reach = r + margin + 100
			local d2 = dx*dx + dz*dz
			if d2 < reach*reach then
				local d = math.max(1, math.sqrt(d2))
				awayX = awayX + dx / d * (reach - d)
				awayZ = awayZ + dz / d * (reach - d)
				if e.trigger then
					need = math.max(need, r + margin - d)
				end
			end
		end
	end
	need = math.max(need + 80, 160)

	-- Circles further away than this keep at least "margin" to every candidate.
	local travel = need * DISTANCE_FACTORS[#DISTANCE_FACTORS] + margin
	nearCount = 0
	for i = 1, enemyCount do
		local e = enemies[i]
		local r = Radius(e, ownKey)
		if r then
			local dx, dz = x - e.x, z - e.z
			local reach = r + travel
			if dx*dx + dz*dz <= reach*reach then
				nearCount = nearCount + 1
				nearX[nearCount], nearZ[nearCount], nearR[nearCount] = e.x, e.z, r
			end
		end
	end

	local baseAngle = math.atan2(awayZ, awayX)
	local slackNow = Slack(x, z, margin, -math.huge)
	local floor = math.min(slackNow, 0) - 24 -- The way out must not lead deeper in.
	local canFly = UnitDefs[ownDefID].canFly

	local bestX, bestY, bestZ
	local bestSlack = slackNow + 32 -- A worse spot has to be at least this much better than the current one.
	for f = 1, #DISTANCE_FACTORS do
		for a = 1, #ANGLES do
			local angle = baseAngle + math.rad(ANGLES[a])
			local length = need * DISTANCE_FACTORS[f]
			local tx = math.max(MAP_EDGE, math.min(Game.mapSizeX - MAP_EDGE, x + math.cos(angle) * length))
			local tz = math.max(MAP_EDGE, math.min(Game.mapSizeZ - MAP_EDGE, z + math.sin(angle) * length))
			local ty = sp.GetGroundHeight(tx, tz)
			if canFly or sp.TestMoveOrder(ownDefID, tx, ty, tz) then
				local clearWay = true
				for step = 1, 4 do
					local t = step / 4
					if Deeper(x + (tx - x) * t, z + (tz - z) * t, floor) then
						clearWay = false
						break
					end
				end
				if clearWay then
					local slack = Slack(tx, tz, margin, bestSlack)
					if slack >= margin * 0.5 then
						return tx, ty, tz
					end
					if slack > bestSlack then
						bestX, bestY, bestZ, bestSlack = tx, ty, tz, slack
					end
				end
			end
		end
	end
	return bestX, bestY, bestZ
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
			if cmdID == CMD.WAIT and x == WAIT_MARK and not found.waitTag then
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

local function InsertWait(unitID, position)
	sp.GiveOrderToUnit(unitID, CMD.INSERT, {position, CMD.WAIT, INTERNAL, WAIT_MARK}, CMD.OPT_ALT)
end

-- Stunned (this includes being carried), transported and morphing units are not ordered around.
local function Blocked(unitID)
	return sp.GetUnitIsStunned(unitID) or sp.GetUnitTransporter(unitID)
		or sp.GetUnitRulesParam(unitID, "morphing") == 1
end

-- Tag of a normal wait order at a queue position.
local function NormalWait(unitID, position)
	local cmdID, opts, tag = sp.GetUnitCurrentCommand(unitID, position)
	if cmdID == CMD.WAIT and not IsInternal(opts) then
		return tag
	end
end

-- The game switches the wait state twice to restart a unit (after a collision or a jump, for example). If our
-- wait order is in front, this replaces it with a normal wait which nobody would ever remove.
local function RemoveReleasedOrphan(unitID, frame)
	local r = released[unitID]
	if not r then
		return
	end
	if frame > r.frame + CLEANUP_FRAMES then
		released[unitID] = nil
		return
	end
	if Blocked(unitID) then
		return
	end
	if (gameWaitAt[unitID] or -1) < r.frame or (userWaitAt[unitID] or -1) >= r.since then
		return
	end
	local tag = NormalWait(unitID, 1)
	if tag then
		sp.GiveOrderToUnit(unitID, CMD.REMOVE, {tag}, 0)
		released[unitID] = nil
	end
end

local function Release(unitID, s, frame)
	if not s.userWait then
		released[unitID] = {frame = frame, since = s.since}
	end
end

-- Take back everything we ordered, including orders which are still in flight. A blocked unit keeps them until
-- it can be ordered again, unless "force" is set (manual order, end of the game or of the widget).
local function Cancel(unitID, frame, force)
	local s = states[unitID]
	if not s or s.phase == "cleanup" then
		return
	end
	if not force and Blocked(unitID) then
		s.drop = true
		return
	end
	local hasWait = s.phase == "evading"
	local found = ScanQueue(unitID, s)
	RemoveOwn(unitID, found, hasWait)
	if hasWait then
		Release(unitID, s, frame)
		if not found.waitTag and s.gameWait and not s.userWait and (userWaitAt[unitID] or -1) < s.since then
			local tag = NormalWait(unitID, found.movePos and found.movePos + 1 or 1)
			if tag then
				sp.GiveOrderToUnit(unitID, CMD.REMOVE, {tag}, 0)
			end
		end
	end
	states[unitID] = {phase = "cleanup", targets = s.targets, hadWait = hasWait,
		untilFrame = frame + CLEANUP_FRAMES, inFlight = not s.confirmed}
end

local function Pause(unitID, frame)
	pausedUntil[unitID] = math.max(pausedUntil[unitID] or 0, frame + options.manualPause.value * 30)
end

local function Override(unitID, frame)
	Cancel(unitID, frame)
	Pause(unitID, frame)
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
	return not Blocked(unitID) and sp.GetUnitRulesParam(unitID, "retreat") ~= 1
end

-- A wait order of the player in front of the queue: {next = tag of the command behind it, 0 if there is none}.
local function UserWait(unitID)
	for i = 1, sp.GetUnitCommandCount(unitID) or 0 do
		local cmdID, opts = sp.GetUnitCurrentCommand(unitID, i)
		if not IsInternal(opts) then
			if cmdID ~= CMD.WAIT then
				return
			end
			local _, _, tag = sp.GetUnitCurrentCommand(unitID, i + 1)
			return {next = tag or 0}
		end
	end
end

--------------------------------------------------------------------------------
-- Behaviour

local function StartEvasion(unitID, frame, previous)
	local tx, ty, tz = FindDestination(unitID)
	if not tx then
		return false
	end
	local x, _, z = sp.GetUnitPosition(unitID)
	local idle = (previous and previous.idle) or (not previous and IsIdle(unitID))
	local userWait = UserWait(unitID)
	InsertMove(unitID, tx, ty, tz)
	InsertWait(unitID, 1)
	states[unitID] = {
		phase = "evading",
		targets = {{tx, tz}},
		originX = previous and previous.originX or x,
		originZ = previous and previous.originZ or z,
		idle = idle,
		userWait = userWait,
		since = frame,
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
	Release(unitID, s, frame)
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
		since = frame,
		orderFrame = frame,
		confirmed = false,
	}
end

-- Our wait order is gone and the player has not touched the wait state: repair what the game did to it.
local function RepairWait(unitID, s, found, frame)
	if found.waitTag then
		s.seen = true
		return false
	end
	if not (s.seen or s.gameWait) or (userWaitAt[unitID] or -1) >= s.since then
		return false
	end
	local position = found.movePos and found.movePos + 1 or 1
	local tag = NormalWait(unitID, position)
	local index = position - 1 -- CMD.INSERT counts from zero.
	if s.userWait then
		-- The player's own wait stays. If the double switch took it away together with ours, put it back.
		local _, _, behind = sp.GetUnitCurrentCommand(unitID, position)
		if tag or (behind or 0) ~= s.userWait.next then
			return false
		end
		sp.GiveOrderToUnit(unitID, CMD.INSERT, {index, CMD.WAIT, 0}, CMD.OPT_ALT)
	elseif tag then
		sp.GiveOrderToUnit(unitID, CMD.REMOVE, {tag}, 0)
	else
		return false
	end
	InsertWait(unitID, index)
	s.seen, s.gameWait, s.confirmed, s.safeSince = false, nil, false, nil
	s.orderFrame = frame
	return true
end

local function UpdateEvading(unitID, s, frame)
	local found = ScanQueue(unitID, s)

	if s.displaced then
		-- A transport has moved the unit: forget the escape spot and the place it left.
		if found.moveTag then
			RemoveTags(unitID, {found.moveTag})
		end
		RemoveTags(unitID, found.oldTags or {})
		local x, _, z = sp.GetUnitPosition(unitID)
		s.originX, s.originZ, s.idle = x, z, false
		s.displaced, s.safeSince = nil, nil
		s.orderFrame, s.confirmed = frame, false
		return
	end

	if RepairWait(unitID, s, found, frame) then
		return
	end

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

	local ownKey = OwnKey(unitID)
	local x, _, z = sp.GetUnitPosition(unitID)
	local margin = options.clearMargin.value
	local threatened = Threatened(ownKey, x, z, 0)

	if threatened and frame - s.orderFrame >= ORDER_GAP then
		local target = s.targets[#s.targets]
		if (not found.movePos) or Threatened(ownKey, target[1], target[2], 0) then
			local tx, ty, tz = FindDestination(unitID)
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
	local unsafe = Threatened(ownKey, x, z, margin)
		or Threatened(ownKey, s.originX, s.originZ, margin)
		or (goalX and goalZ and Threatened(ownKey, goalX, goalZ, margin))
	if unsafe then
		s.safeSince = nil
		return
	end
	s.safeSince = s.safeSince or frame
	if frame - s.safeSince >= options.waitTime.value * 30 then
		Resume(unitID, s, found, frame)
	end
end

local function UpdateReturning(unitID, s, frame)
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
	if Threatened(OwnKey(unitID), x, z, 0) and frame - s.orderFrame >= ORDER_GAP
			and frame >= (pausedUntil[unitID] or 0) and CanBeOrdered(unitID) then
		if StartEvasion(unitID, frame, s) then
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

-- A wait order of ours which belongs to no evasion (late arrival under high network delay, a unit received with
-- it, a reloaded interface) is removed.
local function Sweep(unitID, frame)
	if frame - (sweptAt[unitID] or -ORDER_GAP) < ORDER_GAP then
		return
	end
	for i = 1, math.min(sp.GetUnitCommandCount(unitID) or 0, SCAN_DEPTH) do
		local cmdID, opts, tag, p1 = sp.GetUnitCurrentCommand(unitID, i)
		if cmdID == CMD.WAIT and p1 == WAIT_MARK and IsInternal(opts) then
			if not Blocked(unitID) then
				sp.GiveOrderToUnit(unitID, CMD.REMOVE, {tag}, 0)
				sweptAt[unitID] = frame
			end
			return
		end
	end
end

local function UpdateUnit(unitID, frame)
	RemoveReleasedOrphan(unitID, frame)
	local s = states[unitID]
	if s and Blocked(unitID) then
		-- Nothing is ordered now; the time limits start again afterwards.
		s.orderFrame, s.safeSince = frame, nil
		if sp.GetUnitTransporter(unitID) then
			widget:UnitLoaded(unitID)
		end
		if s.phase == "cleanup" then
			s.untilFrame = frame + CLEANUP_FRAMES
		end
		return
	end
	if s and s.phase == "cleanup" then
		UpdateCleanup(unitID, s, frame)
		return
	end
	if not s then
		Sweep(unitID, frame)
	end
	if not IsEnabled(unitID) or (s and s.drop) then
		Cancel(unitID, frame)
		return
	end
	if s and sp.GetUnitRulesParam(unitID, "retreat") == 1 then
		Cancel(unitID, frame) -- Zero-K's retreat order has priority.
		return
	end
	if not s then
		if frame < (pausedUntil[unitID] or 0) or not CanBeOrdered(unitID) then
			return
		end
		local x, _, z = sp.GetUnitPosition(unitID)
		local _, _, _, _, buildProgress = sp.GetUnitHealth(unitID)
		if x and (buildProgress or 1) >= 1 and Threatened(OwnKey(unitID), x, z, 0) then
			StartEvasion(unitID, frame)
		end
	elseif s.phase == "evading" then
		UpdateEvading(unitID, s, frame)
	else
		UpdateReturning(unitID, s, frame)
	end
end

--------------------------------------------------------------------------------
-- Units

local function Forget(unitID)
	local index = rosterPos[unitID]
	if index then
		local last = roster[#roster]
		roster[index], rosterPos[last] = last, index
		roster[#roster], rosterPos[unitID] = nil, nil
	end
	builders[unitID] = nil
	commanders[unitID] = nil
	overrides[unitID] = nil
	states[unitID] = nil
	pausedUntil[unitID] = nil
	userWaitAt[unitID] = nil
	gameWaitAt[unitID] = nil
	released[unitID] = nil
	sweptAt[unitID] = nil
	checkedAt[unitID] = nil
end

local function AddUnit(unitID, unitDefID, teamID)
	if active and teamID == myTeamID and not builders[unitID] and IsConstructorDef(UnitDefs[unitDefID]) then
		builders[unitID] = unitDefID
		commanders[unitID] = IsCommanderDef(UnitDefs[unitDefID]) or nil
		roster[#roster + 1] = unitID
		rosterPos[unitID] = #roster
	end
end

local function MayAct()
	return not (gameOver or sp.IsGameOver() or sp.GetSpectatingState() or sp.IsReplay())
end

local function Reset()
	builders, commanders, overrides, states, pausedUntil, radarTracks = {}, {}, {}, {}, {}, {}
	userWaitAt, gameWaitAt, released, sweptAt, checkedAt = {}, {}, {}, {}, {}
	roster, rosterPos, cursor, enemyCount = {}, {}, 0, 0
	myTeamID = sp.GetMyTeamID()
	active = MayAct()
	if not active then
		return
	end
	local units = sp.GetTeamUnits(myTeamID)
	for i = 1, #units do
		AddUnit(units[i], sp.GetUnitDefID(units[i]), myTeamID)
	end
end

-- Take back all open orders, also those of units which cannot be ordered right now.
local function CancelAll()
	local frame = sp.GetGameFrame()
	for unitID in pairs(states) do
		Cancel(unitID, frame, true)
	end
end

function widget:Initialize()
	Reset()
end

function widget:PlayerChanged()
	if sp.GetMyTeamID() ~= myTeamID or MayAct() ~= active then
		Reset()
	end
end

function widget:GameOver()
	if active then
		CancelAll()
	end
	gameOver = true
	Reset()
end

function widget:Shutdown()
	if active then
		CancelAll()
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

-- A morph replaces the unit; Zero-K copies the queue, including our orders, to the new one afterwards.
local function Inherit(oldID, newID)
	local frame = sp.GetGameFrame()
	overrides[newID] = overrides[oldID]
	pausedUntil[newID] = pausedUntil[oldID]
	userWaitAt[newID] = userWaitAt[oldID]
	local s = states[oldID]
	if s then
		-- The command tags are new, so the orders have to show up again.
		s.confirmed, s.seen, s.orderFrame = false, false, frame
		if s.userWait then
			s.userWait = nil -- Its command tag is gone as well.
			s.seen, s.gameWait = false, nil
			s.since = -math.huge -- Any wait of the player counts as newer: never touch a normal wait of this unit.
		end
		if s.phase == "cleanup" then
			s.inFlight, s.untilFrame = true, frame + CLEANUP_FRAMES
		end
		states[newID] = s
	end
end

function widget:UnitDestroyed(unitID)
	if builders[unitID] then
		local newID = sp.GetUnitRulesParam(unitID, "wasMorphedTo")
		if newID and builders[newID] then
			Inherit(unitID, newID)
		end
	end
	Forget(unitID)
	radarTracks[unitID] = nil
end

function widget:UnitLoaded(unitID)
	local s = states[unitID]
	if not s then
		return
	end
	if s.phase == "evading" then
		s.displaced = true
	elseif s.phase == "returning" then
		s.drop = true -- Do not walk back to where it was picked up.
	end
end

-- Wait orders given by the game itself (not by a player or a widget).
function widget:UnitCommand(unitID, unitDefID, teamID, cmdID, cmdParams, cmdOpts, cmdTag, playerID, fromSynced)
	if cmdID == CMD.WAIT and fromSynced and builders[unitID] then
		gameWaitAt[unitID] = sp.GetGameFrame()
		if states[unitID] then
			states[unitID].gameWait = true
		end
	end
end

function widget:GameFrame(frame)
	if not active then
		return
	end
	local total = #roster
	if total == 0 then
		return
	end
	if frame % UPDATE_FRAMES == 0 then
		CollectEnemies(frame) -- The constructors follow in the next frames.
		return
	end
	local quota = math.ceil(total / (UPDATE_FRAMES - 1))
	searches = 0
	for _ = 1, total do
		if quota <= 0 or searches >= SEARCH_BUDGET then
			break
		end
		cursor = cursor % total + 1
		local unitID = roster[cursor]
		if frame - (checkedAt[unitID] or -UPDATE_FRAMES) >= UPDATE_FRAMES then
			checkedAt[unitID] = frame
			quota = quota - 1
			UpdateUnit(unitID, frame)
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

-- A manual order always wins: no evasion for a while, every further order extends this. Queued (shift) orders
-- are only appended and do not interrupt an evasion which is already running (except wait orders).
local function ManualOrder(unitID, cmdID, cmdParams, cmdOptions, frame)
	if not builders[unitID] or not (cmdID < 0 or queueCommands[cmdID]) then
		return
	end
	local waitOrder = cmdID == CMD.WAIT or (cmdID == CMD.INSERT and cmdParams[2] == CMD.WAIT)
	if waitOrder then
		userWaitAt[unitID] = frame
	end
	Pause(unitID, frame)
	-- A wait order would switch off ours, so ours is taken back first. This cannot be postponed for a blocked
	-- unit: the player's order reaches it now.
	if waitOrder or cmdID == CMD.INSERT or not cmdOptions.shift then
		Cancel(unitID, frame, true)
	end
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

	for i = 1, #selected do
		ManualOrder(selected[i], cmdID, cmdParams, cmdOptions, frame)
	end
	return false
end

-- Orders which other widgets give to single units for the player, for example formation moves.
function widget:UnitCommandNotify(unitID, cmdID, cmdParams, cmdOptions)
	if active then
		ManualOrder(unitID, cmdID, cmdParams, cmdOptions, sp.GetGameFrame())
	end
	return false
end
