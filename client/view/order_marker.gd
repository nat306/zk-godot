extends Node3D
# Zielmarker mit Pfadband ueber dem Gelaende von der Einheit zum Ziel.

const Shapes := preload("res://view/shapes.gd")

var terrain: Node3D = null  # height_at(x, z); ohne: Ebene y = 0
var ring: Node3D
var arrow: Node3D
var path: MeshInstance3D
var ribbon := ImmediateMesh.new()
var size := 18.0
var age := 0.0
var head := true  # Ziel mit Ring und Pfeil; false: nur der Weg (Gruppenbefehl, ein Ziel)
var origin = null  # Wegbeginn (voriges Ziel der Warteschlange) statt Einheit

const COLORS := {"move": Color(1.0, 0.76, 0.2), "fight": Color(1.0, 0.5, 0.15), "patrol": Color(0.4, 0.65, 1.0),
	"attack": Color(1.0, 0.22, 0.18), "repair": Color(0.3, 1.0, 0.5), "build": Color(0.4, 0.8, 1.0),
	"manualfire": Color(1.0, 1.0, 1.0), "airmanualfire": Color(1.0, 1.0, 1.0), "unloadunits": Color(1.0, 0.95, 0.25),
	"settarget": Color(1.0, 0.75, 0.0), "settargetcircle": Color(1.0, 0.75, 0.0), "jump": Color(0.2, 1.0, 0.2),
	"placebeacon": Color(0.5, 0.5, 1.0)}

func setup(point: Vector3, unit_radius: float, type := "move") -> void:
	position = point
	size = unit_radius
	var color: Color = COLORS.get(type, COLORS["move"])
	var amber := Shapes.glow(color * 1.8)
	ring = Shapes.instance(Shapes.ring(size * 0.9, size * 1.15), amber)
	ring.position.y = 2.0
	ring.add_child(Shapes.instance(Shapes.ring(0.0, size * 0.28), amber))
	arrow = Shapes.instance(Shapes.cylinder(0.0, 12.0, 6.5, 4), amber)
	path = MeshInstance3D.new()
	path.mesh = ribbon
	path.material_override = Shapes.glow(color * 1.3, 0.5)
	path.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child in [ring, arrow, path]:
		add_child(child)

func animate(delta: float, unit_at: Vector3, mark_scale: float) -> void:
	age += delta
	ring.visible = head
	arrow.visible = head
	if origin != null:
		unit_at = origin
	var spread := mark_scale * (1.0 + maxf(0.0, 0.35 - age) * 4.0)
	ring.scale = Vector3(spread, 1, spread)
	arrow.position.y = (size * 1.6 + sin(age * 4.0) * 3.0) * mark_scale
	arrow.scale = Vector3.ONE * mark_scale
	arrow.rotation.y = age * 1.5
	_draw_path(unit_at, mark_scale)

func _draw_path(unit_at: Vector3, mark_scale: float) -> void:
	ribbon.clear_surfaces()
	var flat := Vector2(position.x - unit_at.x, position.z - unit_at.z)
	var rest := flat.length()
	var start := size * 1.6 * mark_scale
	var stop := rest - size * 1.3 * mark_scale
	if stop - start < 2.0 or not visible:
		return
	var along := flat / rest
	var side := Vector3(-along.y, 0, along.x) * 1.6 * mark_scale
	var count := clampi(int((stop - start) / 12.0), 1, 200)
	ribbon.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in count + 1:
		var d := lerpf(start, stop, float(i) / count)
		var x := unit_at.x + along.x * d
		var z := unit_at.z + along.y * d
		var y: float = (terrain.height_at(x, z) if terrain != null else 0.0) + 1.5
		var p := Vector3(x, y, z) - position
		ribbon.surface_add_vertex(p - side)
		ribbon.surface_add_vertex(p + side)
	ribbon.surface_end()
