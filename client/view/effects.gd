extends Node3D
# Combat and construction effects, purely visual: muzzle flashes, beams and tracers, explosions with fire,
# sparks, smoke, shock wave and scorch marks, destruction with debris, nano streams. Every effect is a function
# of its age, so a still picture can hold it at any moment. Light comes from lights.gd (capped).
#
# Cost is bounded for weak machines: all running effects together use at most budget() mesh nodes (the graphics
# tier decides), new effects get thinner when the budget fills up and then replace the oldest ones, mesh nodes and
# materials are reused, and effects outside the view are hidden and not animated.

const Graphics := preload("res://view/graphics.gd")
const Shapes := preload("res://view/shapes.gd")
const GLOW := preload("res://view/fx/glow.gdshader")
const BEAM := preload("res://view/fx/beam.gdshader")
const FIRE := preload("res://view/fx/fire.gdshader")
const SMOKE := preload("res://view/fx/smoke.gdshader")
const RING := preload("res://view/fx/ring.gdshader")
const MAX_ACTIVE := 160   # effect groups
const PARTS := [240, 480, 720, 2400]  # mesh nodes of all effects per tier; hero is for still pictures only
const THIN_AT := 0.7      # above this share of the budget new effects use fewer puffs, sparks and debris
const THIN := 0.4
const UNIT_LAYER := 2     # render layer of the units (unit_model.gd), which scorch decals leave out
# Bounds of a unit sized billboard or displaced sphere in every orientation.
const BILLBOARD := AABB(Vector3(-1.5, -1.5, -1.5), Vector3(3, 3, 3))
const SCORCHES := [0, 32, 56, 56]  # scorch marks per tier
const SCORCH_LIFE := 90.0
const SCORCH_MERGE := 0.55         # a hit this close to a mark (share of its radius) renews it
const SCORCH_COOL := 6.0           # seconds until the embers of a mark are out
const SCORCH_MIX := 0.55           # the ground stays visible, so the dark wrecks stand out on the mark

# {"parts", "age", "life", "pose": Callable(age), "keep", "center", "reach", "hidden"}
var items := []
var used := 0    # mesh nodes of the running effects
var free := {}   # kind (shader or "debris") -> idle mesh nodes
var spawned := {"muzzle": 0, "impact": 0, "destroyed": 0}  # counters (tests)
var lights: Node3D = null
var terrain: Node3D = null
var scorches := []  # {"node", "age", "heat", "radius", "wreck"}, oldest first
var serial := 0
var quad := QuadMesh.new()
var strip := QuadMesh.new()
var ball := SphereMesh.new()
var flat := PlaneMesh.new()
var chunk: ArrayMesh = null  # jagged shard of a destroyed unit
static var _marks: Array = []

func _init() -> void:
	quad.size = Vector2(2, 2)
	strip.size = Vector2(1, 1)
	strip.subdivide_depth = 8
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 28
	ball.rings = 14
	flat.size = Vector2(2, 2)
	chunk = _shard()

