extends RefCounted
# Aussehen einer Einheit (austauschbar): konvertiertes Modell aus assets-extern oder eigener Rueckfallkoerper.
# Blickrichtung +Z, Boden bei y = 0, Masse in Elmos. Liefert {"node": Node3D, "rig": Rig}.

const Shapes := preload("res://view/shapes.gd")
const TEAM_SHADER := preload("res://view/team_unit.gdshader")
const SIZE := 48.0  # Masse des eigenen Laeufers aus Primitiven (vor Skalierung)

static var meshes := {}     # Teamfarbe -> {"body": Mesh, "leg": Mesh}
static var materials := {}  # "defid farbe" -> ShaderMaterial

static func team_color(unit: Dictionary) -> Color:
	match unit.get("visibility", ""):
		"own":
			return Color(0.2, 0.55, 1.0)
		"ally":
			return Color(0.15, 0.8, 0.38)
		"enemy":
			# Gegnerteams bleiben unterscheidbar (Rottoene).
			return Color.from_hsv(fposmod(int(unit.get("team", 0)) * 0.07 - 0.07, 1.0), 0.85, 0.95)
	return Color(0.65, 0.68, 0.72)

static func build(unit: Dictionary, look: Dictionary, assets: RefCounted) -> Dictionary:
	var color := team_color(unit)
	match look["kind"]:
		"radar":
			return _radar(color)
		"model":
			var node: Node3D = assets.instance_model(look["model"])
			if node != null:
				_paint(node, look["model"], color, assets)
				var rig := PieceRig.new()
				rig.setup(node, look["pose"], look.get("building", false))
				return {"node": node, "rig": rig}
			if look.get("building", false):
				return _building(color, look["size"], "")
			return _walker_unit(color, look["radius"] / 18.0 * 0.42)
		"building":
			return _building(color, look["size"], look.get("style", ""))
		"commander":
			return _walker_unit(color, 0.66)
	return _walker_unit(color, look["radius"] / 18.0 * 0.42)

