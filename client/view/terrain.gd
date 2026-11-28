extends Node3D
# Gelaende, Himmel und Licht. Mit Kartendaten aus assets-extern: Hoehenfeld in Bloecken, Farbtextur,
# Verdeckung, Licht und Himmel nach SMD, Felskante rund um den Kometen, Metallvorkommen, Gestein und
# Brocken im All; Detailtexturen kommen aus ground_detail.gd.
# Ohne: flache Flaeche wie bisher (Rueckfall).

const Decor := preload("res://view/decor.gd")
const GroundDetail := preload("res://view/ground_detail.gd")
const GroundLayers := preload("res://view/ground_layers.gd")
const Graphics := preload("res://view/graphics.gd")
const CHUNK := 64        # Felder je Block und Achse
const MAX_SPOTS := 128   # as in terrain.gdshader (matchmaker maps have up to 82 spots)
# Profil der Felskante vom Kartenrand nach unten: [Versatz nach aussen, Tiefe, Zerklueftung] in Elmos.
const RIM_PROFILE := [[0.0, 0.0, 0.0], [20.0, 4.0, 3.0], [46.0, 18.0, 8.0], [58.0, 52.0, 14.0], [96.0, 68.0, 18.0],
	[108.0, 120.0, 22.0], [150.0, 140.0, 24.0], [156.0, 215.0, 34.0], [118.0, 262.0, 30.0], [126.0, 330.0, 36.0],
	[60.0, 430.0, 52.0], [-80.0, 550.0, 70.0], [-340.0, 690.0, 90.0], [-720.0, 790.0, 90.0]]
const RIM_BOTTOM := 1000.0

var assets: RefCounted
var environment: Environment
var sun: DirectionalLight3D
var fill: DirectionalLight3D
var flat: MeshInstance3D
var relief: Node3D = null
var surface: ShaderMaterial = null  # Material des gezeigten Bodens (Ringe, range_rings.gd)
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
	surface = ShaderMaterial.new()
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
	surface = flat.material_override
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
	# Textured ground from medium upwards; low and installations without the layers keep the procedural one.
	var layers := GroundLayers.textures(assets.root) if Graphics.tier() > 0 else {}
	if layers.is_empty():
		material.shader = preload("res://view/terrain.gdshader")
	else:
		material.shader = preload("res://view/terrain_pbr.gdshader")
		var light: Dictionary = m.get("light") if m.get("light") is Dictionary else {}
		var towards := _sun_dir(light)
		layers = layers.duplicate()  # the cached dictionary stays as loaded
		layers["sun_flat"] = Vector2(towards.x, towards.z).normalized()
	for key in layers:
		material.set_shader_parameter(key, layers[key])
	material.set_shader_parameter("color_tex", color)
	material.set_shader_parameter("normal_tex", normal)
	material.set_shader_parameter("map_size", map_size)
	material.set_shader_parameter("normal_size", Vector2(grid))
	var occlusion: Texture2D = assets.texture(m, "occlusion", false) if m.has("occlusion") else null
	material.set_shader_parameter("occlusion_tex", occlusion)
	material.set_shader_parameter("has_occlusion", occlusion != null)
	var spots := _spots(m.get("spots"))
	material.set_shader_parameter("spot_count", spots.size())
	if not spots.is_empty():
		material.set_shader_parameter("spots", spots)
	var detail := GroundDetail.textures()
	for key in detail:
		material.set_shader_parameter(key, detail[key])
	relief = Node3D.new()
	add_child(relief)
	var cells := Vector2i(grid.x - 1, grid.y - 1)
	for cz in range(0, cells.y, CHUNK):
		for cx in range(0, cells.x, CHUNK):
			var node := MeshInstance3D.new()
			node.mesh = _chunk(cx, cz, mini(CHUNK, cells.x - cx), mini(CHUNK, cells.y - cz))
			node.material_override = material
			relief.add_child(node)
	surface = material
	var rim := MeshInstance3D.new()
	rim.mesh = _rim()
	var rock: ShaderMaterial = material.duplicate()
	rock.set_shader_parameter("rim", true)
	rim.material_override = rock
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

