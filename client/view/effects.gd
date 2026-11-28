extends Node3D
# Combat and construction effects, purely visual: muzzle flashes, beams and tracers, explosions with fire,
# sparks, smoke, shock wave and scorch marks, destruction with debris, nano streams. Every effect is a function
# of its age, so a still picture can hold it at any moment. Light comes from lights.gd (capped).

const Graphics := preload("res://view/graphics.gd")
const Shapes := preload("res://view/shapes.gd")
const GLOW := preload("res://view/fx/glow.gdshader")
const BEAM := preload("res://view/fx/beam.gdshader")
const FIRE := preload("res://view/fx/fire.gdshader")
const SMOKE := preload("res://view/fx/smoke.gdshader")
const RING := preload("res://view/fx/ring.gdshader")
const MAX_ACTIVE := 160   # effect groups
const MAX_SCORCH := 24
const SCORCH_LIFE := 40.0

var items := []  # {"node", "age", "life", "pose": Callable(age)}
var spawned := {"muzzle": 0, "impact": 0, "destroyed": 0}  # counters (tests)
var lights: Node3D = null
var terrain: Node3D = null
var scorches := []  # {"node", "age"}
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
	var group := _group()
	var s := scale_far
	var core := _glow(group, color, 11.0 * s, 2.6, 0.8)
	core.position = at
	var wide := _glow(group, color, 26.0 * s, 0.45, 0.0)
	wide.position = at
	var streaks := []
	if to != null:
		var aim: Vector3 = to
		if kind == "beam":
			streaks.append([_beam(group, color, 4.6 * s, 2.8), 0.0])
			streaks.append([_beam(group, color, 13.0 * s, 0.4), 0.0])
		else:
			for k in 3:
				streaks.append([_beam(group, color, (4.2 if k == 0 else 3.0) * s, 3.2, 1.0), k * 0.22])
		var hit := _glow(group, color, 15.0 * s, 2.2, 0.6)
		hit.position = aim
		group.set_meta("hit", hit)
		var sparks := []
		for k in 9:
			var v := Vector3(rng.randf_range(-1, 1), rng.randf_range(0.2, 1.2), rng.randf_range(-1, 1)) * 95.0
			sparks.append([_beam(group, color.lerp(Color(1.0, 0.8, 0.45), 0.55), 1.5 * s, 5.0, 1.0), v])
		group.set_meta("sparks", sparks)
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
		var hit: MeshInstance3D = group.get_meta("hit")
		_param(hit, "intensity", 2.2 * (1.0 - t))
		_light(aim + Vector3(0, 6, 0), color, 0.9 * (1.0 - t), 90.0 * s, 1.2)
		for pair in group.get_meta("sparks"):
			_spark(pair[0], aim, pair[1], age + 0.015, 0.05)
			_param(pair[0], "intensity", 3.0 * (1.0 - t))
	return _add(group, life, pose)

func impact(at: Vector3, color: Color, aoe: float, scale_far: float) -> Dictionary:
	spawned["impact"] += 1
	var size := clampf(aoe * 0.55, 13.0, 90.0) * scale_far
	_scorch(at, size * 1.25, false)
	return _explosion(at, color, size, 0.9, 5, 16, 3, 0)

func destroyed(at: Vector3, scale_far: float) -> Dictionary:
	spawned["destroyed"] += 1
	_scorch(at, 58.0 * scale_far, true)
	return _explosion(at, Color(1.0, 0.55, 0.15), 44.0 * scale_far, 2.4, 11, 30, 9, 12)

