--------------------------------------------------------------------------------
--  Constructor Rescue: mobile constructors step out of the way of armed
--  enemies and then carry on with their command queue.
--
--  The only order used to get away is an internal move in front of the queue,
--  so the queue carries on by itself. No wait order is ever given.
--
--  Licensed under the terms of the GNU GPL, v2 or later.
--------------------------------------------------------------------------------

function widget:GetInfo()
	return {
		name    = "Constructor Rescue",
		desc    = "Constructors step away from armed enemies and then carry on with their queue.",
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
-- Command IDs of the toggle button. One per state: the command menu only repaints a button when its ID changes.
local CMD_EVADE     = 39871 -- Shown while on.
local CMD_EVADE_OFF = 39872
local OLD_WAIT_MARK = 39871 -- Parameter of the wait orders of the previous version, which are removed.

local INTERNAL = CMD.OPT_INTERNAL

local UPDATE_FRAMES   = 10   -- Threat check about three times per second.
local SEARCH_BUDGET   = 2    -- Escape searches per frame, the other constructors follow in the next one.
local ORDER_GAP       = 30   -- Minimum frames between two orders to one unit.
local CONFIRM_FRAMES  = 90   -- Time an order may take to show up in the queue.
local CLEANUP_FRAMES  = 45   -- Time to catch own orders which were still in flight.
local SCAN_DEPTH      = 8    -- Queue entries searched for own commands.
local QUEUE_DEPTH     = 64   -- Queue entries searched for a safe order and for old wait orders.
local MAX_EVADES      = 3    -- Evasions during the same order before it is postponed or carried out anyway.
local MAX_DEFER       = 2    -- Times one order is postponed.
local MAX_PER_WINDOW  = 3    -- Evasion moves of one constructor within WINDOW_FRAMES, whatever their reason.
local WINDOW_FRAMES   = 1800
local REST_FRAMES     = 900  -- Shortest time without evasion once that limit has been hit.
local SWAP_FRAMES     = 900  -- Time the copy of an order brought forward may take to show up.
local FORGET_FRAMES   = 1800 -- Quiet time after which these counts start again.
local MAX_SPEED_PAD   = 300  -- Upper limit of the speed dependent reserve.
local MAX_RANGE       = 1500 -- Longer weapon ranges are treated as this.
local COMM_RANGE      = 300  -- Enemy commander whose weapons are unknown.
local RADAR_SPEED     = 20   -- Elmos per second above which a radar dot is moving.
local MAP_EDGE        = 48
local MOVE_TIMEOUT    = 600  -- An evasion move which takes longer is taken back, the queue carries on.
local BUTTON_SIZE     = 128  -- Pixels of the button picture.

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
	[39801] = true, [13924] = true,
}

local waitCommands = {
	[CMD.WAIT] = true, [CMD.TIMEWAIT] = true, [CMD.GATHERWAIT] = true,
	[CMD.SQUADWAIT] = true, [CMD.DEATHWAIT] = true,
}

-- Commands which are never finished (an attack on the ground neither, see NeverEnds). No order is ever moved
-- behind one of them. 13922, 13923 and 13924 are the area guard and orbit commands of Zero-K.
local endlessCommands = {
	[CMD.GUARD] = true, [CMD.PATROL] = true, [CMD.AREA_ATTACK] = true,
	[13922] = true, [13923] = true, [13924] = true,
}

-- Commands with a position: {x, y, z, ...} on the map or {unit or feature, ...}.
local targetCommands = {
	[CMD.MOVE] = true, [CMD.PATROL] = true, [CMD.FIGHT] = true, [CMD.ATTACK] = true, [CMD.GUARD] = true,
	[CMD.REPAIR] = true, [CMD.RECLAIM] = true, [CMD.RESTORE] = true, [CMD.RESURRECT] = true,
	[CMD.CAPTURE] = true, [CMD.LOAD_UNITS] = true, [CMD.UNLOAD_UNITS] = true, [CMD.UNLOAD_UNIT] = true,
	[CMD_RAW_MOVE] = true, [CMD_AREA_MEX] = true, [CMD_JUMP] = true,
}

--------------------------------------------------------------------------------
-- Options

