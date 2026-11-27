extends Node3D
# Jump preview as Zero-K draws it (LuaUI/Widgets/gui_jumpjets.lua): per jumper a parabola from its start to the
# aimed ground point and the range circle around the start. Green in range, dull red out of range, red from the
# point on where terrain blocks the way; the circle is orange where the start is only an estimate. Whether the
# target is free to stand on (structure, fog) is left to the game.

const IN_RANGE := Color(0.5, 1.0, 0.5)
const OUT_OF_RANGE := Color(0.8, 0.5, 0.5)
const BLOCKED := Color(1.0, 0.0, 0.0)
const RING := Color(1.0, 1.0, 0.5)
const ESTIMATE := Color(0.9, 0.5, 0.0)
const WALL_STEP := 0.015   # ZK CheckTerrainBlock
const WALL_MARGIN := 30.0
const ARC_STEPS := 60
const RING_STEPS := 90
const MANY := 50           # more jumpers: half the steps (ZK "quality")
const WIDTH := 1.8
const LIFT := 2.0

var world: Node3D = null  # world_view.gd
var arcs: Array = []      # shown: {"start", "target", "height", "range", "in_range", "blocked" (-1: free), "estimate"}
var mesh := ImmediateMesh.new()
var _shown := 0           # hash of what is drawn

func _init() -> void:
	var drawing := MeshInstance3D.new()
	drawing.mesh = mesh
	drawing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = true
	drawing.material_override = material
	add_child(drawing)
	visible = false

# Point of the arc at i (0 start, 1 target).
static func point(start: Vector3, target: Vector3, height: float, i: float) -> Vector3:
	return start.lerp(target, i) + Vector3(0, (1.0 - pow(2.0 * i - 1.0, 2.0)) * height, 0)

# First share of the way at which the ground (a Callable of x, z) stands in the arc, -1: free.
static func blocked_at(start: Vector3, target: Vector3, height: float, ground: Callable) -> float:
	var from := Vector3(start.x, maxf(start.y, ground.call(start.x, start.z)), start.z)
	for k in int(1.0 / WALL_STEP) + 1:
		var i := k * WALL_STEP
		var ahead := from.lerp(target, i + WALL_STEP)
		if ground.call(ahead.x, ahead.z) - WALL_MARGIN > point(from, target, height, i).y:
			return i
	return -1.0

# jumpers: [{"start", "range", "height", "estimate"}], target: ground point aimed at.
func show_arcs(jumpers: Array, target: Vector3, mark_scale: float) -> void:
	var wanted := [jumpers, target, mark_scale].hash()
	if visible and wanted == _shown:
		return
	_shown = wanted
	arcs.clear()
	mesh.clear_surfaces()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var share := 2 if jumpers.size() > MANY else 1
	var width := WIDTH * mark_scale
	for jumper in jumpers:
		var start: Vector3 = jumper["start"]
		var height: float = jumper["height"]
		var reach: float = jumper["range"]
		var arc := {"start": start, "target": target, "height": height, "range": reach,
			"in_range": Vector2(target.x - start.x, target.z - start.z).length() < reach,
			"blocked": blocked_at(start, target, height, world.terrain.height_at), "estimate": jumper["estimate"]}
		arcs.append(arc)
		var color := IN_RANGE if arc["in_range"] else OUT_OF_RANGE
		var steps := ARC_STEPS / share
		var last := start
		for k in range(1, steps + 1):
			var i := float(k) / steps
			var next := point(start, target, height, i)
			_segment(last, next, width, BLOCKED if arc["blocked"] >= 0.0 and i > arc["blocked"] else color)
			last = next
		var ring := ESTIMATE if arc["estimate"] else RING
		steps = RING_STEPS / share
		last = _rim(start, reach, 0.0)
		for k in range(1, steps + 1):
			var next := _rim(start, reach, TAU * k / steps)
			_segment(last, next, width * 0.7, ring)
			last = next
		# Under water: a dashed line up to sea level.
		if target.y < 0.0:
			var dashes := clampi(int(-target.y / 8.0), 1, 40)
			for k in dashes:
				_segment(Vector3(target.x, target.y * (1.0 - float(k) / dashes), target.z),
					Vector3(target.x, target.y * (1.0 - (k + 0.5) / dashes), target.z), width * 0.7, color)
	mesh.surface_end()
	visible = true

func clear() -> void:
	if not visible:
		return
	visible = false
	arcs.clear()
	mesh.clear_surfaces()

func _rim(center: Vector3, radius: float, angle: float) -> Vector3:
	var p: Vector3 = world.ground(center + Vector3(cos(angle), 0, sin(angle)) * radius)
	return p + Vector3(0, LIFT, 0)

func _segment(a: Vector3, b: Vector3, width: float, color: Color) -> void:
	var side := Vector3(a.z - b.z, 0, b.x - a.x)
	side = side.normalized() * width if side.length_squared() > 0.0001 else Vector3(width, 0, 0)
	for v in [a - side, a + side, b - side, a + side, b + side, b - side]:
		mesh.surface_set_color(color)
		mesh.surface_add_vertex(v)
