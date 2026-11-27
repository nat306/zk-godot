extends MeshInstance3D
# Linien auf dem Gelaende: Rand der erlaubten Flaeche, Ringe an den empfohlenen Punkten, gruener Ring mit
# Mast an der bestaetigten Stelle. Ein Netz aus flachen Baendern, neu nur bei geaenderter Wahl.

const Style := preload("res://widgets/shared/style.gd")
const STEP := 64.0   # Elmos je Teilstueck, damit die Linie dem Gelaende folgt
const LIFT := 8.0    # Elmos ueber dem Boden
const EDGE := 20.0   # Linienbreite
const RING := 70.0
const MAST := 260.0

var drawn := {"edges": 0, "points": 0, "chosen": null}  # was das Netz zeigt (Tests)
var _ground: Callable

func _init() -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = true  # auch hinter Huegeln und im Gelaende sichtbar
	material_override = material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# data: api.state.startbox(); ground: Kartenstelle (x, z) -> Punkt auf dem Gelaende.
func show_choice(data: Dictionary, ground: Callable) -> void:
	_ground = ground
	drawn = {"edges": 0, "points": 0, "chosen": null}
	if not data["open"]:
		mesh = null
		return
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for polygon in data["boxes"]:
		for i in polygon.size():
			_line(surface, polygon[i], polygon[(i + 1) % polygon.size()], EDGE, Color(Style.ACCENT, 0.85))
			drawn["edges"] += 1
	for point in data["points"]:
		_ring(surface, point, RING, EDGE * 0.7, Color(Style.TEXT, 0.7))
		drawn["points"] += 1
	if data["chosen"] != null:
		var at: Vector2 = data["chosen"]
		_ring(surface, at, RING * 1.25, EDGE * 1.4, Color(Style.GOOD, 0.95))
		_ring(surface, at, RING * 0.3, EDGE, Color(Style.GOOD, 0.95))
		var foot: Vector3 = _ground.call(at)
		for side in [Vector3(EDGE * 0.4, 0, 0), Vector3(0, 0, EDGE * 0.4)]:
			_quad(surface, [foot - side, foot + side, foot + side + Vector3(0, MAST, 0),
				foot - side + Vector3(0, MAST, 0)], Color(Style.GOOD, 0.8))
		drawn["chosen"] = at
	var empty: bool = drawn["edges"] == 0 and drawn["points"] == 0 and drawn["chosen"] == null
	mesh = null if empty else surface.commit()

func _ring(surface: SurfaceTool, center: Vector2, radius: float, width: float, color: Color) -> void:
	for i in 32:
		var a := Vector2.from_angle(TAU * i / 32.0)
		var b := Vector2.from_angle(TAU * (i + 1) / 32.0)
		var corners := [a * (radius - width / 2.0), a * (radius + width / 2.0), b * (radius + width / 2.0),
			b * (radius - width / 2.0)].map(func(at: Vector2): return _ground.call(center + at) + Vector3(0, LIFT, 0))
		_quad(surface, corners, color)

func _line(surface: SurfaceTool, from: Vector2, to: Vector2, width: float, color: Color) -> void:
	var side := (to - from).orthogonal().normalized() * width / 2.0
	var parts := maxi(1, ceili(from.distance_to(to) / STEP))
	for i in parts:
		var a := from.lerp(to, i / float(parts))
		var b := from.lerp(to, (i + 1) / float(parts))
		var corners := [a - side, a + side, b + side, b - side].map(
			func(at: Vector2): return _ground.call(at) + Vector3(0, LIFT, 0))
		_quad(surface, corners, color)

func _quad(surface: SurfaceTool, corners: Array, color: Color) -> void:
	for i in [0, 1, 2, 0, 2, 3]:
		surface.set_color(color)
		surface.add_vertex(corners[i])