options_path = "Settings/Unit Behaviour/Constructor Rescue"
options_order = {
	"defaultOn", "commandersOn", "reserve", "leadTime", "clearMargin",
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
local history = {}     -- unitID -> order key -> {evades, defers, committed, last}
local budgets = {}     -- unitID -> {frames of the latest evasion moves, restUntil}
local swaps = {}       -- unitID -> order which is being brought forward
local heldUntil = {}   -- unitID -> frame until which a reordered queue is left alone
local sweptAt = {}     -- unitID -> frame of the last removal of old wait orders
local radarTracks = {} -- enemy unitID -> {x, z, frame, moving, seen}
local buttonTextures   -- [true/false] -> picture of the button in this state, false if it cannot be drawn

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

-- Positions and tags of our own move orders in the queue.
local function ScanQueue(unitID, s)
	local found = {}
	for i = 1, math.min(sp.GetUnitCommandCount(unitID) or 0, SCAN_DEPTH) do
		local cmdID, opts, tag, x, _, z = sp.GetUnitCurrentCommand(unitID, i)
		if cmdID == CMD_RAW_MOVE and IsInternal(opts) and x and z then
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
	return found
end

local function RemoveTags(unitID, tags)
	if #tags > 0 then
		sp.GiveOrderToUnit(unitID, CMD.REMOVE, tags, 0)
	end
end

local function RemoveOwn(unitID, found)
	local tags = {}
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

-- Stunned (this includes being carried), transported and morphing units are not ordered around.
local function Blocked(unitID)
	return sp.GetUnitIsStunned(unitID) or sp.GetUnitTransporter(unitID)
		or sp.GetUnitRulesParam(unitID, "morphing") == 1
end

local function CanBeOrdered(unitID)
	return not Blocked(unitID) and sp.GetUnitRulesParam(unitID, "retreat") ~= 1
end

-- The previous version stopped constructors with marked wait orders. Whatever is left of them is removed.
local function RemoveOldWaits(unitID, frame)
	if frame - (sweptAt[unitID] or -ORDER_GAP) < ORDER_GAP or Blocked(unitID) then
		return
	end
	local tags = {}
	for i = 1, math.min(sp.GetUnitCommandCount(unitID) or 0, QUEUE_DEPTH) do
		local cmdID, opts, tag, p1 = sp.GetUnitCurrentCommand(unitID, i)
		if cmdID == CMD.WAIT and p1 == OLD_WAIT_MARK and IsInternal(opts) then
			tags[#tags + 1] = tag
		end
	end
	if #tags > 0 then
		sweptAt[unitID] = frame
		RemoveTags(unitID, tags)
	end
end

-- The orders of the player, without our own moves. Each entry holds the tags of the order and of the helper
-- commands the game has put in front of it: internal ones and the raw build move towards a build site.
local function ReadQueue(unitID, s)
	local orders, tags = {}, {}
	local own = {}
	if s then
		local found = ScanQueue(unitID, s)
		if found.moveTag then
			own[found.moveTag] = true
		end
		for i = 1, #(found.oldTags or {}) do
			own[found.oldTags[i]] = true
		end
	end
	local queue = sp.GetUnitCommands(unitID, QUEUE_DEPTH) or {}
	for i = 1, #queue do
		local c = queue[i]
		if not own[c.tag] then
			tags[#tags + 1] = c.tag
			if not IsInternal(c.options.coded) and c.id ~= CMD_RAW_BUILD then
				orders[#orders + 1] = {id = c.id, params = c.params, opts = c.options.coded, tags = tags}
				tags = {}
			end
		end
	end
	return orders
end

local function OrderKey(order)
	local parts = {order.id}
	for i = 1, #order.params do
		parts[#parts + 1] = math.floor(order.params[i] + 0.5)
	end
	return table.concat(parts, ",")
end

-- Position an order leads to, nothing if it has none.
local function OrderTarget(order)
	local p = order.params
	if order.id < 0 then
		if p[3] then
			return p[1], p[3]
		end
		return
	end
	if not targetCommands[order.id] then
		return
	end
	if #p == 1 or #p == 5 then
		-- A single unit or feature, possibly followed by the area it came from.
		local x, _, z
		if p[1] >= Game.maxUnits then
			x, _, z = sp.GetFeaturePosition(p[1] - Game.maxUnits)
		elseif sp.ValidUnitID(p[1]) then
			x, _, z = sp.GetUnitPosition(p[1])
		end
		return x, z
	end
	if p[3] then
		return p[1], p[3]
	end
end

local function TargetThreatened(unitID, order)
	local x, z = OrderTarget(order)
	return x and z and Threatened(OwnKey(unitID), x, z, 0) or false
end

--------------------------------------------------------------------------------
-- Threatened orders

local function Say(unitID, text)
	local ud = UnitDefs[builders[unitID]]
	sp.Echo("Constructor Rescue: " .. (ud and ud.humanName or "Constructor") .. " " .. text)
end

local function Entry(unitID, order, frame)
	local list = history[unitID]
	if not list then
		list = {}
		history[unitID] = list
	end
	local key = OrderKey(order)
	local h = list[key]
	if not h then
		h = {evades = 0, defers = 0, last = frame}
		list[key] = h
	elseif frame - h.last > FORGET_FRAMES then
		h.evades, h.committed = 0, nil
		h.defers = 0
	end
	return h
end

local function NeverEnds(order)
	return endlessCommands[order.id] or (order.id == CMD.ATTACK and #order.params >= 3)
end

-- True if the queue entry is a command with the same ID and parameters (map positions: x and z).
local function SameCommand(c, swap)
	local a, b = c.params, swap.params
	if c.id ~= swap.id or #a ~= #b then
		return false
	end
	for i = 1, #b do
		if not (i == 2 and #b >= 3) and math.abs(a[i] - b[i]) >= 16 then
			return false
		end
	end
	return true
end

-- Second step of postponing: the original of the order brought forward is removed, but only once its copy is in
-- the queue. If the player has replaced the queue in the meantime, the copy was never inserted and nothing is done.
local function UpdateSwap(unitID, frame)
	local swap = swaps[unitID]
	local queue = sp.GetUnitCommands(unitID, QUEUE_DEPTH + 8) or {}
	local copy, original, anchor = false, false, false
	for i = 1, #queue do
		local c = queue[i]
		if c.tag == swap.original then
			original = true
		elseif c.tag == swap.anchor then
			anchor = true
		elseif not original and not swap.known[c.tag] and SameCommand(c, swap) then
			copy = true
		end
	end
	if copy and original then
		RemoveTags(unitID, swap.stale)
		RemoveTags(unitID, swap.tags)
		swaps[unitID] = nil
		Say(unitID, "postponed a threatened order and continues with a safe one.")
	elseif not original or not anchor or frame > swap.untilFrame then
		swaps[unitID] = nil
	end
end

-- Brings the next safe order in front of the threatened one. Only orders in front of the first wait order and of
-- the first order which never ends qualify, so nothing ends up behind one of those. First step: a copy of the safe
-- order is inserted before the threatened one, addressed by its command tag. The game drops that insertion if the
-- command is gone, so an order of the player which is still on its way (Stop, a new order) is never undone.
-- False if there is no such order and after MAX_DEFER times.
local function Postpone(unitID, orders, h, frame)
	if swaps[unitID] then
		return true -- The previous one is still on its way.
	end
	if h.defers >= MAX_DEFER then
		return false
	end
	local safe
	for i = 1, #orders do
		local order = orders[i]
		if waitCommands[order.id] or NeverEnds(order) then
			break
		end
		if i > 1 and OrderTarget(order) and not TargetThreatened(unitID, order) then
			safe = order
			break
		end
	end
	if not safe then
		return false
	end
	local known = {}
	local queue = sp.GetUnitCommands(unitID, QUEUE_DEPTH + 8) or {}
	for i = 1, #queue do
		known[queue[i].tag] = true
	end
	local anchor = orders[1].tags[1] -- The copy goes before the helper commands of the threatened order.
	local stale = {} -- Those helpers; the game gives new ones when the order is carried out later.
	for i = 1, #orders[1].tags - 1 do
		stale[i] = orders[1].tags[i]
	end
	local params = {anchor, safe.id, safe.opts}
	for j = 1, #safe.params do
		params[#params + 1] = safe.params[j]
	end
	sp.GiveOrderToUnit(unitID, CMD.INSERT, params, 0) -- Without ALT the first parameter is a command tag.
	swaps[unitID] = {id = safe.id, params = safe.params, tags = safe.tags, original = safe.tags[#safe.tags],
		stale = stale, anchor = anchor, known = known, untilFrame = frame + SWAP_FRAMES}
	h.defers, h.evades = h.defers + 1, 0
	heldUntil[unitID] = frame + ORDER_GAP
	return true
end

--------------------------------------------------------------------------------
-- Behaviour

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
	RemoveOwn(unitID, ScanQueue(unitID, s))
	states[unitID] = {phase = "cleanup", targets = s.targets, untilFrame = frame + CLEANUP_FRAMES,
		inFlight = not s.confirmed}
end

local function Pause(unitID, frame)
	pausedUntil[unitID] = math.max(pausedUntil[unitID] or 0, frame + options.manualPause.value * 30)
end

local function Override(unitID, frame)
	Cancel(unitID, frame)
	Pause(unitID, frame)
end

local function Resting(unitID, frame)
	local b = budgets[unitID]
	return b and frame < b.restUntil
end

-- Counts one evasion move. At most MAX_PER_WINDOW are allowed within WINDOW_FRAMES, whatever the order or the
-- escape spot. The one which would exceed this starts a rest, during which the constructor just works.
local function TakeEvasion(unitID, frame)
	local b = budgets[unitID]
	if not b then
		b = {restUntil = 0}
		budgets[unitID] = b
	end
	if frame < b.restUntil then
		return false
	end
	while b[1] and frame - b[1] >= WINDOW_FRAMES do
		table.remove(b, 1)
	end
	if #b >= MAX_PER_WINDOW then
		b.restUntil = math.max(frame + REST_FRAMES, b[1] + WINDOW_FRAMES)
		Say(unitID, "has evaded " .. MAX_PER_WINDOW .. " times within a minute and keeps working for a while.")
		return false
	end
	b[#b + 1] = frame
	return true
end

local function StartEvasion(unitID, frame)
	local tx, ty, tz = FindDestination(unitID)
	if not tx or not TakeEvasion(unitID, frame) then
		return false
	end
	InsertMove(unitID, tx, ty, tz)
	states[unitID] = {phase = "evading", targets = {{tx, tz}}, startFrame = frame, orderFrame = frame,
		confirmed = false}
	return true
end

-- Ends a running evasion, the queue carries on.
local function EndEvasion(unitID, s, found, frame)
	RemoveOwn(unitID, found)
	states[unitID] = {phase = "cleanup", targets = s.targets, untilFrame = frame + UPDATE_FRAMES}
end

-- The constructor is out of reach (or has arrived): let the queue carry on, with a safe order if possible.
local function FinishEvasion(unitID, s, found, frame)
	local orders = ReadQueue(unitID, s)
	local first = orders[1]
	if first and TargetThreatened(unitID, first) then
		local h = Entry(unitID, first, frame)
		h.last = frame
		-- The queue is not reordered during the pause after a manual order.
		local paused = frame < (pausedUntil[unitID] or 0)
		if not h.committed and (paused or not Postpone(unitID, orders, h, frame)) and found.movePos then
			-- Nothing else to do: finish the way out first. A new threat counts as the next evasion.
			return
		end
	end
	EndEvasion(unitID, s, found, frame)
end

local function UpdateEvading(unitID, s, frame)
	local found = ScanQueue(unitID, s)

	if s.displaced then
		-- A transport has moved the unit: forget the escape spot.
		RemoveOwn(unitID, found)
		states[unitID] = nil
		return
	end

	if not s.confirmed then
		if found.movePos == 1 then
			s.confirmed = true
			RemoveTags(unitID, found.oldTags or {})
		elseif frame - s.orderFrame > CONFIRM_FRAMES then
			-- Something else got in the way, take back what is there.
			Override(unitID, frame)
		end
		return
	end

	if found.movePos and found.movePos ~= 1 then
		Override(unitID, frame) -- Someone else gave an order.
		return
	end

	if frame - s.startFrame > MOVE_TIMEOUT then
		-- The way out cannot be finished (a new escape spot does not restart this time): never keep the queue
		-- waiting for it.
		EndEvasion(unitID, s, found, frame)
		return
	end

	local ownKey = OwnKey(unitID)
	local x, _, z = sp.GetUnitPosition(unitID)

	if Threatened(ownKey, x, z, 0) then
		local first = ReadQueue(unitID, s)[1]
		if first then
			Entry(unitID, first, frame).last = frame
		end
		if frame - s.orderFrame < ORDER_GAP then
			return
		end
		local target = s.targets[#s.targets]
		if found.movePos and not Threatened(ownKey, target[1], target[2], 0) then
			return
		end
		local tx, ty, tz = FindDestination(unitID)
		if tx and (not found.movePos or math.abs(tx - target[1]) > 64 or math.abs(tz - target[2]) > 64) then
			if not TakeEvasion(unitID, frame) then
				EndEvasion(unitID, s, found, frame)
				return
			end
			InsertMove(unitID, tx, ty, tz)
			RemoveOwn(unitID, found)
			s.targets = {target, {tx, tz}}
			s.orderFrame = frame
			s.confirmed = false
		elseif not found.movePos then
			states[unitID] = nil
		end
		return
	end

	if not found.movePos or not Threatened(ownKey, x, z, options.clearMargin.value) then
		FinishEvasion(unitID, s, found, frame)
	end
end

local function UpdateWorking(unitID, frame)
	if frame < (pausedUntil[unitID] or 0) or frame < (heldUntil[unitID] or 0) or Resting(unitID, frame)
		or not CanBeOrdered(unitID) then
		return
	end
	local x, _, z = sp.GetUnitPosition(unitID)
	local _, _, _, _, buildProgress = sp.GetUnitHealth(unitID)
	if not x or (buildProgress or 1) < 1 or not Threatened(OwnKey(unitID), x, z, 0) then
		return
	end
	local orders = ReadQueue(unitID)
	local first = orders[1]
	if not first then
		StartEvasion(unitID, frame)
		return
	end
	local h = Entry(unitID, first, frame)
	h.last = frame
	if h.committed then
		return -- Carried out without evading.
	end
	if h.evades >= MAX_EVADES then
		if not Postpone(unitID, orders, h, frame) then
			h.committed = true
			Say(unitID, "has no safe order left and carries on with the threatened one.")
		end
	elseif StartEvasion(unitID, frame) then
		h.evades = h.evades + 1
	end
end

local function UpdateCleanup(unitID, s, frame)
	if s.inFlight then
		-- Orders sent before the cancellation may only appear now.
		RemoveOwn(unitID, ScanQueue(unitID, s))
	end
	if frame >= s.untilFrame then
		states[unitID] = nil
	end
end

local function UpdateUnit(unitID, frame)
	RemoveOldWaits(unitID, frame)
	if swaps[unitID] then
		if Blocked(unitID) then
			swaps[unitID].untilFrame = frame + SWAP_FRAMES
		else
			UpdateSwap(unitID, frame)
		end
	end
	local s = states[unitID]
	if s and Blocked(unitID) then
		-- Nothing is ordered now; the time limits start again afterwards.
		s.startFrame, s.orderFrame = frame, frame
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
	if not IsEnabled(unitID) or (s and s.drop) then
		Cancel(unitID, frame)
		return
	end
	if s and sp.GetUnitRulesParam(unitID, "retreat") == 1 then
		Cancel(unitID, frame) -- Zero-K's retreat order has priority.
		return
	end
	if s then
		UpdateEvading(unitID, s, frame)
	else
		UpdateWorking(unitID, frame)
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
	history[unitID] = nil
	budgets[unitID] = nil
	swaps[unitID] = nil
	heldUntil[unitID] = nil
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
	history, heldUntil, sweptAt, checkedAt = {}, {}, {}, {}
	budgets, swaps = {}, {}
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
	local frame = sp.GetGameFrame()
	for unitID in pairs(builders) do
		RemoveOldWaits(unitID, frame)
	end
end

-- Take back all open orders, also those of units which cannot be ordered right now.
local function CancelAll()
	local frame = sp.GetGameFrame()
	for unitID in pairs(states) do
		Cancel(unitID, frame, true)
	end
	-- Do not leave an order in the queue twice.
	for unitID in pairs(swaps) do
		UpdateSwap(unitID, frame)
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
	if buttonTextures then
		gl.DeleteTexture(buttonTextures[true])
		gl.DeleteTexture(buttonTextures[false])
		buttonTextures = nil
	end
end

--------------------------------------------------------------------------------
-- Button picture: the command menu shows only a picture for a command, so the label is drawn into it.

local function PaintButton(on)
	gl.Clear(GL.COLOR_BUFFER_BIT, 0, 0, 0, 0)
	gl.PushMatrix()
	gl.Translate(-1, -1, 0)
	gl.Scale(2 / BUTTON_SIZE, -2 / BUTTON_SIZE, 1) -- The origin is at the top, as the menu shows the picture.
	gl.Translate(0, -BUTTON_SIZE, 0)
	if on then
		gl.Color(0.05, 0.42, 0.12, 1)
	else
		gl.Color(0.22, 0.22, 0.22, 1)
	end
	gl.Rect(2, 2, BUTTON_SIZE - 2, BUTTON_SIZE - 2)
	gl.Color(1, 1, 1, 1)
	gl.Text("EVADE", BUTTON_SIZE / 2, 90, 34, "cvo")
	if on then
		gl.Color(0.45, 1, 0.45, 1)
	else
		gl.Color(1, 0.45, 0.35, 1)
	end
	gl.Text(on and "ON" or "OFF", BUTTON_SIZE / 2, 40, 50, "cvo")
	gl.Color(1, 1, 1, 1)
	gl.PopMatrix()
end

function widget:DrawGenesis()
	if buttonTextures ~= nil then
		return
	end
	buttonTextures = false
	if not (gl.CreateTexture and gl.RenderToTexture) then
		return
	end
	local textures = {}
	for _, on in ipairs({true, false}) do
		textures[on] = gl.CreateTexture(BUTTON_SIZE, BUTTON_SIZE,
			{fbo = true, min_filter = GL.LINEAR, mag_filter = GL.LINEAR})
		if not textures[on] then
			return -- The plain icons are used.
		end
		gl.RenderToTexture(textures[on], PaintButton, on)
	end
	buttonTextures = textures
	sp.ForceLayoutUpdate()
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
	history[newID] = history[oldID]
	budgets[newID] = budgets[oldID]
	local s = states[oldID]
	if s then
		-- The command tags are new, so the orders have to show up again.
		s.confirmed, s.startFrame, s.orderFrame = false, frame, frame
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
	if s and s.phase == "evading" then
		s.displaced = true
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
		id      = allOn and CMD_EVADE or CMD_EVADE_OFF,
		type    = CMDTYPE.ICON,
		name    = allOn and "Evade enemies: on" or "Evade enemies: off",
		tooltip = "Evade enemies: " .. (allOn and "ON" or "OFF") .. "\nClick to switch the selected constructors.",
		action  = "evadeenemies",
		texture = buttonTextures and buttonTextures[allOn] or (allOn and ICON_ON or ICON_OFF),
		params  = {},
	})
end

-- A manual order always wins: no evasion for a while, every further order extends this. Queued (shift) orders
-- are only appended and do not interrupt an evasion which is already running (except wait orders).
local function ManualOrder(unitID, cmdID, cmdParams, cmdOptions, frame)
	if not builders[unitID] or not (cmdID < 0 or queueCommands[cmdID]) then
		return
	end
	Pause(unitID, frame)
	history[unitID] = nil -- The player decides again.
	-- This cannot be postponed for a blocked unit: the player's order reaches it now.
	if cmdID == CMD.WAIT or cmdID == CMD.INSERT or not cmdOptions.shift then
		Cancel(unitID, frame, true)
	end
end

function widget:CommandNotify(cmdID, cmdParams, cmdOptions)
	if not active then
		return false
	end
	local selected = sp.GetSelectedUnits()
	local frame = sp.GetGameFrame()

	if cmdID == CMD_EVADE or cmdID == CMD_EVADE_OFF then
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
				history[unitID] = nil
				budgets[unitID] = nil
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
