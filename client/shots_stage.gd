extends RefCounted
# Staged battle for still pictures (mock scene "battle"): shots, explosions, scorch marks and nano streams are
# started by hand and held at a chosen age. Nothing here runs in a game. Also works with an older effects.gd
# that only knows muzzle, impact and destroyed (comparison pictures).

const CYAN := Color(0.2, 0.9, 1.0)
const GOLD := Color(1.0, 0.72, 0.18)
const ORANGE := Color(1.0, 0.45, 0.08)
const RED := Color(1.0, 0.16, 0.1)
const GREEN := Color(0.35, 1.0, 0.3)

# [shooter, target, colour, kind, age]
const SHOTS := [
	[124, 144, CYAN, "beam", 0.07], [101, 142, GOLD, "bolt", 0.09], [102, 140, GOLD, "bolt", 0.14],
	[103, 140, GOLD, "bolt", 0.06], [104, 142, GOLD, "bolt", 0.12], [106, 146, GOLD, "bolt", 0.17],
	[192, 143, GREEN, "beam", 0.12], [130, 141, ORANGE, "bolt", 0.1], [131, 145, ORANGE, "bolt", 0.15],
	[144, 124, RED, "beam", 0.1], [140, 104, RED, "bolt", 0.1], [143, 130, ORANGE, "bolt", 0.13],
	[148, 106, RED, "bolt", 0.08], [147, 131, RED, "beam", 0.18],
]
# [x, z, aoe, colour, age]
const IMPACTS := [[1262, 2962, 120, ORANGE, 0.16], [1385, 2845, 70, GOLD, 0.3], [1055, 3105, 55, RED, 0.2],
	[1215, 3150, 40, ORANGE, 0.45]]
# [x, z, age]
const WRECKS := [[1345, 2985, 0.28], [1170, 2820, 1.25]]
# old marks on the ground: [x, z, aoe]
const SCARS := [[1120, 3010, 90], [1185, 2950, 60], [1010, 3020, 45], [1290, 3070, 110], [950, 3230, 40],
	[1420, 2960, 70], [1140, 3100, 35]]
# [builder, site]
const NANO := [[165, 200], [202, 200], [203, 201], [124, 201]]

static func run(view: Node3D) -> void:
	var fx: Node3D = view.effects
	var full: bool = fx.has_method("nano")
	for s in SCARS:
		if full:
			fx.impact(_ground(view, s[0], s[1], 4.0), ORANGE, s[2], 1.0)
			var item: Dictionary = fx.items.pop_back()
			if fx.has_method("drop"):
				fx.drop(item)
			else:
				item["node"].queue_free()
	for s in SHOTS:
		if not view.views.has(s[0]) or not view.views.has(s[1]):
			continue
		var from := _muzzle(view.views[s[0]])
		var to := _muzzle(view.views[s[1]]) + Vector3(0, -4, 0)
		var first: int = fx.items.size()
		if full:
			fx.muzzle(from, s[2], 1.0, to, s[3])
		else:
			fx.muzzle(from, s[2], 1.0)
		_hold(fx, first, s[4])
	for s in IMPACTS:
		var first: int = fx.items.size()
		fx.impact(_ground(view, s[0], s[1], 9.0), s[3], s[2], 1.0)
		_hold(fx, first, s[4])
	for s in WRECKS:
		var first: int = fx.items.size()
		fx.destroyed(_ground(view, s[0], s[1], 0.0), 1.0)
		_hold(fx, first, s[2])
	if full:
		for s in NANO:
			if view.views.has(s[0]) and view.views.has(s[1]):
				var first: int = fx.items.size()
				var site: Node3D = view.views[s[1]]
				fx.nano(_muzzle(view.views[s[0]]), site.position + Vector3(0, 14, 0))
				_hold(fx, first, 0.43)

# Light requests of the held effects; call once per picture before lights.apply().
static func relight(view: Node3D) -> void:
	if view.get("lights") == null:
		return
	view.lights.wanted.clear()
	for item in view.effects.items:
		if item.has("pose"):
			item["pose"].call(item["age"])
	view.lights.units(view.views, view.state.units, view.clock)
	view.lights.apply(view.camera.focus)

static func _hold(fx: Node3D, first: int, age: float) -> void:
	for i in range(first, fx.items.size()):
		var item: Dictionary = fx.items[i]
		item["age"] = age
		if item.has("pose"):
			item["pose"].call(age)
		else:  # older effects: size and fade from the age
			var t := clampf(age / item["life"], 0.0, 0.95)
			item["node"].scale = Vector3.ONE * lerpf(item["from"], item["to"], 1.0 - (1.0 - t) * (1.0 - t))
			item["node"].transparency = t * t

static func _muzzle(unit: Node3D) -> Vector3:
	var forward := Vector3(sin(unit.model.rotation.y), 0.0, cos(unit.model.rotation.y))
	return unit.position + Vector3(0, clampf(unit.radius * 0.85, 14.0, 34.0), 0) + forward * unit.radius * 0.5

static func _ground(view: Node3D, x: float, z: float, lift: float) -> Vector3:
	return view.ground(Vector3(x, 0, z)) + Vector3(0, lift, 0)
