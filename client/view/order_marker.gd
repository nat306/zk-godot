extends Node3D
# Zielmarker mit Linie von der Einheit zum Ziel.

const Shapes := preload("res://view/shapes.gd")
const SIZE := preload("res://view/unit_model.gd").SIZE

var ring: Node3D
var arrow: Node3D
var path: Node3D
var age := 0.0

func setup(point: Vector3) -> void:
	position = point
	var amber := Shapes.glow(Color(1.0, 0.76, 0.2))
	ring = Shapes.instance(Shapes.ring(SIZE * 0.5, SIZE * 0.68), amber)
	ring.position.y = 2.0
	ring.add_child(Shapes.instance(Shapes.ring(0.0, SIZE * 0.16), amber))
	arrow = Shapes.instance(Shapes.cylinder(0.0, 28.0, 15.0, 4), amber)
	path = Shapes.instance(Shapes.box(3.0, 0.5, 1.0), Shapes.glow(Color(1.0, 0.76, 0.2), 0.45))
	for child in [ring, arrow, path]:
		add_child(child)

func animate(delta: float, unit_at: Vector3, mark_scale: float) -> void:
	age += delta
	var spread := mark_scale * (1.0 + maxf(0.0, 0.35 - age) * 4.0)
	ring.scale = Vector3(spread, 1, spread)
	arrow.position.y = (38.0 + sin(age * 4.0) * 7.0) * mark_scale
	arrow.scale = Vector3.ONE * mark_scale
	arrow.rotation.y = age * 1.5
	var rest := unit_at.distance_to(position)
	var trim := SIZE * 1.2 * mark_scale
	var length := rest - trim - SIZE * 0.75 * mark_scale
	path.visible = length > 1.0
	if path.visible:
		var along := (position - unit_at) / rest
		path.position = unit_at + along * (trim + length / 2.0) - position + Vector3(0, 1.0, 0)
		path.rotation.y = atan2(along.x, along.z)
		path.scale = Vector3(mark_scale, 1, length)