# Shot leaving a weapon. "to" is the point it hits; today's bridge events do not carry it, so in a live game
# only the flash appears (see the task notes).
func muzzle(at: Vector3, color: Color, scale_far: float, to = null, kind := "beam") -> Dictionary:
	spawned["muzzle"] += 1
	var rng := _rng()
	var s := scale_far
	var spark_count := int(9 * _thinning()) if to != null else 0
	var need := 2 if to == null else 3 + spark_count + (2 if kind == "beam" else 3)
	if not _reserve(need, 0):
		return {}
	var parts := []
	var core := _glow(parts, color, 11.0 * s, 2.6, 0.8)
	core.position = at
	var wide := _glow(parts, color, 26.0 * s, 0.45, 0.0)
	wide.position = at
	var streaks := []
	var hit: MeshInstance3D = null
	var sparks := []
	if to != null:
		var aim: Vector3 = to
		if kind == "beam":
			streaks.append([_beam(parts, color, 4.6 * s, 2.8), 0.0])
			streaks.append([_beam(parts, color, 13.0 * s, 0.4), 0.0])
		else:
			for k in 3:
				streaks.append([_beam(parts, color, (4.2 if k == 0 else 3.0) * s, 3.2, 1.0), k * 0.22])
		hit = _glow(parts, color, 15.0 * s, 2.2, 0.6)
		hit.position = aim
		for k in spark_count:
			var v := Vector3(rng.randf_range(-1, 1), rng.randf_range(0.2, 1.2), rng.randf_range(-1, 1)) * 95.0
			sparks.append([_beam(parts, color.lerp(Color(1.0, 0.8, 0.45), 0.55), 1.5 * s, 5.0, 1.0), v])
	var life := 0.32 if to != null else 0.14
	var pose := func(age: float) -> void:
		var t := clampf(age / life, 0.0, 1.0)
		var flick := 1.0 - t * t
		_param(core, "intensity", 2.6 * flick * (1.0 - smoothstep(0.1, 0.6, t)))
		_param(wide, "intensity", 0.45 * flick)
		core.scale = Vector3.ONE * 11.0 * s * (1.0 - 0.5 * t)
		_light(at, color, 1.2 * flick, 110.0 * s, 1.5)
		if to == null:
			return
		var aim: Vector3 = to
		var length := at.distance_to(aim)
		for i in streaks.size():
			var node: MeshInstance3D = streaks[i][0]
			if kind == "beam":
				_stretch(node, at, aim)
				_param(node, "intensity", (2.8 if i == 0 else 0.4) * (1.0 - smoothstep(0.55, 1.0, t)))
				_param(node, "clock", age)
			else:
				var head: float = clampf(age / (life * 0.7) - streaks[i][1], 0.0, 1.0)
				node.visible = head > 0.02 and head < 0.999
				var tip := at.lerp(aim, head)
				_stretch(node, tip - (aim - at).normalized() * minf(52.0, head * length), tip)
		_param(hit, "intensity", 2.2 * (1.0 - t))
		_light(aim + Vector3(0, 6, 0), color, 0.9 * (1.0 - t), 90.0 * s, 1.2)
		for pair in sparks:
			_spark(pair[0], aim, pair[1], age + 0.015, 0.05)
			_param(pair[0], "intensity", 3.0 * (1.0 - t))
	var far: Vector3 = at if to == null else to
	return _add(parts, life, pose, 0, (at + far) * 0.5, at.distance_to(far) * 0.5 + 160.0 * s)

func impact(at: Vector3, color: Color, aoe: float, scale_far: float) -> Dictionary:
	spawned["impact"] += 1
	var size := clampf(aoe * 0.55, 13.0, 90.0) * scale_far
	_scorch(at, size * 1.25, false)
	return _explosion(at, color, size, 0.9, 5, 16, 3, 0, 0)

func destroyed(at: Vector3, scale_far: float) -> Dictionary:
	spawned["destroyed"] += 1
	_scorch(at, 44.0 * scale_far, true)
	return _explosion(at, Color(1.0, 0.55, 0.15), 44.0 * scale_far, 2.4, 11, 30, 9, 12, 1)

# Stream of nano particles from a builder to its construction site (lasts "life" seconds).
func nano(from: Vector3, to: Vector3, life := 1.0) -> Dictionary:
	var color := Color(0.28, 1.0, 0.68)
	if not _reserve(5, 0):
		return {}
	var parts := []
	var streams := []
	for k in 3:
		var node := _beam(parts, color, 7.0 - k * 1.4, 2.4)
		_param(node, "flow", 1.0)
		streams.append(node)
	var source := _glow(parts, color, 8.0, 2.4, 0.5)
	source.position = from
	var site := _glow(parts, color, 26.0, 1.4, 0.3)
	site.position = to
	var wobble := float(serial)
	var pose := func(age: float) -> void:
		for k in streams.size():
			var spread := Vector3(sin(age * 3.0 + k * 2.1 + wobble), sin(age * 2.3 + k) * 0.4, cos(age * 2.7 + k * 1.7)) * 9.0
			_stretch(streams[k], from, to + spread)
			_param(streams[k], "clock", age + k * 0.37)
		_light(to + Vector3(0, 8, 0), color, 2.2 + 0.5 * sin(age * 23.0), 95.0, 0.9)
		_light(from, color, 1.0, 60.0, 0.5)
	return _add(parts, life, pose, 0, (from + to) * 0.5, from.distance_to(to) * 0.5 + 120.0)

