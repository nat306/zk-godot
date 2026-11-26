extends Node3D
# Gelaende, Himmel und Licht. Mit Kartendaten aus assets-extern: Hoehenfeld in Bloecken, Farbtextur,
# Verdeckung, Licht und Himmel nach SMD, gerundeter Kometenrand statt Kante, Gestein und Brocken im All.
# Ohne: flache Flaeche wie bisher (Rueckfall).

const Decor := preload("res://view/decor.gd")
const CHUNK := 64        # Felder je Block und Achse
const RIM_WIDTH := 1700.0  # Breite des abfallenden Kometenrands ausserhalb der Karte
const RIM_DROP := 1300.0
const RIM_RINGS := 16

var assets: RefCounted
var environment: Environment
var sun: DirectionalLight3D
var fill: DirectionalLight3D
var flat: MeshInstance3D
var relief: Node3D = null
var heights := PackedFloat32Array()
var grid := Vector2i.ZERO  # Hoehenpunkte je Achse
var step := 8.0
var map_size := Vector2(8192, 8192)

func setup(external: RefCounted) -> void:
	assets = external
	environment = Environment.new()
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_blend_splits = true
	sun.shadow_blur = 1.5
	add_child(sun)
	# Gegenlicht aus dem Nebel: trennt Einheiten und Kanten vom Boden, ohne Schatten.
	fill = DirectionalLight3D.new()
	fill.shadow_enabled = false
	fill.light_energy = 0.0
	add_child(fill)
	var surface := ShaderMaterial.new()
	surface.shader = preload("res://view/ground.gdshader")
	flat = MeshInstance3D.new()
	flat.mesh = PlaneMesh.new()
	flat.material_override = surface
	add_child(flat)
	_classic_look()

func has_relief() -> bool:
	return relief != null

func set_map(name: String, size: Vector2) -> void:
	map_size = size
	if relief != null:
		relief.queue_free()
		relief = null
	heights = PackedFloat32Array()
	var m: Dictionary = assets.map_for(name, size) if assets != null and assets.ok() else {}
	if not m.is_empty() and _build(m):
		flat.visible = false
		_map_look(m.get("light") if m.get("light") is Dictionary else {})
		print("Gelaende: %s %dx%d" % [name, grid.x, grid.y])
		return
	heights = PackedFloat32Array()
	flat.visible = true
	# Rand um die Karte, damit die Kartengrenze sichtbar bleibt.
	(flat.mesh as PlaneMesh).size = size * 3.0
	flat.position = Vector3(size.x / 2.0, 0, size.y / 2.0)
	(flat.material_override as ShaderMaterial).set_shader_parameter("map_size", size)
	_classic_look()

func set_view_distance(distance: float) -> void:
	sun.directional_shadow_max_distance = clampf(distance * 2.4, 400.0, 9000.0)
	# Dunst erst hinter dem Blickpunkt: nah klar, die Ferne tritt zurueck (auch in der Uebersicht).
	if environment.fog_enabled:
		environment.fog_depth_begin = maxf(1800.0, distance * 1.15)
		environment.fog_depth_end = maxf(11000.0, distance * 3.0)

