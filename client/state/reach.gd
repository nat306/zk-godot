extends RefCounted
# Checked values for the range and aim previews (view/reach_overlay.gd): catalog and unit fields
# "weapon_ranges", "aim", "blast", "coverage" and "cloak" (protocol/PROTOCOL.md).

const MAX_RADIUS := 100000.0
const MAX_LIST := 32
const MAX_SCATTER := 100.0

# Copies the valid reach fields of a protocol dictionary into out; anything else is left out.
static func fields(from: Dictionary, out: Dictionary) -> void:
	for key in ["weapon_ranges", "blast"]:
		var list := radii(from.get(key))
		if not list.is_empty():
			out[key] = list
	if _positive(from.get("coverage")):
		out["coverage"] = float(from["coverage"])
	var aim = from.get("aim")
	if aim is Dictionary and aim.get("kind") is String and _at_least_zero(aim.get("aoe")) \
			and _number(aim.get("scatter")):
		var clean := {"kind": aim["kind"], "aoe": minf(aim["aoe"], MAX_RADIUS),
			"scatter": clampf(aim["scatter"], 0.0, MAX_SCATTER)}
		if _number(aim.get("range_scatter")):
			clean["range_scatter"] = clampf(aim["range_scatter"], 0.0, MAX_SCATTER)
		if _positive(aim.get("range")):
			clean["range"] = minf(aim["range"], MAX_RADIUS)
		out["aim"] = clean
	var cloak = from.get("cloak")
	if cloak is Dictionary and cloak.get("on") is bool and _positive(cloak.get("radius")):
		out["cloak"] = {"on": cloak["on"], "radius": minf(cloak["radius"], MAX_RADIUS)}

static func radii(v) -> Array:
	var out := []
	if v is Array:
		for r in v.slice(0, MAX_LIST):
			if _positive(r):
				out.append(minf(r, MAX_RADIUS))
	return out

static func _number(v) -> bool:
	return (v is float or v is int) and is_finite(float(v))

static func _positive(v) -> bool:
	return _number(v) and v > 0

static func _at_least_zero(v) -> bool:
	return _number(v) and v >= 0