func animate(delta: float) -> void:
	delta = minf(delta, 0.05)  # a few frames stay visible even after a stall
	var camera: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	var planes: Array[Plane] = []
	if camera != null:
		planes = camera.get_frustum()
	for i in range(items.size() - 1, -1, -1):
		var e: Dictionary = items[i]
		e["age"] += delta
		if e["age"] >= e["life"]:
			items.remove_at(i)
			drop(e)
			continue
		var outside := _outside(planes, e["center"], e["reach"])
		if outside != e["hidden"]:
			e["hidden"] = outside
			for node in e["parts"]:
				node.visible = not outside
		if not outside:
			e["pose"].call(e["age"])
	for i in range(scorches.size() - 1, -1, -1):
		var s: Dictionary = scorches[i]
		s["age"] += delta
		if s["age"] >= SCORCH_LIFE:
			s["node"].queue_free()
			scorches.remove_at(i)
			continue
		var d: Decal = s["node"]
		d.emission_energy = s["heat"] * pow(maxf(0.0, 1.0 - s["age"] / SCORCH_COOL), 2.0)
		d.modulate.a = 1.0 - smoothstep(SCORCH_LIFE * 0.7, SCORCH_LIFE, s["age"])

func budget() -> int:
	return PARTS[Graphics.tier()]

# Returns the mesh nodes of an effect taken from "items" to the pool.
func drop(item: Dictionary) -> void:
	if item.is_empty():
		return
	for node in item["parts"]:
		node.visible = false
		free.get_or_add(node.get_meta("kind"), []).append(node)
	used -= item["parts"].size()
	item["parts"] = []

# Removes every effect and scorch mark (new map).
func clear() -> void:
	for item in items:
		drop(item)
	items.clear()
	for s in scorches:
		s["node"].queue_free()
	scorches.clear()

# Makes room for an effect of "need" mesh nodes: replaces the oldest effects, those worth keeping least first.
# False when only effects worth more than "keep" are left.
func _reserve(need: int, keep: int) -> bool:
	while used + need > budget() or items.size() >= MAX_ACTIVE:
		var victim := -1
		for i in items.size():
			if items[i]["keep"] <= keep and (victim < 0 or items[i]["keep"] < items[victim]["keep"]):
				victim = i
		if victim < 0:
			return false
		var item: Dictionary = items[victim]
		items.remove_at(victim)
		drop(item)
	return true

func _thinning() -> float:
	return THIN if used > budget() * THIN_AT else 1.0

# True when a sphere lies completely outside the view (frustum planes point outwards).
static func _outside(planes: Array[Plane], center: Vector3, radius: float) -> bool:
	for plane in planes:
		if plane.distance_to(center) > radius:
			return true
	return false