# Bodenhoehe (bilinear zwischen den Hoehenpunkten), 0 ohne Gelaende.
func height_at(x: float, z: float) -> float:
	if heights.is_empty():
		return 0.0
	var fx := clampf(x / step, 0.0, grid.x - 1.001)
	var fz := clampf(z / step, 0.0, grid.y - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var i := iz * grid.x + ix
	var a := lerpf(heights[i], heights[i + 1], tx)
	var b := lerpf(heights[i + grid.x], heights[i + grid.x + 1], tx)
	return lerpf(a, b, tz)

# Schnittpunkt eines Strahls mit dem Boden innerhalb der Karte oder null.
func ray_hit(origin: Vector3, dir: Vector3):
	if heights.is_empty():
		return Plane(Vector3.UP, 0.0).intersects_ray(origin, dir)
	if dir.y >= 0.0:
		return null
	var top := 260.0
	var t := maxf(0.0, (origin.y - top) / -dir.y)
	var end := (origin.y + 50.0) / -dir.y
	var stride := 6.0
	var prev := t
	while t <= end:
		var p := origin + dir * t
		if p.x >= 0.0 and p.z >= 0.0 and p.x <= map_size.x and p.z <= map_size.y and p.y <= height_at(p.x, p.z):
			var lo := prev
			var hi := t
			for _i in 16:
				var mid := (lo + hi) * 0.5
				var q := origin + dir * mid
				if q.y <= height_at(q.x, q.z):
					hi = mid
				else:
					lo = mid
			return origin + dir * hi
		prev = t
		t += stride
	return null

func _build(m: Dictionary) -> bool:
	var h: Dictionary = m["heights"]
	var values: PackedFloat32Array = assets.heights(m)
	if values.is_empty():
		return false
	var color: Texture2D = assets.texture(m, "color")
	var normal: Texture2D = assets.texture(m, "normal", false)
	if color == null or normal == null:
		return false
	heights = values
	grid = Vector2i(int(h["width"]), int(h["height"]))
	step = map_size.x / (grid.x - 1)
	var material := ShaderMaterial.new()
	material.shader = preload("res://view/terrain.gdshader")
	material.set_shader_parameter("color_tex", color)
	material.set_shader_parameter("normal_tex", normal)
	material.set_shader_parameter("map_size", map_size)
	material.set_shader_parameter("normal_size", Vector2(grid))
	var occlusion: Texture2D = assets.texture(m, "occlusion", false) if m.has("occlusion") else null
	material.set_shader_parameter("occlusion_tex", occlusion)
	material.set_shader_parameter("has_occlusion", occlusion != null)
	relief = Node3D.new()
	add_child(relief)
	var cells := Vector2i(grid.x - 1, grid.y - 1)
	for cz in range(0, cells.y, CHUNK):
		for cx in range(0, cells.x, CHUNK):
			var node := MeshInstance3D.new()
			node.mesh = _chunk(cx, cz, mini(CHUNK, cells.x - cx), mini(CHUNK, cells.y - cz))
			node.material_override = material
			relief.add_child(node)
	var rim := MeshInstance3D.new()
	rim.mesh = _rim()
	rim.material_override = material
	relief.add_child(rim)
	var decor := Decor.new()
	relief.add_child(decor)
	decor.setup(self, color)
	return true

func _chunk(cx: int, cz: int, w: int, d: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	verts.resize((w + 1) * (d + 1))
	normals.resize(verts.size())
	var k := 0
	for z in d + 1:
		var row := (cz + z) * grid.x + cx
		for x in w + 1:
			verts[k] = Vector3((cx + x) * step, heights[row + x], (cz + z) * step)
			normals[k] = Vector3.UP
			k += 1
	var index := PackedInt32Array()
	index.resize(w * d * 6)
	k = 0
	for z in d:
		for x in w:
			var a := z * (w + 1) + x
			var b := a + w + 1
			for v in [a, a + 1, b, a + 1, b + 1, b]:
				index[k] = v
				k += 1
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

# Rand des Kometen: Ringe um die Karte (Ecken gerundet), die nach aussen gekruemmt abfallen und
# unregelmaessig ausfransen, unten zu einer Spitze geschlossen. Ring 0 liegt genau auf dem Kartenrand.
func _rim() -> ArrayMesh:
	var loop := []  # [Gitterpunkt, Normale nach aussen]
	var sides := [[Vector2i(0, 0), Vector2i(1, 0), grid.x - 1, Vector2(0, -1)],
		[Vector2i(grid.x - 1, 0), Vector2i(0, 1), grid.y - 1, Vector2(1, 0)],
		[Vector2i(grid.x - 1, grid.y - 1), Vector2i(-1, 0), grid.x - 1, Vector2(0, 1)],
		[Vector2i(0, grid.y - 1), Vector2i(0, -1), grid.y - 1, Vector2(-1, 0)]]
	for i in sides.size():
		var side: Array = sides[i]
		for k in side[2]:
			loop.append([side[0] + side[1] * k, side[3]])
		# Ecke: gleicher Punkt, Normale dreht um 90 Grad.
		var corner: Vector2i = side[0] + side[1] * side[2]
		var a: Vector2 = side[3]
		var b: Vector2 = sides[(i + 1) % 4][3]
		for j in 9:
			var t := j / 8.0
			loop.append([corner, a.slerp(b, t).normalized()])
	var n := loop.size()
	var edge_h := PackedFloat32Array()
	edge_h.resize(n)
	for i in n:
		var g: Vector2i = loop[i][0]
		edge_h[i] = heights[g.y * grid.x + g.x]
	var smooth_h := PackedFloat32Array()
	smooth_h.resize(n)
	for i in n:
		var sum := 0.0
		for j in range(-24, 25):
			sum += edge_h[(i + j + n) % n]
		smooth_h[i] = sum / 49.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 4711
	var phases := []
	for _k in 6:
		phases.append(rng.randf() * TAU)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in RIM_RINGS + 1:
		var f := float(r) / RIM_RINGS
		for i in n:
			var g: Vector2i = loop[i][0]
			var normal: Vector2 = loop[i][1]
			var s := float(i) / n * TAU
			var wobble := 0.0
			for k in phases.size():
				wobble += sin(s * (3 + k * 5) + phases[k]) / (1.0 + k)
			var reach := RIM_WIDTH * pow(f, 1.4) * (1.0 + 0.28 * wobble)
			var drop := RIM_DROP * pow(f, 2.2) * (1.0 + 0.2 * wobble)
			var rough := (sin(s * 61.0 + r * 1.7) + sin(s * 23.0 - r * 2.3)) * 22.0 * f
			var h := lerpf(edge_h[i], smooth_h[i], minf(1.0, f * 4.0)) - drop + rough
			var p := Vector2(g.x * step, g.y * step) + normal * reach
			st.set_uv(Vector2(f, 0))
			st.add_vertex(Vector3(p.x, h, p.y))
	var bottom := (RIM_RINGS + 1) * n
	st.set_uv(Vector2(1, 1))
	st.add_vertex(Vector3(map_size.x / 2.0, -RIM_DROP * 2.6, map_size.y / 2.0))
	for r in RIM_RINGS:
		for i in n:
			var a := r * n + i
			var b := r * n + (i + 1) % n
			var c := a + n
			var d := b + n
			for v in [a, c, b, b, c, d]:
				st.add_index(v)
	var last := RIM_RINGS * n
	for i in n:
		for v in [last + i, bottom, last + (i + 1) % n]:
			st.add_index(v)
	st.generate_normals()
	return st.commit()

# Licht und Himmel nach SMD; Karten mit VoidWater liegen im All.
func _map_look(light: Dictionary) -> void:
	var dir := _vec(light.get("SunDir"), Vector3(1, 0.7, 2)).normalized()
	sun.look_at_from_position(Vector3.ZERO, -dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.FORWARD)
	sun.light_color = _color(light.get("UnitSunColor"), Color(0.9, 0.8, 0.8)).lightened(0.15)
	sun.light_energy = 1.6
	var nebula := _color(light.get("SkyColor"), Color(0.45, 0.1, 0.6))
	fill.look_at_from_position(Vector3.ZERO, Vector3(dir.x, -0.35, dir.z).normalized(), Vector3.UP)
	fill.light_color = nebula.lerp(Color(0.55, 0.7, 1.0), 0.55)
	fill.light_energy = 0.35
	fill.light_specular = 0.6
	var sky_material := ShaderMaterial.new()
	sky_material.shader = preload("res://view/space_sky.gdshader")
	sky_material.set_shader_parameter("nebula_a", _color(light.get("SkyColor"), Color(0.45, 0.1, 0.6)))
	sky_material.set_shader_parameter("nebula_b", _color(light.get("CloudColor"), Color(0.85, 0.6, 0.8)))
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = _color(light.get("GroundAmbientColor"), Color(0.75, 0.75, 0.75)).darkened(0.1)
	environment.ambient_light_energy = 0.45
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	var fog := _color(light.get("FogColor"), Color(0.7, 0.6, 0.6))
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	# Dunst in den Farben von Nebel und Himmel: Tiefe nach hinten, Ferne nicht flach.
	environment.fog_light_color = fog.lerp(nebula, 0.35).darkened(0.45)
	environment.fog_depth_begin = 1800.0
	environment.fog_depth_end = 11000.0
	environment.fog_depth_curve = 1.6
	environment.fog_density = 0.6
	environment.fog_sky_affect = 0.0
	_post()

func _classic_look() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.16, 0.27, 0.45)
	sky_material.sky_horizon_color = Color(0.62, 0.66, 0.7)
	sky_material.ground_horizon_color = Color(0.32, 0.34, 0.36)
	sky_material.ground_bottom_color = Color(0.06, 0.07, 0.08)
	var sky := Sky.new()
	sky.sky_material = sky_material
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.75
	environment.fog_enabled = false
	sun.rotation_degrees = Vector3(-48, 38, 0)
	sun.light_color = Color(1.0, 0.93, 0.82)
	sun.light_energy = 1.35
	fill.light_energy = 0.0
	_post()

# Nachbearbeitung: Tonemapping, Bloom auf Leuchtteilen, Umgebungsverdeckung (nur Forward+).
func _post() -> void:
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.tonemap_exposure = 1.05
	environment.glow_enabled = true
	environment.glow_intensity = 0.55
	environment.glow_strength = 1.0
	environment.glow_bloom = 0.0
	environment.glow_hdr_threshold = 1.5
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	environment.ssao_enabled = true
	environment.ssao_radius = 6.0
	environment.ssao_intensity = 1.6
	environment.adjustment_enabled = true
	environment.adjustment_contrast = 1.06
	environment.adjustment_saturation = 1.08

static func _vec(v, fallback: Vector3) -> Vector3:
	if v is Array and v.size() >= 3 and v.all(func(c): return c is float or c is int):
		return Vector3(v[0], v[1], v[2])
	return fallback

static func _color(v, fallback: Color) -> Color:
	var c := _vec(v, Vector3(fallback.r, fallback.g, fallback.b))
	return Color(clampf(c.x, 0, 1), clampf(c.y, 0, 1), clampf(c.z, 0, 1))
