extends Node3D
# Eine dargestellte Einheit: Modell, Teamring, weiche Bewegung zwischen Snapshots.

const Shapes := preload("res://view/shapes.gd")
const UnitModel := preload("res://view/unit_model.gd")
const SNAPSHOT_INTERVAL := 0.1
const TELEPORT_DISTANCE := 600.0

var model: Node3D
var base: Node3D
var legs: Array
var from := Vector3.ZERO
var to := Vector3.ZERO
var t := 1.0
var heading := 0.0
var phase := 0.0
var stride := 0.0
var still := 0.0
var clock := 0.0

func setup(unit: Dictionary, start: Vector3) -> void:
	var built := UnitModel.build(unit)
	model = built["node"]
	legs = built["legs"]
	add_child(model)
	var size := UnitModel.SIZE
	base = Shapes.instance(Shapes.ring(size * 0.74, size * 0.84),
		Shapes.glow(UnitModel.team_color(unit).lightened(0.2), 0.85))
	base.position.y = 1.5
	add_child(base)
	position = start
	from = start
	to = start
	heading = float(unit.get("dir", 0.0))
	model.rotation.y = heading

func move_to(target: Vector3, dir: float) -> void:
	if position.distance_to(target) > TELEPORT_DISTANCE:
		position = target
	from = position
	to = target
	t = 0.0
	heading = dir

# In etwa einem Snapshot-Abstand vom gezeigten zum gemeldeten Stand.
func animate(delta: float, mark_scale: float) -> void:
	clock += delta
	t = minf(1.0, t + delta / SNAPSHOT_INTERVAL)
	var before := position
	position = from.lerp(to, t)
	var speed := before.distance_to(position) / maxf(delta, 0.001)
	still = 0.0 if speed > 5.0 else still + delta
	stride = move_toward(stride, 1.0 if still < 0.2 else 0.0, delta * 5.0)
	phase += delta * 11.0 * stride
	for i in legs.size():
		(legs[i] as Node3D).rotation.x = sin(phase + PI * i) * 0.5 * stride
	if legs.is_empty():
		model.position.y = sin(clock * 3.0) * 4.0
		model.rotation.y = clock
	else:
		model.position.y = absf(sin(phase)) * 2.5 * stride
		model.rotation.y = lerp_angle(model.rotation.y, heading, 1.0 - exp(-14.0 * delta))
	base.scale = Vector3(mark_scale, 1, mark_scale)
