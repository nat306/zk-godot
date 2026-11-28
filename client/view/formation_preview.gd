extends Node3D
# Vorschau einer gezogenen Befehlslinie: Band ueber dem Gelaende und je Zielpunkt ein Ring in Befehlsfarbe.
# A dragged line is dashed and fades out after release (ZK "lineFadeRate").

const Shapes := preload("res://view/shapes.gd")
const Formation := preload("res://input/formation.gd")
const OrderMarker := preload("res://view/order_marker.gd")
const WIDTH := 2.2
const STEP := 12.0
const LIFT := 3.0
const DOT := 10.0        # Aussenradius eines Zielrings
const MIN_DOT := 0.35    # kleinster Massstab dichter Ringe
const RECT_STEPS := 16
const CIRCLE_STEPS := 64
const FADE_RATE := 2.0   # alpha per second after release
const ALPHA := 0.75

var world: Node3D = null  # world_view.gd
var band := MeshInstance3D.new()
var ribbon := ImmediateMesh.new()
var dots := MultiMeshInstance3D.new()
var points: Array = []    # angezeigte Zielpunkte (Protokollkoordinaten)
var circle := {}          # angezeigter Flaechenbefehl: {"center", "radius"}, sonst leer
var fading: Array = []    # released lines still fading: MeshInstance3D (children of world)
var _shown := {}          # what release() has to redraw: "line", "width", "color", "dashed"

func _init() -> void:
	band.mesh = ribbon
	band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dots.multimesh = MultiMesh.new()
	dots.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	dots.multimesh.mesh = Shapes.merge([[Shapes.glow(Color.WHITE), Shapes.ring(7.0, DOT), Vector3.ZERO],
		[Shapes.glow(Color.WHITE), Shapes.ring(0.0, 3.5), Vector3.ZERO]])
	dots.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(band)
	add_child(dots)
	visible = false

# style: "line" (draw the band), "width" and "dot" (factors), "dashed".
func show_line(line: Array, targets: Array, type: String, mark_scale: float, style := {}) -> void:
	var color: Color = OrderMarker.COLORS.get(type, OrderMarker.COLORS["move"])
	band.material_override = Shapes.glow(color * 1.4, ALPHA)
	dots.material_override = Shapes.glow(color * 1.8)
	points = targets
	circle = {}
	if dots.multimesh.instance_count != targets.size():
		dots.multimesh.instance_count = targets.size()
	# Bei dichten Zielen schrumpfen Ringe und Band, damit jeder Punkt einzeln bleibt.
	var spacing := Formation.length(line) / maxi(1, targets.size() - 1)
	var fit := clampf(spacing * 0.42 / (DOT * mark_scale), MIN_DOT, 1.0) if targets.size() > 1 else 1.0
	var dot: float = mark_scale * fit * style.get("dot", 1.0)
	var size := Basis.from_scale(Vector3(dot, 1.0, dot))
	for i in targets.size():
		dots.multimesh.set_instance_transform(i, Transform3D(size, world.ground(targets[i]) + Vector3(0, LIFT, 0)))
	band.visible = style.get("line", true)
	_shown = {"line": line.duplicate(), "width": WIDTH * mark_scale * fit * style.get("width", 1.0),
		"color": color, "dashed": style.get("dashed", false)} if band.visible else {}
	if band.visible:
		_draw(ribbon, line, WIDTH * mark_scale * fit * style.get("width", 1.0), style.get("dashed", false))
	else:
		ribbon.clear_surfaces()
	visible = true

# Outline of a dragged rectangle command over the terrain.
func show_rect(from: Vector3, to: Vector3, type: String, mark_scale: float) -> void:
	var corners := [from, Vector3(to.x, from.y, from.z), to, Vector3(from.x, to.y, to.z), from]
	var rim := []
	for i in 4:
		for step in RECT_STEPS:
			rim.append(corners[i].lerp(corners[i + 1], float(step) / RECT_STEPS))
	rim.append(from)
	show_line(rim, [], type, mark_scale)

# Kreis eines gezogenen Flaechenbefehls: Rand ueber dem Gelaende, Ring in der Mitte.
func show_circle(center: Vector3, radius: float, type: String, mark_scale: float) -> void:
	var rim := range(CIRCLE_STEPS + 1).map(func(i):
		var angle: float = TAU * i / CIRCLE_STEPS
		return center + Vector3(cos(angle), 0, sin(angle)) * radius)
	show_line(rim, [center], type, mark_scale)
	circle = {"center": center, "radius": radius}

# Leaves a fading copy of the shown line behind; the preview itself is cleared by clear().
func release() -> void:
	if not visible or _shown.is_empty() or world == null:
		return
	var mesh := ImmediateMesh.new()
	_draw(mesh, _shown["line"], _shown["width"], _shown["dashed"])
	var ghost := MeshInstance3D.new()
	ghost.mesh = mesh
	var material: StandardMaterial3D = Shapes.glow(_shown["color"] * 1.4, ALPHA).duplicate()
	ghost.material_override = material
	ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(ghost)
	fading.append(ghost)
	_shown = {}

func _process(delta: float) -> void:
	for ghost in fading.duplicate():
		var material: StandardMaterial3D = ghost.material_override
		material.albedo_color.a -= FADE_RATE * delta
		if material.albedo_color.a <= 0.0:
			fading.erase(ghost)
			ghost.queue_free()

func clear() -> void:
	if not visible:
		return
	visible = false
	points = []
	circle = {}
	ribbon.clear_surfaces()

# Terrain following band; dashed: two of three steps are drawn.
func _draw(mesh: ImmediateMesh, line: Array, width: float, dashed: bool) -> void:
	mesh.clear_surfaces()
	var steps := []  # dem Gelaende folgend unterteilt
	for i in range(1, line.size()):
		var a: Vector3 = line[i - 1]
		var b: Vector3 = line[i]
		var count := maxi(1, int(a.distance_to(b) / STEP))
		for k in count:
			steps.append(world.ground(a.lerp(b, float(k) / count)))
	if steps.is_empty():
		return
	steps.append(world.ground(line[-1]))
	var edge := []  # [left, right] per step
	for i in steps.size():
		var ahead: Vector3 = steps[mini(i + 1, steps.size() - 1)] - steps[maxi(i - 1, 0)]
		var side := Vector3(-ahead.z, 0, ahead.x).normalized() * width
		var p: Vector3 = steps[i] + Vector3(0, LIFT * 0.7, 0)
		edge.append([p - side, p + side])
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(1, edge.size()):
		if dashed and i % 3 == 0:
			continue
		for v in [edge[i - 1][0], edge[i - 1][1], edge[i][0], edge[i - 1][1], edge[i][1], edge[i][0]]:
			mesh.surface_add_vertex(v)
	mesh.surface_end()