# Teamfarben-Material auf alle Flaechen des Modells.
static func _paint(node: Node, defid: String, color: Color, assets: RefCounted) -> void:
	var key := "%s %s" % [defid, color.to_html()]
	if not materials.has(key):
		var info: Dictionary = assets.model_info(defid)
		var m := ShaderMaterial.new()
		m.shader = TEAM_SHADER
		m.set_shader_parameter("color_tex", assets.texture(info, "color"))
		m.set_shader_parameter("other_tex", assets.texture(info, "other"))
		m.set_shader_parameter("detail_tex", assets.texture(info, "detail"))
		m.set_shader_parameter("team", color)
		materials[key] = m
	for child in node.find_children("*", "MeshInstance3D", true, false):
		(child as MeshInstance3D).material_override = materials[key]
		(child as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

static func _radar(color: Color) -> Dictionary:
	var node := Node3D.new()
	var shape := SphereMesh.new()
	shape.radius = 7.0
	shape.height = 14.0
	shape.radial_segments = 4
	shape.rings = 1
	var blip := Shapes.instance(shape, Shapes.glow(color.lightened(0.3), 0.7))
	blip.position.y = 18.0
	blip.scale = Vector3(0.8, 1.5, 0.8)
	node.add_child(blip)
	var rig := Rig.new()
	rig.float_node = blip
	return {"node": node, "rig": rig}

static func _walker_unit(color: Color, scale: float) -> Dictionary:
	var parts := _walker(color)
	var node := Node3D.new()
	var body := Node3D.new()
	body.scale = Vector3.ONE * scale
	node.add_child(body)
	body.add_child(Shapes.instance(parts["body"], null, true))
	var rig := Rig.new()
	rig.body = body
	rig.body_rest = body.position
	for side in [-1.0, 1.0]:
		var leg := Shapes.instance(parts["leg"], null, true)
		leg.position = Vector3(11.0 * side, 30.0, 0)
		body.add_child(leg)
		rig.legs.append(leg)
	return {"node": node, "rig": rig}

# Eigenes Gebaeude aus Primitiven: Fundament mit Teamstreifen, Baukoerper, Leuchten.
static func _building(color: Color, size: Vector2, style: String) -> Dictionary:
	var team := Shapes.solid(color, 0.3, 0.4)
	var steel := Shapes.solid(Color(0.42, 0.44, 0.48), 0.65, 0.38)
	var dark := Shapes.solid(Color(0.11, 0.12, 0.14), 0.5, 0.55)
	var light := Shapes.glow(color.lightened(0.55) * 2.2)
	var cells := Shapes.solid(Color(0.08, 0.14, 0.3), 0.85, 0.18)
	var w := size.x
	var d := size.y
	var parts := [
		[dark, Shapes.box(w, 4, d), Vector3(0, 2, 0)],
		[steel, Shapes.box(w * 0.92, 3, d * 0.92), Vector3(0, 5, 0)],
		[team, Shapes.box(w * 0.94, 1.2, 3), Vector3(0, 6.2, d * 0.44)],
		[team, Shapes.box(w * 0.94, 1.2, 3), Vector3(0, 6.2, -d * 0.44)],
	]
	match style:
		"extractor":
			parts += [[steel, Shapes.cylinder(w * 0.3, 18, w * 0.22, 8), Vector3(0, 15, 0)],
				[team, Shapes.cylinder(w * 0.24, 4, -1.0, 8), Vector3(0, 26, 0)],
				[light, Shapes.cylinder(w * 0.08, 10, -1.0, 8), Vector3(0, 32, 0)]]
		"solar":
			for i in 4:
				var a := i * 90.0
				var off := Vector3(sin(deg_to_rad(a)), 0, cos(deg_to_rad(a))) * w * 0.24
				parts.append([cells, Shapes.box(w * 0.3, 1.5, w * 0.42), off + Vector3(0, 14, 0), Vector3(-18, a, 0)])
			parts.append([steel, Shapes.cylinder(5, 14), Vector3(0, 10, 0)])
			parts.append([light, Shapes.box(4, 4, 4), Vector3(0, 19, 0)])
		"mast":
			parts += [[steel, Shapes.cylinder(2.5, 60, 1.2, 6), Vector3(0, 34, 0)],
				[team, Shapes.box(16, 2, 4), Vector3(0, 56, 0)], [light, Shapes.box(3, 3, 3), Vector3(0, 65, 0)]]
		_:
			var h := minf(w, d) * 0.42
			parts += [[steel, Shapes.box(w * 0.7, h, d * 0.62), Vector3(0, 6 + h / 2.0, -d * 0.08)],
				[dark, Shapes.box(w * 0.5, h * 0.7, 2), Vector3(0, 6 + h * 0.4, d * 0.23)],
				[team, Shapes.box(w * 0.72, 3, d * 0.64), Vector3(0, 6 + h + 1.5, -d * 0.08)],
				[steel, Shapes.cylinder(w * 0.08, h * 0.8), Vector3(w * 0.27, 6 + h * 1.2, -d * 0.25)],
				[light, Shapes.box(w * 0.4, 1.4, 1.4), Vector3(0, 6 + h * 0.85, d * 0.235)]]
			for sx in [-1.0, 1.0]:
				parts.append([light, Shapes.box(1.6, 1.6, 1.6), Vector3(sx * w * 0.43, 7.5, d * 0.43)])
	var node := Node3D.new()
	node.add_child(Shapes.instance(Shapes.merge(parts), null, true))
	return {"node": node, "rig": Rig.new()}

# Laufroboter aus Primitiven (Rueckfall fuer Einheiten ohne konvertiertes Modell).
static func _walker(color: Color) -> Dictionary:
	if meshes.has(color):
		return meshes[color]
	var team := Shapes.solid(color, 0.25, 0.45)
	var steel := Shapes.solid(Color(0.46, 0.49, 0.53), 0.55, 0.42)
	var dark := Shapes.solid(Color(0.13, 0.14, 0.16), 0.6, 0.5)
	var visor := Shapes.glow(Color(0.75, 0.98, 1.0) * 2.0)
	var body := Shapes.merge([
		[dark, Shapes.box(22, 8, 16), Vector3(0, 30, 0)],
		[dark, Shapes.cylinder(7, 6), Vector3(0, 36, 0)],
		[steel, Shapes.box(30, 20, 22), Vector3(0, 47, 0)],
		[team, Shapes.box(20, 13, 5), Vector3(0, 48, 11.5), Vector3(-10, 0, 0)],
		[team, Shapes.box(22, 3, 18), Vector3(0, 58, -1)],
		[dark, Shapes.box(22, 17, 9), Vector3(0, 49, -15)],
		[steel, Shapes.cylinder(3.5, 16), Vector3(-7, 55, -18)],
		[steel, Shapes.cylinder(3.5, 16), Vector3(7, 55, -18)],
		[steel, Shapes.box(13, 9, 13), Vector3(0, 63, 3)],
		[visor, Shapes.box(10, 2.6, 1.5), Vector3(0, 63.5, 10)],
		[dark, Shapes.cylinder(0.7, 16), Vector3(5, 73, -1)],
		[team, Shapes.box(13, 13, 21), Vector3(-22, 52, 0), Vector3(0, 0, 12)],
		[team, Shapes.box(13, 13, 21), Vector3(22, 52, 0), Vector3(0, 0, -12)],
		[steel, Shapes.box(8, 14, 9), Vector3(-23, 40, 0)],
		[steel, Shapes.box(8, 14, 9), Vector3(23, 40, 0)],
		[dark, Shapes.box(10, 10, 20), Vector3(24, 33, 6)],
		[steel, Shapes.cylinder(3.6, 24), Vector3(24, 33, 26), Vector3(90, 0, 0)],
		[dark, Shapes.cylinder(4.6, 5), Vector3(24, 33, 38), Vector3(90, 0, 0)],
		[dark, Shapes.box(9, 9, 14), Vector3(-23, 32, 4)],
		[team, Shapes.box(11, 4, 12), Vector3(-23, 38, 4)],
	])
	# Bein um die Huefte (Ursprung) schwenkbar.
	var leg := Shapes.merge([
		[dark, Shapes.cylinder(5, 9), Vector3(0, 0, 0), Vector3(0, 0, 90)],
		[steel, Shapes.box(8, 17, 10), Vector3(0, -7, 3), Vector3(-24, 0, 0)],
		[team, Shapes.box(10, 15, 9), Vector3(0, -19, 3), Vector3(18, 0, 0)],
		[dark, Shapes.box(13, 6, 21), Vector3(0, -27, 3)],
	])
	meshes[color] = {"body": body, "leg": leg}
	return meshes[color]


# Bewegung des eigenen Laeufers (Beine schwingen, Koerper wippt) und schwebender Radarpunkt.
class Rig:
	var legs := []
	var body: Node3D = null
	var body_rest := Vector3.ZERO
	var float_node: Node3D = null
	var cadence := 11.0

	# stride 0..1 (steht..laeuft), phase im Bogenmass, clock in Sekunden.
	func animate(stride: float, phase: float, clock: float) -> void:
		for i in legs.size():
			(legs[i] as Node3D).rotation.x = sin(phase + PI * i) * 0.5 * stride
		if body != null:
			body.position = body_rest + Vector3(0, absf(sin(phase)) * 1.2 * stride, 0)
		if float_node != null:
			float_node.position.y = 18.0 + sin(clock * 3.0) * 2.0
			float_node.rotation.y = clock


# Gangbild fuer konvertierte Modelle nach Teilnamen (thigh/leg/knee/foot, Seite l/r, vorn/hinten f/b).
class PieceRig extends Rig:
	var thighs := []  # [Node3D, Versatz]
	var knees := []
	var feet := []
	var base: Node3D = null
	var base_rest := Vector3.ZERO
	var head: Node3D = null
	var glows := []
	var pose := {}

	func setup(root: Node3D, values: Dictionary, building: bool) -> void:
		pose = values
		cadence = float(pose.get("cadence", 9.0))
		for n in root.find_children("*", "Node3D", true, false):
			var name := String(n.name).to_lower()
			var offset := _offset(name)
			if name.contains("thigh"):
				thighs.append([n, offset])
			elif name.contains("knee") or name.ends_with("_leg") or name.contains("shin"):
				knees.append([n, offset])
			elif name.contains("foot"):
				feet.append([n, offset])
			elif name == "base" and base == null and not building:
				base = n
				base_rest = n.position
			elif name == "head" or name == "turret":
				head = n
		_apply(0.0, 0.0, 0.0)

	# Zweibeiner: links 0, rechts PI. Vierbeiner: Diagonalpaare gleich.
	static func _offset(name: String) -> float:
		var left := name.begins_with("l")
		var back := name.length() > 1 and name[1] == "b"
		return (0.0 if left else PI) + (PI if back else 0.0)

	func animate(stride: float, phase: float, clock: float) -> void:
		_apply(stride, phase, clock)

	func _apply(stride: float, phase: float, clock: float) -> void:
		var swing := deg_to_rad(float(pose.get("swing", 26.0))) * stride
		var lift := deg_to_rad(float(pose.get("lift", 24.0))) * stride
		for t in thighs:
			(t[0] as Node3D).rotation.x = deg_to_rad(float(pose.get("thigh", 0.0))) + sin(phase + t[1]) * swing
		for k in knees:
			(k[0] as Node3D).rotation.x = deg_to_rad(float(pose.get("knee", 0.0))) - maxf(0.0, cos(phase + k[1])) * lift
		for f in feet:
			(f[0] as Node3D).rotation.x = deg_to_rad(float(pose.get("foot", 0.0))) - sin(phase + f[1]) * swing * 0.6
		if base != null:
			base.position = base_rest + Vector3(0, absf(sin(phase)) * float(pose.get("bob", 1.2)) * stride, 0)
			base.rotation.z = sin(phase) * deg_to_rad(float(pose.get("roll", 3.0))) * stride
		if head != null and not thighs.is_empty():
			# Im Stand sieht sich der Kopf langsam um.
			head.rotation.y = sin(clock * 0.45) * 0.45 * (1.0 - stride)
