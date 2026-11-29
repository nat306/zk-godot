extends RefCounted
# Whether an antinuke stops a nuke, as Zero-K decides it (LuaRules/Gadgets/Include/GetNukeIntercepted.lua): the
# flight is the ground line from the silo to the target; it is stopped where that line crosses the coverage circle.

static func intercepted(antinuke: Vector2, silo: Vector2, target: Vector2, radius: float) -> bool:
	var length := silo.distance_to(target)
	if length <= 0.0:
		return antinuke.distance_squared_to(silo) < radius * radius
	# Rotated so that the flight runs along +x from the origin.
	var local := (antinuke - silo).rotated(-(target - silo).angle())
	var half := radius * radius - local.y * local.y
	if half < 0.0:
		return false
	half = sqrt(half)
	# The flight reaches the circle and has not left it before starting.
	return local.x - half < length and local.x + half > 0.0
