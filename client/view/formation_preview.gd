extends Node3D
# Vorschau einer gezogenen Befehlslinie: Band ueber dem Gelaende und je Zielpunkt ein Ring in Befehlsfarbe.

const Shapes := preload("res://view/shapes.gd")
const Formation := preload("res://input/formation.gd")
const OrderMarker := preload("res://view/order_marker.gd")
const WIDTH := 2.2
const STEP := 12.0
const LIFT := 3.0
const DOT := 10.0        # Aussenradius eines Zielrings
const MIN_DOT := 0.35    # kleinster Massstab dichter Ringe
const CIRCLE_STEPS := 64

var world: Node3D = null  # world_view.gd
var band := MeshInstance3D.new()
var ribbon := ImmediateMesh.new()
var dots := MultiMeshInstance3D.new()
var points: Array = []    # angezeigte Zielpunkte (Protokollkoordinaten)
var circle := {}          # angezeigter Flaechenbefehl: {"center", "radius"}, sonst leer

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

func show_line(line: Array, targets: Array, type: String, mark_scale: float) -> void:
	var color: Color = OrderMarker.COLORS.get(type, OrderMarker.COLORS["move"])
	band.material_override = Shapes.glow(color * 1.4, 0.75)
	dots.material_override = Shapes.glow(color * 1.8)
	points = targets
	circle = {}
	if dots.multimesh.instance_count != targets.size():
		dots.multimesh.instance_count = targets.size()
	# Bei dichten Zielen schrumpfen Ringe und Band, damit jeder Punkt einzeln bleibt.
	var spacing := Formation.length(line) / maxi(1, targets.size() - 1)
	var fit := clampf(spacing * 0.42 / (DOT * mark_scale), MIN_DOT, 1.0) if targets.size() > 1 else 1.0
	var dot := mark_scale * fit
	var size := Basis.from_scale(Vector3(dot, 1.0, dot))
	for i in targets.size():
		dots.multimesh.set_instance_transform(i, Transform3D(size, world.ground(targets[i]) + Vector3(0, LIFT, 0)))
	_draw(line, WIDTH * dot)
	visible = true

# Kreis eines gezogenen Flaechenbefehls: Rand ueber dem Gelaende, Ring in der Mitte.
func show_circle(center: Vector3, radius: float, type: String, mark_scale: float) -> void:
	var rim := range(CIRCLE_STEPS + 1).map(func(i):
		var angle: float = TAU * i / CIRCLE_STEPS
		return center + Vector3(cos(angle), 0, sin(angle)) * radius)
	show_line(rim, [center], type, mark_scale)
	circle = {"center": center, "radius": radius}

func clear() -> void:
	if not visible:
		return
	visible = false
	points = []
	circle = {}
	ribbon.clear_surfaces()

func _draw(line: Array, width: float) -> void:
	ribbon.clear_surfaces()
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
	ribbon.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in steps.size():
		var ahead: Vector3 = steps[mini(i + 1, steps.size() - 1)] - steps[maxi(i - 1, 0)]
		var side := Vector3(-ahead.z, 0, ahead.x).normalized() * width
		var p: Vector3 = steps[i] + Vector3(0, LIFT * 0.7, 0)
		ribbon.surface_add_vertex(p - side)
		ribbon.surface_add_vertex(p + side)
	ribbon.surface_end()
