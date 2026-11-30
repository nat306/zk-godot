extends RefCounted
# Checks what the bridge reports for the world marks (PROTOCOL.md): geothermal spots, allied missiles and sudden
# death. Anything malformed is left out.

const LIMIT := 1000000.0
const MAX_GEOS := 256
const MAX_MISSILES := 128

static func _num(v) -> bool:
	return (v is float or v is int) and is_finite(v) and absf(v) <= LIMIT * 1000.0

static func _vector(v, size: int) -> bool:
	return v is Array and v.size() == size and v.all(func(n): return _num(n) and absf(n) <= LIMIT)

static func geos(v) -> Array:  # of Vector3
	var out := []
	if v is Array:
		for g in v.slice(0, MAX_GEOS):
			if _vector(g, 3):
				out.append(Vector3(g[0], g[1], g[2]))
	return out

# Per missile {"id", "def", "aoe", "pos" (Vector3), "fire", "impact", "die", "homing"}.
static func missiles(v) -> Array:
	var out := []
	if v is Array:
		for m in v.slice(0, MAX_MISSILES):
			if m is Dictionary and m.get("def") is String and _vector(m.get("pos"), 3) \
					and ["id", "aoe", "fire", "impact", "die"].all(func(key): return _num(m.get(key))) \
					and m["aoe"] >= 0 and m["aoe"] <= LIMIT and m["impact"] > m["fire"]:
				out.append({"id": int(m["id"]), "def": m["def"], "aoe": float(m["aoe"]),
					"pos": Vector3(m["pos"][0], m["pos"][1], m["pos"][2]), "fire": float(m["fire"]),
					"impact": float(m["impact"]), "die": float(m["die"]), "homing": m.get("homing") == true})
	return out

# {"frames", "origin" (Vector2), "start", "progress", opt. "radius"} or empty.
static func sudden_death(v) -> Dictionary:
	if not (v is Dictionary and _num(v.get("frames")) and _vector(v.get("origin"), 2) and _num(v.get("start")) \
			and v["start"] >= 0 and v["start"] <= LIMIT):
		return {}
	var progress = v.get("progress")
	var out := {"frames": float(v["frames"]), "origin": Vector2(v["origin"][0], v["origin"][1]),
		"start": float(v["start"]), "progress": float(progress) if _num(progress) else 0.0}
	var radius = v.get("radius")
	if _num(radius) and absf(radius) <= LIMIT:
		out["radius"] = float(radius)
	return out
