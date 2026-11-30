extends RefCounted
# Reads events.points (PROTOCOL.md): map points of allies.

const MAX := 50
const LABEL := 16
const MAX_COORD := 1000000.0

# [{"pos": Vector3, "color": Color, "label": String}]; broken entries are left out.
static func read(value) -> Array:
	var out := []
	if not value is Array:
		return out
	for entry in value.slice(0, MAX):
		if not entry is Dictionary or not _numbers(entry.get("pos"), MAX_COORD) or not _numbers(entry.get("color"), 1.0):
			continue
		var pos: Array = entry["pos"]
		var color: Array = entry["color"]
		var label = entry.get("label")
		var text := ""
		if label is String:
			for i in mini(label.length(), LABEL):
				text += " " if label.unicode_at(i) < 32 else label[i]
		out.append({"pos": Vector3(pos[0], pos[1], pos[2]), "color": Color(color[0], color[1], color[2]), "label": text})
	return out

static func _numbers(v, limit: float) -> bool:
	return v is Array and v.size() == 3 and v.all(func(n): return (n is float or n is int) and absf(n) <= limit)