# A lopsided octahedron with flat faces, about one unit across.
static func _shard() -> ArrayMesh:
	var p := [Vector3(0.62, 0.05, 0.1), Vector3(-0.38, -0.12, 0.02), Vector3(0.05, 0.5, -0.18),
		Vector3(-0.12, -0.34, 0.1), Vector3(0.12, 0.08, 0.55), Vector3(-0.22, 0.02, -0.34)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for x in [0, 1]:
		for y in [2, 3]:
			for z in [4, 5]:
				var face := [p[x], p[y], p[z]]
				var out: Vector3 = face[0] + face[1] + face[2]
				if (face[1] - face[0]).cross(face[2] - face[0]).dot(out) > 0.0:
					face = [face[0], face[2], face[1]]  # clockwise seen from outside
				for v in face:
					st.add_vertex(v)
	st.generate_normals()
	return st.commit()

func _explosion(at: Vector3, color: Color, size: float, life: float, puffs: int, spark_count: int,
		smokes: int, debris_count: int, keep: int) -> Dictionary:
	var rng := _rng()
	var warm := color.lerp(Color(1.0, 0.62, 0.22), 0.6)
	var detail: float = Graphics.pick(0.35, 0.65, 1.0, 1.0) * _thinning()
	var fire_count := maxi(2, int(puffs * detail))
	var smoke_count := maxi(1, int(smokes * detail))
	spark_count = int(spark_count * detail)
	debris_count = int(debris_count * detail)
	if not _reserve(2 + fire_count + smoke_count + spark_count + debris_count, keep):
		return {}
	var parts := []
	# Large explosions burn less bright, so the units around them stay readable.
	var dim := clampf(1.0 - (size - 30.0) / 90.0, 0.6, 1.0)
	var flash := _glow(parts, Color(1.0, 0.62, 0.24), size * 2.2, 1.3 * dim, 0.5)
	flash.position = at + Vector3(0, size * 0.35, 0)
	var ring := _part(parts, flat, RING)
	_param(ring, "tint", warm)
	ring.position = at + Vector3(0, 3.0, 0)
	var fire := []
	for k in fire_count:
		var node := _part(parts, ball, FIRE)
		node.custom_aabb = BILLBOARD  # the shader pushes the surface out beyond the sphere
		_param(node, "seed", rng.randf_range(0.0, 40.0))
		_param(node, "hot", warm.lightened(0.15))
		_param(node, "intensity", 3.2 * dim)
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.05, 1.0), rng.randf_range(-1, 1))
		var reach := 0.0 if k == 0 else rng.randf_range(0.45, 0.95)
		fire.append([node, dir.normalized() * reach * size, size * (0.8 if k == 0 else rng.randf_range(0.3, 0.55)),
			0.0 if k == 0 else rng.randf_range(0.0, 0.14)])
	var smoke := []
	for k in smoke_count:
		var node := _part(parts, quad, SMOKE)
		node.custom_aabb = BILLBOARD
		_param(node, "seed", rng.randf_range(0.0, 40.0))
		var offset := Vector3(rng.randf_range(-0.6, 0.6), 0.5 + k * 0.28, rng.randf_range(-0.6, 0.6)) * size
		smoke.append([node, offset, size * rng.randf_range(0.75, 1.15), 0.05 + 0.07 * k])
	var sparks := []
	for k in spark_count:
		var a := rng.randf() * TAU
		var up := rng.randf_range(0.15, 1.25)
		var v := Vector3(cos(a), up, sin(a)) * size * rng.randf_range(2.2, 5.6)
		sparks.append([_beam(parts, Color(1.0, 0.55, 0.16), maxf(0.9, size * 0.04), 4.0, 1.0), v])
	var debris := []
	for k in debris_count:
		var node := _shard_part(parts)
		var a := rng.randf() * TAU
		var v := Vector3(cos(a), rng.randf_range(0.5, 1.6), sin(a)) * size * rng.randf_range(1.1, 2.6)
		var dims := Vector3(rng.randf_range(0.5, 1.6), rng.randf_range(0.2, 0.6), rng.randf_range(0.4, 1.1)) * size * 0.13
		var spin := Vector3(rng.randf_range(-9, 9), rng.randf_range(-9, 9), rng.randf_range(-9, 9))
		debris.append([node, v, dims, spin])
	var pose := func(age: float) -> void:
		var early := clampf(age / 0.22, 0.0, 1.0)
		_param(flash, "intensity", 1.3 * dim * pow(1.0 - clampf(age / (life * 0.4), 0.0, 1.0), 2.0))
		var spread := 1.0 - pow(1.0 - early, 3.0)
		for f in fire:
			var t := clampf((age - f[3]) / (life * 0.75), 0.0, 1.0)
			var node: MeshInstance3D = f[0]
			node.visible = age > f[3] and t < 1.0
			node.position = at + Vector3(0, size * 0.3 + age * size * 0.35, 0) + f[1] * spread
			node.scale = Vector3.ONE * f[2] * (0.35 + 0.65 * (1.0 - pow(1.0 - minf(1.0, t * 2.4), 2.0)) + 0.25 * t)
			_param(node, "age", t)
		for k in smoke.size():
			var s: Array = smoke[k]
			var t := clampf((age - s[3]) / (life * 1.05), 0.0, 1.0)
			var node: MeshInstance3D = s[0]
			node.visible = age > s[3]
			node.position = at + s[1] * (0.55 + t * 0.9) + Vector3(0, t * size * 1.1, 0)
			node.scale = Vector3.ONE * s[2] * (0.6 + t * 1.2)
			_param(node, "age", t)
			_param(node, "fire", 1.0 if k < 3 else 0.3)
		var wave := clampf(age / (life * 0.38), 0.0, 1.0)
		ring.scale = Vector3(1, 1, 1) * size * (0.5 + 2.6 * (1.0 - pow(1.0 - wave, 2.0)))
		_param(ring, "fade", pow(1.0 - wave, 1.5))
		for p in sparks:
			_spark(p[0], at + Vector3(0, size * 0.3, 0), p[1], age, 0.055)
			_param(p[0], "intensity", 4.0 * (1.0 - clampf(age / (life * 0.7), 0.0, 1.0)))
		for d in debris:
			var node: MeshInstance3D = d[0]
			var p: Vector3 = at + Vector3(0, size * 0.25, 0) + d[1] * age + Vector3(0, -size * 2.6, 0) * age * age * 0.5
			var floor_y := _height(p)
			var landed := p.y < floor_y + 1.0
			p.y = maxf(p.y, floor_y + 1.0)
			node.transform = Transform3D(Basis.from_euler(d[3] * (0.6 if landed else age)).scaled_local(d[2]), p)
			(node.material_override as StandardMaterial3D).emission_energy_multiplier = 0.45 * pow(maxf(0.0, 1.0 - age / life), 2.0)
		var burn := 1.0 - clampf(age / life, 0.0, 1.0)
		_light(at + Vector3(0, size * 0.8, 0), Color(1.0, 0.55, 0.2).lerp(color, 0.25),
			2.2 * dim * pow(burn, 2.0), size * 5.5, 2.5)
	return _add(parts, life, pose, keep, at + Vector3(0, size, 0), size * 7.0)