# Stream of nano particles from a builder to its construction site (lasts "life" seconds).
func nano(from: Vector3, to: Vector3, life := 1.0) -> Dictionary:
	var color := Color(0.28, 1.0, 0.68)
	var group := _group()
	var streams := []
	for k in 3:
		var node := _beam(group, color, 7.0 - k * 1.4, 2.4)
		_param(node, "flow", 1.0)
		streams.append(node)
	var source := _glow(group, color, 8.0, 2.4, 0.5)
	source.position = from
	var site := _glow(group, color, 26.0, 1.4, 0.3)
	site.position = to
	var seed := float(serial)
	var pose := func(age: float) -> void:
		for k in streams.size():
			var spread := Vector3(sin(age * 3.0 + k * 2.1 + seed), sin(age * 2.3 + k) * 0.4, cos(age * 2.7 + k * 1.7)) * 9.0
			_stretch(streams[k], from, to + spread)
			_param(streams[k], "clock", age + k * 0.37)
		_light(to + Vector3(0, 8, 0), color, 2.2 + 0.5 * sin(age * 23.0), 95.0, 0.9)
		_light(from, color, 1.0, 60.0, 0.5)
	return _add(group, life, pose)

func animate(delta: float) -> void:
	delta = minf(delta, 0.05)  # a few frames stay visible even after a stall
	for i in range(items.size() - 1, -1, -1):
		var e: Dictionary = items[i]
		e["age"] += delta
		if e["age"] >= e["life"]:
			e["node"].queue_free()
			items.remove_at(i)
			continue
		e["pose"].call(e["age"])
	for i in range(scorches.size() - 1, -1, -1):
		var s: Dictionary = scorches[i]
		s["age"] += delta
		if s["age"] >= SCORCH_LIFE:
			s["node"].queue_free()
			scorches.remove_at(i)
			continue
		var d: Decal = s["node"]
		d.emission_energy = s["heat"] * maxf(0.0, 1.0 - s["age"] / 7.0)
		d.modulate.a = 1.0 - smoothstep(SCORCH_LIFE * 0.7, SCORCH_LIFE, s["age"])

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
		smokes: int, debris_count: int) -> Dictionary:
	var rng := _rng()
	var group := _group()
	var warm := color.lerp(Color(1.0, 0.62, 0.22), 0.6)
	var detail: float = Graphics.pick(0.35, 0.65, 1.0, 1.0)
	var flash := _glow(group, Color(1.0, 0.62, 0.24), size * 2.2, 1.3, 0.5)
	flash.position = at + Vector3(0, size * 0.35, 0)
	var ring := _part(group, flat, RING)
	_param(ring, "tint", warm)
	ring.position = at + Vector3(0, 3.0, 0)
	var fire := []
	for k in maxi(2, int(puffs * detail)):
		var node := _part(group, ball, FIRE)
		_param(node, "seed", rng.randf_range(0.0, 40.0))
		_param(node, "hot", warm.lightened(0.15))
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.05, 1.0), rng.randf_range(-1, 1))
		var reach := 0.0 if k == 0 else rng.randf_range(0.45, 0.95)
		fire.append([node, dir.normalized() * reach * size, size * (0.8 if k == 0 else rng.randf_range(0.3, 0.55)),
			0.0 if k == 0 else rng.randf_range(0.0, 0.14)])
	var smoke := []
	for k in maxi(1, int(smokes * detail)):
		var node := _part(group, quad, SMOKE)
		_param(node, "seed", rng.randf_range(0.0, 40.0))
		var offset := Vector3(rng.randf_range(-0.6, 0.6), 0.5 + k * 0.28, rng.randf_range(-0.6, 0.6)) * size
		smoke.append([node, offset, size * rng.randf_range(0.75, 1.15), 0.05 + 0.07 * k])
	var sparks := []
	for k in int(spark_count * detail):
		var a := rng.randf() * TAU
		var up := rng.randf_range(0.15, 1.25)
		var v := Vector3(cos(a), up, sin(a)) * size * rng.randf_range(2.2, 5.6)
		sparks.append([_beam(group, Color(1.0, 0.55, 0.16), maxf(0.9, size * 0.04), 4.0, 1.0), v])
	var debris := []
	for k in int(debris_count * detail):
		var node := MeshInstance3D.new()
		node.mesh = chunk
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.07, 0.065, 0.065)
		m.metallic = 0.6
		m.roughness = 0.5
		m.emission_enabled = true
		m.emission = Color(1.0, 0.42, 0.08)
		node.material_override = m
		group.add_child(node)
		var a := rng.randf() * TAU
		var v := Vector3(cos(a), rng.randf_range(0.5, 1.6), sin(a)) * size * rng.randf_range(1.1, 2.6)
		var dims := Vector3(rng.randf_range(0.5, 1.6), rng.randf_range(0.2, 0.6), rng.randf_range(0.4, 1.1)) * size * 0.13
		var spin := Vector3(rng.randf_range(-9, 9), rng.randf_range(-9, 9), rng.randf_range(-9, 9))
		debris.append([node, v, dims, spin])
	var pose := func(age: float) -> void:
		var early := clampf(age / 0.22, 0.0, 1.0)
		_param(flash, "intensity", 1.3 * pow(1.0 - clampf(age / (life * 0.4), 0.0, 1.0), 2.0))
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
			2.2 * pow(burn, 2.0), size * 5.5, 2.5)
	return _add(group, life, pose)