# Rand des Kometen: Felskante entlang des Kartenrands (Ecken gerundet) mit Simsen, die nach unten
# zerklueftet einzieht und unten geschlossen ist. Ring 0 liegt genau auf dem Kartenrand. UV.x = Anteil im Profil.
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
	var noise := FastNoiseLite.new()
	noise.seed = 4711
	noise.frequency = 1.0 / 150.0
	noise.fractal_octaves = 4
	var rings := []
	for r in RIM_PROFILE.size():
		var step_of: Array = RIM_PROFILE[r]
		var ring := PackedVector3Array()
		ring.resize(n)
		for i in n:
			var g: Vector2i = loop[i][0]
			var normal: Vector2 = loop[i][1]
			var p := Vector2(g.x * step, g.y * step) + normal * float(step_of[0])
			var h := lerpf(edge_h[i], smooth_h[i], minf(1.0, r / 4.0)) - float(step_of[1])
			var jag: float = step_of[2]
			# Grobe Pfeiler und Rinnen (senkrecht gestreckt) und feine Bruchstuecke.
			var big := noise.get_noise_3d(p.x, h * 0.35, p.y)
			var small := noise.get_noise_3d(p.x * 3.7 + 900.0, h * 3.0, p.y * 3.7)
			p += normal * (big * 1.8 + small * 0.8) * jag
			h += noise.get_noise_3d(p.x * 1.9, h + 500.0, p.y * 1.9) * jag * 0.6
			ring[i] = Vector3(p.x, h, p.y)
		rings.append(ring)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)  # kantige Bruchflaechen
	var bottom := Vector3(map_size.x / 2.0, -RIM_BOTTOM, map_size.y / 2.0)
	var last := RIM_PROFILE.size() - 1
	for r in last:
		var top: PackedVector3Array = rings[r]
		var low: PackedVector3Array = rings[r + 1]
		var f0 := Vector2(float(r) / last, 0.0)
		var f1 := Vector2(float(r + 1) / last, 0.0)
		for i in n:
			var j := (i + 1) % n
			for v in [[top[i], f0], [low[i], f1], [top[j], f0], [top[j], f0], [low[i], f1], [low[j], f1]]:
				st.set_uv(v[1])
				st.add_vertex(v[0])
	for i in n:
		for v in [rings[last][i], bottom, rings[last][(i + 1) % n]]:
			st.set_uv(Vector2(1, 0))
			st.add_vertex(v)
	st.generate_normals()
	return st.commit()

# Metallvorkommen aus dem Manifest (tools/zk_assets/spots.py) als (x, z, Radius, 0); Unpassendes entfaellt.
func _spots(v) -> PackedVector4Array:
	var out := PackedVector4Array()
	if v is Array:
		for s in v:
			if out.size() < MAX_SPOTS and s is Array and s.size() == 3 \
					and s.all(func(c): return (c is float or c is int) and is_finite(c)) \
					and s[0] >= 0 and s[0] <= map_size.x and s[1] >= 0 and s[1] <= map_size.y and s[2] >= 4 and s[2] <= 128:
				out.append(Vector4(s[0], s[1], s[2], 0.0))
	return out