# "keep": how much the effect is worth when the budget is full; "center" and "reach" bound everything it shows
# and lights.
func _add(parts: Array, life: float, pose: Callable, keep: int, center: Vector3, reach: float) -> Dictionary:
	var item := {"parts": parts, "age": 0.0, "life": life, "pose": pose, "keep": keep, "center": center,
		"reach": reach, "hidden": false}
	used += parts.size()
	items.append(item)
	pose.call(0.0)
	return item

func _rng() -> RandomNumberGenerator:
	serial += 1
	var rng := RandomNumberGenerator.new()
	rng.seed = 7919 * serial + 17
	return rng

# An idle mesh node of this kind, or a new one from "make".
func _take(parts: Array, kind, make: Callable) -> MeshInstance3D:
	var idle: Array = free.get(kind, [])
	var node: MeshInstance3D
	if idle.is_empty():
		node = make.call()
		node.set_meta("kind", kind)
		add_child(node)
	else:
		node = idle.pop_back()
	node.transform = Transform3D.IDENTITY
	node.visible = true
	parts.append(node)
	return node

# One shader per mesh: a reused node keeps mesh, material and bounds, the caller sets what differs.
func _part(parts: Array, mesh: Mesh, shader: Shader) -> MeshInstance3D:
	return _take(parts, shader, func() -> MeshInstance3D:
		var m := ShaderMaterial.new()
		m.shader = shader
		return Shapes.instance(mesh, m))

func _shard_part(parts: Array) -> MeshInstance3D:
	return _take(parts, "debris", func() -> MeshInstance3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.07, 0.065, 0.065)
		m.metallic = 0.6
		m.roughness = 0.5
		m.emission_enabled = true
		m.emission = Color(1.0, 0.42, 0.08)
		return Shapes.instance(chunk, m, true))

func _glow(parts: Array, color: Color, size: float, intensity: float, rays: float) -> MeshInstance3D:
	var node := _part(parts, quad, GLOW)
	_param(node, "tint", color)
	_param(node, "intensity", intensity)
	_param(node, "rays", rays)
	_param(node, "turn", float(serial) * 0.7)
	_param(node, "soft", maxf(8.0, size * 0.5))
	node.scale = Vector3.ONE * size
	node.custom_aabb = BILLBOARD
	return node

func _beam(parts: Array, color: Color, width: float, intensity: float, taper := 0.0) -> MeshInstance3D:
	var node := _part(parts, strip, BEAM)
	_param(node, "tint", color)
	_param(node, "width", width)
	_param(node, "intensity", intensity)
	_param(node, "taper", taper)
	_param(node, "flow", 0.0)
	_param(node, "clock", 0.0)
	# The shader spans the streak from the origin along z (the length) and widens it towards the camera.
	node.custom_aabb = AABB(Vector3(-0.5 * width, -0.5 * width, 0.0), Vector3(width, width, 1.0))
	return node

static func _param(node: MeshInstance3D, uniform_name: String, value) -> void:
	(node.material_override as ShaderMaterial).set_shader_parameter(uniform_name, value)

