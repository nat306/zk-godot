extends RefCounted
# "game.ferry" and "game.firezones": state of the ZK widgets cmd_ferry_points.lua and cmd_newton_firezone.lua as
# read by the bridge. Places are Vector2 (map x, z); invalid entries are left out.

const MAX_ROUTES := 32
const MAX_POINTS := 66  # start, 64 waypoints, end
const MAX_ZONES := 32
const MAX_NEWTONS := 64
const MAX_LANDINGS := 32

# {} without anything, else any of "routes" ([{"path", "transports"}]), "pending" ({"path"}), "moving"
# ({"links", "start"}).
static func ferry(v: Variant, map_size: Vector2) -> Dictionary:
	var result := {}
	if not v is Dictionary:
		return result
	var routes := []
	if v.get("routes") is Array:
		for route in v["routes"].slice(0, MAX_ROUTES):
			if route is Dictionary:
				var path := _places(route.get("path"), MAX_POINTS, map_size)
				if not path.is_empty():
					var count = route.get("transports")
					routes.append({"path": path, "transports": int(count) if _number(count) and count >= 0 else 0})
	if not routes.is_empty():
		result["routes"] = routes
	var pending = v.get("pending")
	if pending is Dictionary:
		var path := _places(pending.get("path"), MAX_POINTS, map_size)
		if not path.is_empty():
			result["pending"] = {"path": path}
	var moving = v.get("moving")
	if moving is Dictionary and moving.get("links") is Array:
		result["moving"] = {"links": _places(moving["links"], 2, map_size), "start": moving.get("start") == true}
	return result

# {} without anything, else any of "zones" ([{"rect": Rect2, "color", "newtons"}]), "landings" ([Vector2]).
static func firezones(v: Variant, map_size: Vector2) -> Dictionary:
	var result := {}
	if not v is Dictionary:
		return result
	var zones := []
	if v.get("zones") is Array:
		for zone in v["zones"].slice(0, MAX_ZONES):
			if not zone is Dictionary:
				continue
			var rect = zone.get("rect")
			var color = zone.get("color")
			if not rect is Array or rect.size() != 4 or not color is Array or color.size() != 3 \
					or not color.all(func(c): return _number(c) and c >= 0 and c <= 1):
				continue
			var corners := _places([[rect[0], rect[1]], [rect[2], rect[3]]], 2, map_size)
			if corners.size() != 2:
				continue
			var newtons := []
			if zone.get("newtons") is Array:
				for id in zone["newtons"].slice(0, MAX_NEWTONS):
					if _number(id) and id >= 0:
						newtons.append(int(id))
			zones.append({"rect": Rect2(corners[0], corners[1] - corners[0]).abs(),
				"color": Color(color[0], color[1], color[2]), "newtons": newtons})
	if not zones.is_empty():
		result["zones"] = zones
	var landings := _places(v.get("landings"), MAX_LANDINGS, map_size)
	if not landings.is_empty():
		result["landings"] = landings
	return result

static func _places(v: Variant, limit: int, map_size: Vector2) -> Array:
	var result := []
	if v is Array:
		for at in v.slice(0, limit):
			if at is Array and at.size() == 2 and _number(at[0]) and _number(at[1]) \
					and at[0] >= 0 and at[1] >= 0 and at[0] <= map_size.x and at[1] <= map_size.y:
				result.append(Vector2(at[0], at[1]))
	return result

static func _number(v: Variant) -> bool:
	return (v is int or v is float) and is_finite(v)
