extends RefCounted
# Baustelle: ersetzt die Materialien eines Einheitenmodells durch den Nanoframe-Shader und gibt sie zurueck.
# Ein Material je Teamfarbe fuer alle Baustellen; je Teil nur Bauhoehe und Fortschritt.

const SHADER := preload("res://view/nanoframe.gdshader")
const NANO := Color(0.35, 1.0, 0.78)  # Nanostrahl-Gruentuerkis, auch Baubalken

static var materials := {}  # Teamfarbe -> ShaderMaterial

static func material(team: Color) -> ShaderMaterial:
	if not materials.has(team):
		var m := ShaderMaterial.new()
		m.shader = SHADER
		m.set_shader_parameter("tint", team.lerp(NANO, 0.4))
		materials[team] = m
	return materials[team]

# Hoehe des Modells ueber seinem Ursprung (nur Teile mit Netz).
static func height(model: Node3D) -> float:
	var top := 0.0
	for n in model.find_children("*", "MeshInstance3D", true, false):
		var part := n as MeshInstance3D
		if part.mesh == null:
			continue
		var to_model := part.transform
		var parent := part.get_parent()
		while parent != model:
			to_model = (parent as Node3D).transform * to_model
			parent = parent.get_parent()
		top = maxf(top, (model.transform * (to_model * part.get_aabb())).end.y)
	return maxf(top, 1.0)

# Liefert den vorigen Stand je Teil fuer restore().
static func apply(model: Node3D, team: Color) -> Array:
	var saved := []
	var shared := material(team)
	for n in model.find_children("*", "MeshInstance3D", true, false):
		var part := n as MeshInstance3D
		saved.append([part, part.material_override, part.cast_shadow])
		part.material_override = shared
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return saved

static func show_progress(saved: Array, ground: float, tall: float, progress: float) -> void:
	for entry in saved:
		var part: MeshInstance3D = entry[0]
		part.set_instance_shader_parameter("level", ground + tall * progress)
		part.set_instance_shader_parameter("progress", progress)

static func restore(saved: Array) -> void:
	for entry in saved:
		var part: MeshInstance3D = entry[0]
		part.material_override = entry[1]
		part.cast_shadow = entry[2]