# Licht und Himmel nach SMD; Karten mit VoidWater liegen im All.
# Grading on top of it: a low, near-neutral key light, cool shadows, nebula coloured back light and haze.
func _map_look(light: Dictionary) -> void:
	set_sun(_sun_dir(light), _color(light.get("UnitSunColor"), Color(0.9, 0.8, 0.8)).lerp(Color(1.0, 0.95, 0.9), 0.85))
	sun.light_energy = 2.0
	sun.light_angular_distance = Graphics.pick(0.0, 0.0, 0.0, 0.8)  # soft penumbra for stills
	var nebula := _color(light.get("SkyColor"), Color(0.45, 0.1, 0.6))
	fill.light_color = nebula.lerp(Color(0.4, 0.62, 1.0), 0.65)
	fill.light_energy = 0.42
	fill.light_specular = 0.8
	var sky_material := ShaderMaterial.new()
	sky_material.shader = preload("res://view/space_sky.gdshader")
	sky_material.set_shader_parameter("nebula_a", _color(light.get("SkyColor"), Color(0.45, 0.1, 0.6)))
	sky_material.set_shader_parameter("nebula_b", _color(light.get("CloudColor"), Color(0.85, 0.6, 0.8)))
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	# Aufhellung etwas neutraler als die SMD-Werte: Schattenseiten bleiben lesbar statt rotbraun zu versinken.
	environment.ambient_light_color = _color(light.get("GroundAmbientColor"), Color(0.75, 0.75, 0.75)).lerp(
		Color(0.54, 0.57, 0.64), 0.85)
	environment.ambient_light_energy = 0.55
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	var fog := _color(light.get("FogColor"), Color(0.7, 0.6, 0.6))
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	# Dunst in den Farben von Nebel und Himmel: Tiefe nach hinten, Ferne nicht flach.
	environment.fog_light_color = fog.lerp(nebula, 0.5).darkened(0.35)
	environment.fog_sun_scatter = 0.25
	environment.fog_depth_begin = 1800.0
	environment.fog_depth_end = 11000.0
	environment.fog_depth_curve = 1.4
	environment.fog_density = 0.55
	environment.fog_sky_affect = 0.0
	_post()

# Direction towards the sun and its colour (shots.gd turns it for single pictures).
func set_sun(towards: Vector3, color: Color) -> void:
	var dir := towards.normalized()
	sun.look_at_from_position(Vector3.ZERO, -dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.FORWARD)
	sun.light_color = color
	fill.look_at_from_position(Vector3.ZERO, Vector3(dir.x, -0.35, dir.z).normalized(), Vector3.UP)
	if surface != null and surface.shader == preload("res://view/terrain_pbr.gdshader"):
		var flat_dir := Vector2(dir.x, dir.z).normalized()
		surface.set_shader_parameter("sun_flat", flat_dir)

static func _sun_dir(light: Dictionary) -> Vector3:
	return _vec(light.get("SunDir"), Vector3(1, 0.7, 2)).normalized()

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

# Post processing: tone mapping and bloom on emissive parts; ambient occlusion, indirect light and
# reflections exist in Forward+ only. The expensive parts depend on the graphics tier (graphics.gd).
func _post() -> void:
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_exposure = 0.98
	environment.tonemap_white = 8.0
	environment.glow_enabled = Graphics.tier() > 0
	environment.glow_intensity = 0.42
	environment.glow_strength = 0.95
	environment.glow_bloom = 0.0
	environment.glow_hdr_threshold = 1.25
	environment.glow_hdr_scale = 1.6
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	for level in 7:
		environment.set_glow_level(level, [0.6, 0.8, 0.55, 0.35, 0.25, 0.12, 0.0][level])
	environment.ssao_enabled = Graphics.tier() >= 2
	environment.ssao_radius = 14.0
	environment.ssao_intensity = 2.4
	environment.ssao_power = 1.4
	environment.ssao_light_affect = 0.15
	environment.ssil_enabled = Graphics.tier() == 3
	environment.ssil_radius = 40.0
	environment.ssil_intensity = 1.4
	environment.ssr_enabled = Graphics.tier() == 3
	environment.ssr_max_steps = 96
	environment.adjustment_enabled = true
	environment.adjustment_contrast = 1.07
	environment.adjustment_saturation = 1.02

static func _vec(v, fallback: Vector3) -> Vector3:
	if v is Array and v.size() >= 3 and v.all(func(c): return c is float or c is int):
		return Vector3(v[0], v[1], v[2])
	return fallback

static func _color(v, fallback: Color) -> Color:
	var c := _vec(v, Vector3(fallback.r, fallback.g, fallback.b))
	return Color(clampf(c.x, 0, 1), clampf(c.y, 0, 1), clampf(c.z, 0, 1))
