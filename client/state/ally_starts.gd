extends RefCounted
# Reads hello.ally_starts (PROTOCOL.md): where each alliance starts, as far as the bridge knows it.

const MAX_ALLY := 255

# {ally_team: {"origin": Vector2, "area": Rect2, "start_box": Rect2}}; every value optional. An entry without
# values still counts as an alliance. Values outside the map, an origin at (0, 0), empty rectangles and a
# start box covering the whole map (the engine's answer for "none assigned") are left out.
static func read(value, map_size: Vector2) -> Dictionary:
	var result := {}
	if not value is Array:
		return result
	for entry in value:
		if not entry is Dictionary:
			continue
		var ally = entry.get("ally_team")
		if not _number(ally) or float(ally) != floorf(ally) or ally < 0 or ally > MAX_ALLY:
			continue
		var data := {}
		var origin = entry.get("origin")
		if _numbers(origin, 2):
			var at := Vector2(origin[0], origin[1])
			if at != Vector2.ZERO and at.x >= 0 and at.y >= 0 and at.x <= map_size.x and at.y <= map_size.y:
				data["origin"] = at
		for key in ["area", "start_box"]:
			var box = entry.get(key)
			if not _numbers(box, 4) or box[0] < 0 or box[1] < 0 or box[2] > map_size.x or box[3] > map_size.y \
					or box[2] <= box[0] or box[3] <= box[1]:
				continue
			var rect := Rect2(box[0], box[1], box[2] - box[0], box[3] - box[1])
			if key != "start_box" or rect != Rect2(Vector2.ZERO, map_size):
				data[key] = rect
		result[int(ally)] = data
	return result

static func _number(v) -> bool:
	return (v is float or v is int) and is_finite(float(v))

static func _numbers(v, count: int) -> bool:
	return v is Array and v.size() == count and v.all(func(n): return _number(n))