func _add(group: Node3D, life: float, pose: Callable) -> Dictionary:
	if items.size() >= MAX_ACTIVE:
		items.pop_front()["node"].queue_free()
	var item := {"node": group, "age": 0.0, "life": life, "pose": pose}
	items.append(item)
	pose.call(0.0)
	return item

func _rng() -> RandomNumberGenerator:
	serial += 1
	var rng := RandomNumberGenerator.new()
	rng.seed = 7919 * serial + 17
	return rng

func _group() -> Node3D:
	var group := Node3D.new()
	add_child(group)
	return group

func _part(group: Node3D, mesh: Mesh, shader: Shader) -> MeshInstance3D:
	var m := ShaderMaterial.new()
	m.shader = shader
	var node := Shapes.instance(mesh, m)
	group.add_child(node)
	return node

func _glow(group: Node3D, color: Color, size: float, intensity: float, rays: float) -> MeshInstance3D:
	var node := _part(group, quad, GLOW)
	_param(node, "tint", color)
	_param(node, "intensity", intensity)
	_param(node, "rays", rays)
	_param(node, "turn", float(serial) * 0.7)
	_param(node, "soft", maxf(8.0, size * 0.5))
	node.scale = Vector3.ONE * size
	node.extra_cull_margin = size
	return node

func _beam(group: Node3D, color: Color, width: float, intensity: float, taper := 0.0) -> MeshInstance3D:
	var node := _part(group, strip, BEAM)
	_param(node, "tint", color)
	_param(node, "width", width)
	_param(node, "intensity", intensity)
	_param(node, "taper", taper)
	node.extra_cull_margin = 4000.0
	return node

static func _param(node: MeshInstance3D, name: String, value) -> void:
	(node.material_override as ShaderMaterial).set_shader_parameter(name, value)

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
	if scorches.size() >= MAX_SCORCH:
		scorches.pop_front()["node"].queue_free()
	var marks := _mark_textures()
	var d := Decal.new()
	d.texture_albedo = marks[0]
	d.texture_emission = marks[1]
	d.size = Vector3(radius * 2.0, 44.0, radius * 2.0)
	d.position = Vector3(at.x, _height(at), at.z)
	d.rotation.y = float(serial) * 2.4
	d.upper_fade = 1.2
	d.lower_fade = 0.6
	d.emission_energy = 2.4 if hot else 1.1
	add_child(d)
	scorches.append({"node": d, "age": 0.0, "heat": d.emission_energy})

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
			var shade := 0.018 + 0.04 * maxf(n, 0.0)
			soot.set_pixel(x, y, Color(shade * 1.2, shade, shade * 0.9, a * 0.92))
			var heat := smoothstep(0.12, 0.45, noise.get_noise_2d(x * 3.1 + 400.0, y * 3.1)) * clampf(1.0 - r * 1.9, 0.0, 1.0)
			ember.set_pixel(x, y, Color(1.0 * heat, 0.3 * heat, 0.04 * heat, 1.0))
	soot.generate_mipmaps()
	ember.generate_mipmaps()
	_marks = [ImageTexture.create_from_image(soot), ImageTexture.create_from_image(ember)]
	return _marks

static func release() -> void:
	_marks = []
