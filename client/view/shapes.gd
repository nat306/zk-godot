extends RefCounted
# Bausteine fuer die Darstellung: Materialien, Primitive, Ringe. Je Ergebnis einmal erzeugt.

static var cache := {}

static func solid(color: Color, metallic := 0.0, roughness := 0.8) -> StandardMaterial3D:
	var key := "solid %s %.2f %.2f" % [color.to_html(), metallic, roughness]
	if not cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.metallic = metallic
		m.roughness = roughness
		# Feine Oberflaeche (Guss/Buerstung) und Randlicht, damit Platzhalter zu den Modellen passen.
		m.normal_enabled = true
		m.normal_texture = surface_noise()
		m.normal_scale = 0.35
		m.uv1_triplanar = true
		m.uv1_scale = Vector3.ONE * 0.08
		m.rim_enabled = true
		m.rim = 0.3
		m.rim_tint = 0.6
		if metallic < 0.4:
			m.clearcoat_enabled = true
			m.clearcoat = 0.5
			m.clearcoat_roughness = 0.25
		cache[key] = m
	return cache[key]

static func glow(color: Color, alpha := 1.0) -> StandardMaterial3D:
	var key := "glow %s %.2f" % [color.to_html(), alpha]
	if not cache.has(key):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.albedo_color = Color(color, alpha)
		if alpha < 1.0:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		cache[key] = m
	return cache[key]

static func instance(mesh: Mesh, material: Material = null, shadow := false) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	if not shadow:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node

# Flacher Ring in der XZ-Ebene aus "parts" Boegen, jeder fuellt "fill" seines Anteils.
static func ring(inner: float, outer: float, parts := 1, fill := 1.0) -> ArrayMesh:
	var key := "ring %.2f %.2f %d %.2f" % [inner, outer, parts, fill]
	if cache.has(key):
		return cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := int(ceil(48.0 / parts))
	for part in parts:
		for i in steps:
			var a := TAU / parts * (part + fill * i / steps)
			var b := TAU / parts * (part + fill * (i + 1) / steps)
			var va := Vector3(cos(a), 0, sin(a))
			var vb := Vector3(cos(b), 0, sin(b))
			for v in [va * inner, va * outer, vb * outer, va * inner, vb * outer, vb * inner]:
				st.add_vertex(v)
	cache[key] = st.commit()
	return cache[key]

static func box(x: float, y: float, z: float) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = Vector3(x, y, z)
	return m

static func cylinder(radius: float, height: float, top := -1.0, sides := 12) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.bottom_radius = radius
	m.top_radius = radius if top < 0.0 else top
	m.height = height
	m.radial_segments = sides
	m.rings = 1
	return m

# parts: [Material, Mesh, Position, Drehung in Grad]; je Material entsteht eine Flaeche.
static func merge(parts: Array) -> ArrayMesh:
	var tools := {}
	for part in parts:
		if not tools.has(part[0]):
			tools[part[0]] = SurfaceTool.new()
		var rotation: Vector3 = part[3] if part.size() > 3 else Vector3.ZERO
		var basis := Basis.from_euler(rotation * (PI / 180.0))
		(tools[part[0]] as SurfaceTool).append_from(part[1], 0, Transform3D(basis, part[2]))
	var mesh := ArrayMesh.new()
	for material in tools:
		(tools[material] as SurfaceTool).commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)
	return mesh

static func surface_noise() -> Texture2D:
	if not cache.has("surface noise"):
		var noise := FastNoiseLite.new()
		noise.frequency = 0.08
		noise.fractal_octaves = 3
		var tex := NoiseTexture2D.new()
		tex.width = 256
		tex.height = 256
		tex.seamless = true
		tex.as_normal_map = true
		tex.bump_strength = 4.0
		tex.noise = noise
		cache["surface noise"] = tex
	return cache["surface noise"]
