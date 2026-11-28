extends MeshInstance3D
# Flat coloured lines on the ground, visible through hills (ZK draws them without depth test). Rebuilt only when
# the lines change.

const LIFT := 8.0   # elmos above the ground
const STEP := 48.0  # longest piece that follows the ground

var drawn: Array = []  # what is shown (tests): per line {"points" ([Vector2]), "colour", "width"}

func _init() -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = true
	material_override = material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# The next show_lines draws again, also for unchanged lines (new ground).
func forget() -> void:
	drawn = []
	mesh = null

static func line(points: Array, colour: Color, width := 8.0) -> Dictionary:
	return {"points": points, "colour": colour, "width": width}

static func ring(center: Vector2, radius: float, colour: Color, width := 8.0) -> Dictionary:
	var points := []
	for i in 33:
		points.append(center + Vector2.from_angle(TAU * i / 32.0) * radius)
	return line(points, colour, width)

# ground: Vector2 -> Vector3 terrain point.
func show_lines(lines: Array, ground: Callable) -> void:
	if lines == drawn:
		return
	drawn = lines
	mesh = null
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pieces := 0
	for entry in lines:
		var points: Array = entry["points"]
		for i in points.size() - 1:
			var from: Vector2 = points[i]
			var to: Vector2 = points[i + 1]
			var steps := ceili(from.distance_to(to) / STEP)
			var side: Vector2 = (to - from).orthogonal().normalized() * (entry["width"] / 2.0)
			for k in steps:
				var a := from.lerp(to, float(k) / steps)
				var b := from.lerp(to, float(k + 1) / steps)
				var corners := [a - side, a + side, b + side, b - side].map(
					func(at: Vector2): return ground.call(at) + Vector3(0, LIFT, 0))
				for index in [0, 1, 2, 0, 2, 3]:
					surface.set_color(entry["colour"])
					surface.add_vertex(corners[index])
				pieces += 1
	if pieces > 0:
		mesh = surface.commit()
