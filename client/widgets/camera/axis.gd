extends RefCounted
# The front as seen from one alliance: where it starts and the direction towards the enemy. No nodes.
# starts: ally_team -> {opt. "origin": Vector2, "area": Rect2, "start_box": Rect2} (api.state.ally_starts).

const SNAP := deg_to_rad(10.0)  # closer than this to a map axis: exactly along it
const STRIP_OVERLAP := 0.5      # shared part of the map side that two facing strips need at least
const STRIP_ASPECT := 2.0       # a strip is at least this much longer than wide

# {"origin", "direction" (unit vector), "reach" (distance to the target)}; empty without a usable start.
# fallback: if the recommended start points give nothing, use the centres of the engine start boxes.
static func find(starts: Dictionary, ally: int, map: Vector2, fallback: bool) -> Dictionary:
	var result := _axis(starts, ally, map, false)
	if result.is_empty() and fallback:
		result = _axis(starts, ally, map, true)
	return result

static func _point(entry: Dictionary, engine: bool):
	if not engine:
		return entry.get("origin")
	return entry["start_box"].get_center() if entry.has("start_box") else null

# The target is the map centre, or the start of the opponent if there is exactly one other alliance.
static func _axis(starts: Dictionary, ally: int, map: Vector2, engine: bool) -> Dictionary:
	if not starts.has(ally) or map.x <= 0.0 or map.y <= 0.0:
		return {}
	var origin = _point(starts[ally], engine)
	if origin == null:
		return {}
	var target := map / 2.0
	var others := starts.keys().filter(func(id): return id != ally)
	if others.size() == 1:
		var opposite = _point(starts[others[0]], engine)
		if opposite != null:
			target = opposite
			if not engine:
				var own: Dictionary = starts[ally]
				var middle := _facing_strips(own.get("area"), starts[others[0]].get("area"), map)
				if not middle.is_empty():
					var side: int = middle["side"]
					origin[side] = middle["at"]
					target[side] = middle["at"]
	var way: Vector2 = target - origin
	if absf(way.x) <= absf(way.y) * tan(SNAP):
		way.x = 0.0
	elif absf(way.y) <= absf(way.x) * tan(SNAP):
		way.y = 0.0
	var reach := way.length()
	if reach <= 1.0:
		return {}
	return {"origin": origin, "direction": way / reach, "reach": reach}

# Two start areas that are long strips on opposite halves of the map: recommended points can sit off centre
# along them, so both ends of the front are put on the middle of the own strip. {"side": coordinate to
# replace (0 x, 1 z), "at": its value in elmos}; empty if the areas are not such strips.
static func _facing_strips(own, other, map: Vector2) -> Dictionary:
	if not own is Rect2 or not other is Rect2:
		return {}
	var a := Rect2(own.position / map, own.size / map)
	var b := Rect2(other.position / map, other.size / map)
	for across: int in [0, 1]:  # axis from one strip to the other
		var along := 1 - across
		var apart: bool = (a.end[across] <= 0.5 and b.position[across] >= 0.5) \
			or (b.end[across] <= 0.5 and a.position[across] >= 0.5)
		var shared := minf(a.end[along], b.end[along]) - maxf(a.position[along], b.position[along])
		if apart and shared >= STRIP_OVERLAP and a.size[along] >= STRIP_ASPECT * a.size[across] \
				and b.size[along] >= STRIP_ASPECT * b.size[across]:
			return {"side": along, "at": own.get_center()[along]}
	return {}
