extends Control
# Overview icons: one icon per unit at its projected screen position, shown once the camera is far away.
# Commander: large star, mobile unit: diamond, building: square; units under construction are hollow.
#
# All icons of a rank are one MultiMesh (one draw call). The mesh holds every part an icon can have (fill,
# outline, commander dot, selection arc) with the triangles Godot's draw_colored_polygon, draw_polyline,
# draw_circle and draw_arc would make; per unit only the screen position, the team colour and two flags are
# written, unit_icons.gdshader colours the parts.

const UnitModel := preload("res://view/unit_model.gd")
const SHADER := preload("res://view/unit_icons.gdshader")
const EDGE := Color(0.02, 0.02, 0.04, 0.9)
const SELECTED := Color(0.85, 1.0, 1.0)
const REACH := 16.0  # farthest visible point from the middle, in icon pixels (commander star with selection arc)
# Parts of a mesh (UV.x), in drawing order within one icon.
enum Part { FILL, OUTLINE, DOT, ARC }
const MAKING_FLAG := 1  # under construction
const SELECTED_FLAG := 2
const STRIDE := 12  # floats per instance: 2D transform (8), custom data (team colour, flags)
const FEATHER := 1.25  # width of the antialiasing border of Godot's canvas lines
const ARC_POINTS := 32
const CIRCLE_SEGMENTS := 64

var world: Node3D = null  # WorldView
var strength := 0.0       # 0: invisible, 1: full overview
var batches: Array[MultiMesh] = []  # per rank
var instances := [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]  # their buffers
var _built_for := 0.0     # icon pixel size the meshes were built for

func _init() -> void:
	var shaded := ShaderMaterial.new()
	shaded.shader = SHADER
	shaded.set_shader_parameter("edge_color", EDGE)
	shaded.set_shader_parameter("selected_color", SELECTED)
	material = shaded

func _draw() -> void:
	if world == null or strength <= 0.01:
		return
	var unit_px := _unit_px()
	if unit_px != _built_for:
		_build(unit_px)
	(material as ShaderMaterial).set_shader_parameter("strength", strength)
	var selected := {}
	for id in world.state.selected:
		selected[id] = true
	var by_rank := _by_rank()
	for rank in 3:
		var list: Array = by_rank[rank]
		if list.is_empty():
			continue
		var mesh := batches[rank]
		var buffer: PackedFloat32Array = instances[rank]
		if list.size() > mesh.instance_count:
			mesh.instance_count = nearest_po2(list.size())
			buffer.resize(mesh.instance_count * STRIDE)
			for at in range(0, buffer.size(), STRIDE):
				buffer[at] = 1.0
				buffer[at + 5] = 1.0
		var i := 0
		for entry in list:
			var unit: Dictionary = world.state.units[entry[0]]
			var at: Vector2 = entry[1]
			var color := UnitModel.team_color(unit).lightened(0.2)
			buffer[i + 3] = at.x
			buffer[i + 7] = at.y
			buffer[i + 8] = color.r
			buffer[i + 9] = color.g
			buffer[i + 10] = color.b
			buffer[i + 11] = (MAKING_FLAG if unit.has("build") else 0) + (SELECTED_FLAG if selected.has(entry[0]) else 0)
			i += STRIDE
		instances[rank] = buffer
		mesh.buffer = buffer
		mesh.visible_instance_count = list.size()
		draw_multimesh(mesh, null)

# Icons to draw as [id, screen point], commanders last so that they lie on top.
# What does not reach into the picture is dropped: just in front of the camera plane the projection lies tens of
# thousands of pixels outside, where precision no longer suffices to draw it.
func placements() -> Array:
	var by_rank := _by_rank()
	return by_rank[0] + by_rank[1] + by_rank[2]

# The same, one list per rank, each in fixed order so that overlaps do not jump while panning.
func _by_rank() -> Array:
	var camera: Camera3D = world.camera
	var shown := get_viewport_rect().grow(REACH * _unit_px())
	var by_rank := [[], [], []]
	for id in world.views:
		if world.state.units[id]["visibility"] == "radar":
			continue  # the radar mark is drawn by health_bars.gd
		var view: Node3D = world.views[id]
		var middle: Vector3 = view.position + Vector3(0, view.radius * 0.5, 0)
		if camera.is_position_behind(middle):
			continue
		var at := camera.unproject_position(middle)
		if shown.has_point(at):
			by_rank[_rank(id)].append([id, at])
	return by_rank

func _unit_px() -> float:
	return get_viewport_rect().size.y / 720.0

# 0 building, 1 mobile, 2 commander.
func _rank(id: int) -> int:
	if String(world.state.units[id].get("defid", "")).begins_with("dyn"):
		return 2
	return 0 if world.views[id].building else 1

