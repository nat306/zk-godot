extends RefCounted
# Marks that widgets put on the minimap (ZK "DrawInMiniMap"): one list per source, drawn by the minimap widget.

static var lists := {}   # source -> [{"at": Vector2 (map x, z), "color": Color}]
static var revision := 0  # grows with every change

# Replace the marks of a source; an empty list removes it.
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
