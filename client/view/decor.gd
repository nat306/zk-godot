extends Node3D
# Dekor zum Gelaende (eigene Formen, keine fremden Assets): Geroell und Felsbrocken je Kartenblock
# (MultiMesh, nur in der Naehe sichtbar) und schwebende Brocken im All um den Kometen.
# Rein darstellend: aendert weder Hoehen noch Auswahl.

const BLOCK := 512.0        # Elmos je Streublock
const PEBBLES := 900        # kleine Steine je Block
const STONES := 26          # mittlere Steine je Block
const BOULDERS := 5         # Felsbrocken je Block (bevorzugt an Haengen)
const ASTEROIDS := 46
const ROCK_SHADER := preload("res://view/rock.gdshader")

var terrain: Node3D

func setup(owner_terrain: Node3D, ground: Texture2D) -> void:
	terrain = owner_terrain
	var size: Vector2 = terrain.map_size
	var material := ShaderMaterial.new()
	material.shader = ROCK_SHADER
	material.set_shader_parameter("color_tex", ground)
	material.set_shader_parameter("map_size", size)
	var meshes := [_rock(0, 0.6, 11), _rock(1, 0.7, 23), _rock(2, 0.6, 37)]
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210
	var blocks := Vector2i(ceili(size.x / BLOCK), ceili(size.y / BLOCK))
	for bz in blocks.y:
		for bx in blocks.x:
			var origin := Vector2(bx, bz) * BLOCK
			_scatter(meshes[0], material, origin, PEBBLES, Vector2(0.35, 1.4), 0.0, 1000.0, rng, false)
			_scatter(meshes[1], material, origin, STONES, Vector2(1.8, 5.0), 0.0, 2600.0, rng, false)
			_scatter(meshes[2], material, origin, BOULDERS, Vector2(6.0, 16.0), 0.18, 5200.0, rng, true)
	_asteroids(meshes, size, rng)

# Streut count Steine in einen Block; Groesse zufaellig, Neigung des Bodens beachtet (min_slope fuer Brocken).
func _scatter(mesh: Mesh, material: Material, origin: Vector2, count: int, sizes: Vector2, min_slope: float,
		reach: float, rng: RandomNumberGenerator, cast: bool) -> void:
	var items := []
	var tries := count * 4
	while items.size() < count and tries > 0:
		tries -= 1
		var x := origin.x + rng.randf() * BLOCK
		var z := origin.y + rng.randf() * BLOCK
		if x > terrain.map_size.x or z > terrain.map_size.y:
			continue
		var h: float = terrain.height_at(x, z)
		var slope := absf(terrain.height_at(x + 8.0, z) - h) + absf(terrain.height_at(x, z + 8.0) - h)
		if min_slope > 0.0 and slope / 8.0 < min_slope and rng.randf() > 0.12:
			continue
		var s := lerpf(sizes.x, sizes.y, pow(rng.randf(), 2.2))
		var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.3, 0.3))
		basis = basis.scaled(Vector3(s, s * rng.randf_range(0.45, 0.8), s * rng.randf_range(0.8, 1.2)))
		items.append(Transform3D(basis, Vector3(x, h - s * 0.22, z)))
	if items.is_empty():
		return
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = mesh
	multi.instance_count = items.size()
	for i in items.size():
		multi.set_instance_transform(i, items[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = multi
	node.material_override = material
	node.visibility_range_end = reach
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)

# Brocken im All: ringsum ausserhalb des Kometenrands, unterschiedlich hoch, langsam taumelnd.
func _asteroids(meshes: Array, size: Vector2, rng: RandomNumberGenerator) -> void:
	var material := ShaderMaterial.new()
	material.shader = ROCK_SHADER
	material.set_shader_parameter("space", true)
	var centre := Vector3(size.x / 2.0, 0, size.y / 2.0)
	var radius := size.length() * 0.5
	for i in ASTEROIDS:
		var a := rng.randf() * TAU
		var d := radius + rng.randf_range(1400.0, 6500.0)
		var p := centre + Vector3(cos(a) * d * 1.15, rng.randf_range(-1800.0, 500.0), sin(a) * d * 0.9)
		var s := lerpf(25.0, 260.0, pow(rng.randf(), 2.5))
		var node := MeshInstance3D.new()
		node.mesh = meshes[rng.randi() % meshes.size()]
		node.material_override = material
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.position = p
		node.scale = Vector3(s, s * rng.randf_range(0.6, 1.0), s * rng.randf_range(0.7, 1.1))
		node.rotation = Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)
		node.set_meta("spin", Vector3(rng.randf_range(-0.05, 0.05), rng.randf_range(-0.08, 0.08), 0))
		add_child(node)

func _process(delta: float) -> void:
	for child in get_children():
		if child.has_meta("spin"):
			child.rotation += child.get_meta("spin") * delta

# Unregelmaessiger Stein: Ikosaeder, subdiv-mal unterteilt, Ecken zufaellig nach aussen/innen versetzt,
# Unterseite abgeflacht. Kantige Flaechen (flache Normalen) wirken wie gebrochenes Gestein.
static func _rock(subdiv: int, jag: float, seed: int) -> ArrayMesh:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var verts := [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	var faces := [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2],
		[10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11],
		[6, 2, 10], [8, 6, 7], [9, 8, 1]]
	for i in verts.size():
		verts[i] = (verts[i] as Vector3).normalized()
	for _s in subdiv:
		var mid := {}
		var next := []
		for f in faces:
			var m := []
			for e in [[f[0], f[1]], [f[1], f[2]], [f[2], f[0]]]:
				var key := "%d %d" % [mini(e[0], e[1]), maxi(e[0], e[1])]
				if not mid.has(key):
					verts.append(((verts[e[0]] as Vector3) + verts[e[1]]).normalized())
					mid[key] = verts.size() - 1
				m.append(mid[key])
			next += [[f[0], m[0], m[2]], [f[1], m[1], m[0]], [f[2], m[2], m[1]], [m[0], m[1], m[2]]]
		faces = next
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	for i in verts.size():
		var v: Vector3 = verts[i] * (1.0 + rng.randf_range(-jag, jag) * 0.5)
		v.y = maxf(v.y, -0.35)
		verts[i] = v
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if subdiv >= 2:  # grosse Brocken: weiche Normalen, wirken wie verwittertes Gestein
		for v in verts:
			st.add_vertex(v)
		for f in faces:
			for i in [f[0], f[2], f[1]]:
				st.add_index(i)
		st.generate_normals()
		return st.commit()
	for f in faces:
		var a: Vector3 = verts[f[0]]
		var b: Vector3 = verts[f[1]]
		var c: Vector3 = verts[f[2]]
		var n := (b - a).cross(c - a).normalized()
		for v in [a, c, b]:
			st.set_normal(n)
			st.add_vertex(v)
	return st.commit()