static func _shape(rank: int, r: float) -> PackedVector2Array:
	match rank:
		2:
			var star := PackedVector2Array()
			for i in 10:
				var angle := -PI / 2.0 + i * PI / 5.0
				star.append(Vector2.from_angle(angle) * r * (1.25 if i % 2 == 0 else 0.62))
			return star
		1:
			return PackedVector2Array([Vector2(0, -r * 1.15), Vector2(r, 0), Vector2(0, r * 1.15), Vector2(-r, 0)])
	var h := r * 0.82
	return PackedVector2Array([Vector2(-h, -h), Vector2(h, -h), Vector2(h, h), Vector2(-h, h)])

func _build(unit_px: float) -> void:
	_built_for = unit_px
	batches.clear()
	for rank in 3:
		var mesh := MultiMesh.new()
		mesh.use_custom_data = true
		mesh.mesh = _icon(rank, unit_px)
		# Screen coordinates: spares computing the bounds of all instances at every upload.
		mesh.custom_aabb = AABB(Vector3(-1e5, -1e5, -1.0), Vector3(2e5, 2e5, 2.0))
		batches.append(mesh)
		instances[rank] = PackedFloat32Array()

# One icon around (0, 0) as a triangle list; UV.x names the part, the vertex alpha is the antialiasing coverage.
static func _icon(rank: int, unit_px: float) -> ArrayMesh:
	var r := unit_px * (6.5 if rank == 2 else 4.2)
	var list := {"points": PackedVector2Array(), "parts": PackedVector2Array(), "colors": PackedColorArray()}
	var shape := _shape(rank, r)
	for index in Geometry2D.triangulate_polygon(shape):
		_vertex(list, shape[index], Part.FILL, 1.0)
	shape.append(shape[0])
	_ring(list, shape, unit_px * 1.3, Part.OUTLINE)
	if rank == 2:
		var dot := unit_px * 1.7
		for i in CIRCLE_SEGMENTS:
			for point in [Vector2.ZERO, Vector2.from_angle(i * TAU / CIRCLE_SEGMENTS) * dot,
					Vector2.from_angle((i + 1) * TAU / CIRCLE_SEGMENTS) * dot]:
				_vertex(list, point, Part.DOT, 1.0)
	var arc := PackedVector2Array()
	for i in ARC_POINTS:
		arc.append(Vector2.from_angle(i / (ARC_POINTS - 1.0) * TAU) * (r + unit_px * 3.5))
	_ring(list, arc, unit_px * 1.4, Part.ARC)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = list["points"]
	arrays[Mesh.ARRAY_TEX_UV] = list["parts"]
	arrays[Mesh.ARRAY_COLOR] = list["colors"]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

static func _vertex(list: Dictionary, point: Vector2, part: int, cover: float) -> void:
	list["points"].append(point)
	list["parts"].append(Vector2(part, 0))
	list["colors"].append(Color(1, 1, 1, cover))

# A closed antialiased line (last point equals the first), as RendererCanvasCull::canvas_item_add_polyline
# builds it: the core strip, then a feather strip on each side that fades out.
static func _ring(list: Dictionary, points: PackedVector2Array, width: float, part: int) -> void:
	# The feather widens the line, so the core is narrowed (canvas_item_get_compensated_antialiasing_width).
	var core := width - FEATHER * 0.5
	if width <= FEATHER * 2.0:
		core = width * 0.5
	elif width <= FEATHER * 4.0:
		core = remap(width, FEATHER * 2.0, FEATHER * 4.0, width * 0.5, core)
	var feather := FEATHER * minf(core, 1.0)
	var count := points.size()
	var first := (points[1] - points[0]).normalized()
	var last := (points[count - 1] - points[count - 2]).normalized()
	var strips := [[], [], []]  # core, left, right as [point, coverage]
	var before := Vector2.ZERO
	for i in count:
		var segment := before if i == count - 1 else (points[i + 1] - points[i]).normalized()
		if i == 0:
			before = last
		elif i == count - 1:
			before = first
		var offset := _miter(segment, before)
		var edge := offset * (core * 0.5)
		var border := offset * feather
		var at := points[i]
		strips[0].append_array([[at + edge, 1.0], [at - edge, 1.0]])
		strips[1].append_array([[at + edge, 1.0], [at + edge + border, 0.0]])
		strips[2].append_array([[at - edge, 1.0], [at - edge - border, 0.0]])
		before = segment
	for strip in strips:
		for i in strip.size() - 2:
			for corner in 3:
				_vertex(list, strip[i + corner][0], part, strip[i + corner][1])

# compute_polyline_edge_offset_clamped of the engine.
static func _miter(segment: Vector2, before: Vector2) -> Vector2:
	var bisector := (before * segment.length() - segment * before.length()).normalized()
	var length := 1.0
	var sine := sin(atan2(bisector.cross(before), bisector.dot(before)))
	if not is_zero_approx(sine) and not segment.is_equal_approx(before):
		length = clampf(1.0 / sine, -3.0, 3.0)
	else:
		bisector = segment.orthogonal()
	if bisector.is_zero_approx():
		bisector = segment.orthogonal()
	return bisector * length
