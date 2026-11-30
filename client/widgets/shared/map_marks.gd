extends RefCounted
# Lines other widgets show on the minimap (ZK widget:DrawInMiniMap). Per widget a list of
# {"points" ([Vector2] in map elmos), "colour", "width" (pixels)}; the minimap redraws when version changes.

static var layers := {}
static var version := 0

static func show(id: String, drawn: Array) -> void:
	if layers.get(id, []) == drawn:
		return
	if drawn.is_empty():
		layers.erase(id)
	else:
		layers[id] = drawn
	version += 1

static func lines() -> Array:
	var out := []
	for id in layers:
		out.append_array(layers[id])
	return out