# Places a streak from a to b: the beam shader reads the origin and the z column.
static func _stretch(node: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var d := b - a
	if d.length_squared() < 0.01:
		d = Vector3(0, 0.1, 0)
	var side := d.cross(Vector3.UP)
	if side.length_squared() < 0.0001:
		side = Vector3.RIGHT
	side = side.normalized()
	node.transform = Transform3D(Basis(side, d.cross(side).normalized(), d), a)

func _spark(node: MeshInstance3D, from: Vector3, v: Vector3, age: float, tail: float) -> void:
	var gravity := Vector3(0, -240.0, 0)
	var back := maxf(0.0, age - tail)
	var head := from + v * age * (1.0 - 0.35 * minf(age, 1.0)) + gravity * age * age * 0.5
	var rear := from + v * back * (1.0 - 0.35 * minf(back, 1.0)) + gravity * back * back * 0.5
	node.visible = head.y > _height(head) - 2.0 and age > 0.0
	_stretch(node, rear, head)

func _height(p: Vector3) -> float:
	return terrain.height_at(p.x, p.z) if terrain != null else 0.0

func _light(at: Vector3, color: Color, brightness: float, reach: float, weight: float) -> void:
	if lights != null:
		lights.request(at, color, brightness, reach, weight)

# Burnt patch on the ground (Forward+ and Mobile renderer; the compatibility renderer shows no decals).
func _scorch(at: Vector3, radius: float, hot: bool) -> void:
	if Graphics.tier() == 0:
		return
	var heat := 1.2 if hot else 0.6
	# A fight hits the same ground over and over: renew the mark there instead of pushing older ones out.
	for i in range(scorches.size() - 1, -1, -1):
		var old: Dictionary = scorches[i]
		var node: Decal = old["node"]
		if old["radius"] >= radius * 0.8 \
				and Vector2(node.position.x - at.x, node.position.z - at.z).length() <= old["radius"] * SCORCH_MERGE:
			scorches.remove_at(i)
			scorches.append(old)
			old["age"] = 0.0
			old["heat"] = maxf(heat, old["heat"] * 0.5)
			old["wreck"] = old["wreck"] or hot
			node.modulate.a = 1.0
			node.emission_energy = old["heat"]
			return
	while scorches.size() >= SCORCHES[Graphics.tier()]:
		# Marks of weapon hits go first, those under destroyed units stay longest.
		var victim := 0
		for i in scorches.size():
			if not scorches[i]["wreck"]:
				victim = i
				break
		scorches[victim]["node"].queue_free()
		scorches.remove_at(victim)
	var marks := _mark_textures()
	var d := Decal.new()
	d.texture_albedo = marks[0]
	d.texture_emission = marks[1]
	d.size = Vector3(radius * 2.0, 44.0, radius * 2.0)
	d.position = Vector3(at.x, _height(at), at.z)
	d.rotation.y = float(serial) * 2.4
	d.upper_fade = 1.2
	d.lower_fade = 0.6
	d.emission_energy = heat
	d.albedo_mix = SCORCH_MIX
	d.cull_mask = 0xfffff & ~UNIT_LAYER
	add_child(d)
	scorches.append({"node": d, "age": 0.0, "heat": heat, "radius": radius, "wreck": hot})

# Generates the scorch textures ahead of the first hit (a visible stall otherwise).
static func prepare() -> void:
	if Graphics.tier() > 0:
		_mark_textures()

# [soot with ragged edge and streaks, glowing embers]; generated once.
static func _mark_textures() -> Array:
	if not _marks.is_empty():
		return _marks
	var side := 256
	var noise := FastNoiseLite.new()
	noise.seed = 77
	noise.frequency = 0.022
	noise.fractal_octaves = 4
	var soot := Image.create(side, side, true, Image.FORMAT_RGBA8)
	var ember := Image.create(side, side, true, Image.FORMAT_RGBA8)
	for y in side:
		for x in side:
			var q := Vector2(x, y) / side * 2.0 - Vector2.ONE
			var r := q.length()
			var dir := q.normalized() * 60.0
			var ray := noise.get_noise_2d(dir.x * 2.6, dir.y * 2.6)
			var n := noise.get_noise_2d(x, y)
			var a := clampf(1.0 - smoothstep(0.25, 0.95, r + n * 0.42 - maxf(ray, 0.0) * 0.55), 0.0, 1.0)
			var shade := 0.045 + 0.05 * maxf(n, 0.0)
			soot.set_pixel(x, y, Color(shade * 1.2, shade, shade * 0.9, a * 0.92))
			var heat := smoothstep(0.12, 0.45, noise.get_noise_2d(x * 3.1 + 400.0, y * 3.1)) * clampf(1.0 - r * 1.9, 0.0, 1.0)
			ember.set_pixel(x, y, Color(1.0 * heat, 0.3 * heat, 0.04 * heat, 1.0))
	soot.generate_mipmaps()
	ember.generate_mipmaps()
	_marks = [ImageTexture.create_from_image(soot), ImageTexture.create_from_image(ember)]
	return _marks

static func release() -> void:
	_marks = []
