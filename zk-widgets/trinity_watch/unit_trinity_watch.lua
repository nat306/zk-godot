--------------------------------------------------------------------------------
--  Trinity Watch: warns when the silo of a visible enemy Trinity opens, which
--  happens when a missile is ready, before it is launched.
--
--  Licensed under the terms of the GNU GPL, v2 or later.
--------------------------------------------------------------------------------

function widget:GetInfo()
	return {
		name    = "Trinity Watch",
		desc    = "Warns when the silo of an enemy Trinity in your line of sight opens.",
		author  = "zk-godot project",
		date    = "2026",
		license = "GNU GPL, v2 or later",
		layer   = 0,
		enabled = true,
	}
end

local sp = Spring

local TARGET = "staticnuke"
local MARKER_TEXT = "trinity opening"
local SOUND = "sounds/reply/alarm.wav"

local CHECK_FRAMES  = 5    -- Frames between two looks at the silos.
local MOVING        = 0.5  -- Growth between two looks which counts as opening (elmos).
local STARTED       = 2    -- Doors and tower have to be this far from closed (elmos).
local CLOSED        = 1    -- Below this the silo is closed again and a new opening is announced.
local DOOR_OPEN     = 20   -- The script moves each door by 22 ...
local TOWER_OPEN    = 55   -- ... and raises the tower by 62.
local FORGET_FRAMES = 900  -- A silo out of sight for longer than this is announced again.

local targetDefID
local silos = {} -- enemy silo id -> {frame, openness, warned, pieces}
local myAllyTeam, active, enemyTeams

--------------------------------------------------------------------------------
-- Pose of a silo. Only called for units in the line of sight.

-- Position of a piece relative to the base in the model, without any animation. The model offsets have the
-- opposite x sign of the positions returned by GetUnitPiecePosition.
local function RestOffset(unitID, map, name)
	local x, y, z = 0, 0, 0
	local base = map.base
	local index = map[name]
	for _ = 1, 16 do
		if index == base then
			return -x, y, z
		end
		local info = sp.GetUnitPieceInfo(unitID, index)
		if not info then
			return
		end
		x, y, z = x + info.offset[1], y + info.offset[2], z + info.offset[3]
		index = map[info.parent]
		if not index then
			return
		end
	end
end

local function FindPieces(unitID)
	local map = sp.GetUnitPieceMap(unitID)
	if not (map and map.base and map.doorl and map.doorr and map.tower) then
		return
	end
	local pieces = {base = map.base}
	for _, name in ipairs({"doorl", "doorr", "tower"}) do
		local x, y, z = RestOffset(unitID, map, name)
		if not x then
			return
		end
		pieces[name] = {index = map[name], x = x, y = y, z = z}
	end
	return pieces
end

-- Current movement of a piece away from its place in the model, relative to the base.
local function Shift(unitID, base, piece)
	local bx, by, bz = sp.GetUnitPiecePosition(unitID, base)
	local x, y, z = sp.GetUnitPiecePosition(unitID, piece.index)
	if not (bx and x) then
		return
	end
	return x - bx - piece.x, y - by - piece.y, z - bz - piece.z
end

-- Returns the distance of the doors from closed and the height of the tower above closed.
local function Pose(unitID, pieces)
	local lx = Shift(unitID, pieces.base, pieces.doorl)
	local rx = Shift(unitID, pieces.base, pieces.doorr)
	local _, ty = Shift(unitID, pieces.base, pieces.tower)
	if not (lx and rx and ty) then
		return
	end
	return (math.abs(lx) + math.abs(rx)) / 2, ty
end

--------------------------------------------------------------------------------

local function Warn(unitID, isOpen)
	local x, y, z = sp.GetUnitPosition(unitID)
	if not x then
		return
	end
	sp.Echo(string.format("Trinity Watch: an enemy Trinity %s! (map %d, %d)",
		isOpen and "is open" or "is opening", x, z))
	sp.PlaySoundFile(SOUND, 1.0, "ui")
	-- The last argument keeps the mark local: it is not sent to any other player.
	sp.MarkerAddPoint(x, y, z, MARKER_TEXT, true)
end

local function Look(unitID, frame)
	-- Radar contacts and remembered buildings are never examined.
	if not sp.IsUnitInLos(unitID, myAllyTeam) or sp.GetUnitIsBeingBuilt(unitID) ~= false then
		return
	end
	local silo = silos[unitID]
	if silo and frame - silo.frame > FORGET_FRAMES then
		silo = nil
	end
	if not silo then
		local pieces = FindPieces(unitID)
		if not pieces then
			return
		end
		silo = {pieces = pieces, frame = frame, warned = false}
		silos[unitID] = silo
	end
	local door, tower = Pose(unitID, silo.pieces)
	if not door then
		return
	end
	local openness = door + math.max(tower, 0)
	-- Two looks directly after each other are needed to tell opening from closing.
	local before = (frame - silo.frame == CHECK_FRAMES) and silo.openness or nil
	silo.frame, silo.openness = frame, openness
	if openness < CLOSED then
		silo.warned = false
		return
	end
	if silo.warned or not before or openness < STARTED then
		return
	end
	local growth = openness - before
	local isOpen = door >= DOOR_OPEN and tower >= TOWER_OPEN and growth > -MOVING
	if isOpen or growth > MOVING then
		silo.warned = true
		Warn(unitID, isOpen)
	end
end

--------------------------------------------------------------------------------
-- Call-ins

local function Reset()
	myAllyTeam = sp.GetMyAllyTeamID()
	-- Spectators (also in replays) can see everything. The widget is meant for players only.
	active = not sp.GetSpectatingState()
	silos, enemyTeams = {}, {}
	local gaia = sp.GetGaiaTeamID()
	for _, teamID in ipairs(sp.GetTeamList()) do
		local allyTeam = select(6, sp.GetTeamInfo(teamID, false))
		if teamID ~= gaia and allyTeam ~= myAllyTeam then
			enemyTeams[#enemyTeams + 1] = teamID
		end
	end
end

function widget:Initialize()
	targetDefID = UnitDefNames[TARGET] and UnitDefNames[TARGET].id
	if not targetDefID then
		widgetHandler:RemoveWidget(widget)
		return
	end
	Reset()
end

function widget:PlayerChanged()
	if sp.GetMyAllyTeamID() ~= myAllyTeam or (not sp.GetSpectatingState()) ~= active then
		Reset()
	end
end

function widget:GameFrame(frame)
	if not active or frame % CHECK_FRAMES ~= 0 then
		return
	end
	for i = 1, #enemyTeams do
		local units = sp.GetTeamUnitsByDefs(enemyTeams[i], targetDefID)
		if units then
			for j = 1, #units do
				Look(units[j], frame)
			end
		end
	end
end

function widget:UnitDestroyed(unitID)
	silos[unitID] = nil
end

function widget:UnitGiven(unitID)
	silos[unitID] = nil
end

function widget:GameOver()
	active = false
end
