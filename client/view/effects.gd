extends Node3D
# Muendungsblitze, Einschlaege (Groesse aus aoe, Farbe aus der Waffe) und Zerstoerung. Rein darstellend.

const Shapes := preload("res://view/shapes.gd")
const MAX_ACTIVE := 160

var items := []  # {"node", "age", "life", "from", "to"}
var spawned := {"muzzle": 0, "impact": 0, "destroyed": 0}  # Zaehler (Tests)
var flash: SphereMesh

func _init() -> void:
	flash = SphereMesh.new()
	flash.radius = 1.0
	flash.height = 2.0
	flash.radial_segments = 12
	flash.rings = 6

func muzzle(at: Vector3, color: Color, scale_far: float) -> void:
	spawned["muzzle"] += 1
	_add(flash, Shapes.glow(color.lightened(0.5) * 3.0, 0.95), at, 0.14, 7.0 * scale_far, 2.0 * scale_far)
	_add(flash, Shapes.glow(color * 1.6, 0.35), at, 0.18, 13.0 * scale_far, 5.0 * scale_far)

func impact(at: Vector3, color: Color, aoe: float, scale_far: float) -> void:
	spawned["impact"] += 1
	var size := clampf(aoe * 0.8, 14.0, 130.0) * scale_far
	_add(flash, Shapes.glow(color.lightened(0.35) * 2.6, 0.9), at, 0.22, size * 0.55, size * 0.1)
	_add(Shapes.ring(0.82, 1.0), Shapes.glow(color * 2.0, 0.75), at + Vector3(0, 2.0, 0), 0.45, size * 0.3, size * 1.2)

func destroyed(at: Vector3, scale_far: float) -> void:
	spawned["destroyed"] += 1
	var color := Color(1.0, 0.55, 0.15)
	_add(flash, Shapes.glow(Color(1.0, 0.85, 0.5) * 3.0, 0.95), at + Vector3(0, 18, 0), 0.4, 14.0 * scale_far, 46.0 * scale_far)
	_add(flash, Shapes.glow(color * 1.5, 0.4), at + Vector3(0, 22, 0), 0.8, 24.0 * scale_far, 62.0 * scale_far)
	_add(Shapes.ring(0.86, 1.0), Shapes.glow(color * 2.0, 0.7), at + Vector3(0, 3, 0), 0.7, 20.0 * scale_far, 110.0 * scale_far)

func _add(mesh: Mesh, material: Material, at: Vector3, life: float, from: float, to: float) -> void:
	if items.size() >= MAX_ACTIVE:
		items.pop_front()["node"].queue_free()
	var node := Shapes.instance(mesh, material)
	node.position = at
	node.scale = Vector3.ONE * from
	add_child(node)
	items.append({"node": node, "age": 0.0, "life": life, "from": from, "to": to})

func animate(delta: float) -> void:
	delta = minf(delta, 0.05)  # auch bei Rucklern einige Bilder sichtbar
	for i in range(items.size() - 1, -1, -1):
		var e: Dictionary = items[i]
		e["age"] += delta
		var t: float = e["age"] / e["life"]
		if t >= 1.0:
			e["node"].queue_free()
			items.remove_at(i)
			continue
		e["node"].scale = Vector3.ONE * lerpf(e["from"], e["to"], 1.0 - (1.0 - t) * (1.0 - t))
		e["node"].transparency = t * t
