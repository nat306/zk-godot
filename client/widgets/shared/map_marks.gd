extends RefCounted
# What other widgets show on the minimap (ZK widget:DrawInMiniMap), drawn by the minimap widget. Two kinds,
# each with one list per source and a counter that grows with every change:
# lines: {"points" ([Vector2] in map elmos), "colour", "width" (pixels)}, counter version;
# point marks: {"at": Vector2 (map x, z), "color": Color}, counter revision.

static var layers := {}    # source -> lines
static var version := 0
static var lists := {}     # source -> point marks
static var revision := 0

# Replace the lines of a source; an empty list removes them.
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

# Replace the point marks of a source; an empty list removes them.
static func put(source: String, marks: Array) -> void:
	if marks.is_empty() and not lists.has(source):
		return
	if marks.is_empty():
		lists.erase(source)
	else:
		lists[source] = marks
	revision += 1

static func all() -> Array:
	var out := []
	for marks in lists.values():
		out.append_array(marks)
	return out
