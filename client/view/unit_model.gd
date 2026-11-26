extends RefCounted
# Aussehen einer Einheit (austauschbar): liefert Knoten und Beine, Blickrichtung +Z, Fuesse bei y = 0.

const Shapes := preload("res://view/shapes.gd")
const SIZE := 48.0

static var meshes := {}  # Teamfarbe -> {"body": Mesh, "leg": Mesh}

static func team_color(unit: Dictionary) -> Color:
	match unit.get("visibility", ""):
		"own":
			return Color(0.1, 0.42, 0.95)
		"ally":
			return Color(0.12, 0.72, 0.32)
		"enemy":
			# Gegnerteams bleiben unterscheidbar (Rottoene).
			return Color.from_hsv(fposmod(int(unit.get("team", 0)) * 0.07 - 0.07, 1.0), 0.85, 0.85)
	return Color(0.65, 0.68, 0.72)

# Liefert {"node": Node3D, "legs": Array}; ohne Beine (Radar) schwebt die Form.
static func build(unit: Dictionary) -> Dictionary:
	var color := team_color(unit)
	var node := Node3D.new()
	var legs := []
	if unit.get("visibility", "") == "radar":
		var shape := SphereMesh.new()
		shape.radius = SIZE * 0.35
		shape.height = SIZE * 0.7
		shape.radial_segments = 4
		shape.rings = 1
		var blip := Shapes.instance(shape, Shapes.glow(color, 0.6))
		blip.position.y = SIZE * 0.7
		blip.scale = Vector3(0.8, 1.5, 0.8)
		node.add_child(blip)
	else:
		var parts := _walker(color)
		node.add_child(Shapes.instance(parts["body"], null, true))
		for side in [-1.0, 1.0]:
			var leg := Shapes.instance(parts["leg"], null, true)
			leg.position = Vector3(11.0 * side, 30.0, 0)
			node.add_child(leg)
			legs.append(leg)
	return {"node": node, "legs": legs}

# Laufroboter aus Primitiven.
static func _walker(color: Color) -> Dictionary:
	if meshes.has(color):
		return meshes[color]
	var team := Shapes.solid(color, 0.25, 0.45)
	var steel := Shapes.solid(Color(0.46, 0.49, 0.53), 0.55, 0.42)
	var dark := Shapes.solid(Color(0.13, 0.14, 0.16), 0.6, 0.5)
	var visor := Shapes.glow(Color(0.75, 0.98, 1.0))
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
