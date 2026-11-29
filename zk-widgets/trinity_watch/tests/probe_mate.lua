-- Test only (tests/run.py --net): the team mate. Reports every map drawing it receives from the other player.
function widget:GetInfo()
	return { name = "Trinity Watch Mate Probe", desc = "Test only", layer = -1000, enabled = true }
end

local lines, points, done = 0, 0, false

function widget:MapDrawCmd(playerID, cmdType, x, y, z, a)
	if playerID == Spring.GetMyPlayerID() then return end
	Spring.Echo(string.format("TW MATE received %s from player %d: %s", cmdType, playerID, tostring(a)))
	if cmdType == "line" then lines = lines + 1 end
	if cmdType == "point" then points = points + 1 end
end

-- The host sends a public line last: once it is here, everything sent before it has arrived as well.
function widget:GameFrame()
	if not done and lines >= 1 then
		done = true
		Spring.Echo(string.format("TW RESULT mate.nothing_but_control %s lines=%d points=%d",
			(points == 0) and "PASS" or "FAIL", lines, points))
	end
end
