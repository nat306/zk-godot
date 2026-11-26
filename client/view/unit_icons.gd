extends Control
# Einheitensymbole fuer weite Kamera: feste Bildschirmgroesse in Teamfarbe mit dunklem Rand, damit Einheiten
# in der Uebersicht sichtbar bleiben. Raute: bewegliche Einheit, Quadrat: Gebaeude, grosser Stern: Kommandant;
# hohl (nur Rand in Teamfarbe): im Bau.
# Rein darstellend; die Auswahl bleibt bei world_view.pick_own.

const UnitModel := preload("res://view/unit_model.gd")
const EDGE := Color(0.02, 0.02, 0.04, 0.9)

var world: Node3D = null  # world_view.gd
var strength := 0.0       # 0 unsichtbar, 1 voll

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _draw() -> void:
	if world == null or strength <= 0.01:
		return
	var camera: Camera3D = world.camera
	var unit_px := get_viewport_rect().size.y / 720.0
	# Kommandanten zuletzt, damit sie obenauf liegen.
	var ids: Array = world.views.keys()
	ids.sort_custom(func(a, b): return _rank(a) < _rank(b))
	for id in ids:
		var view: Node3D = world.views[id]
		var middle: Vector3 = view.position + Vector3(0, view.radius * 0.5, 0)
		if camera.is_position_behind(middle):
			continue
		var at := camera.unproject_position(middle)
		var unit: Dictionary = world.state.units[id]
		if unit["visibility"] == "radar":
			continue  # Radarmarke zeichnet health_bars.gd
		var color: Color = UnitModel.team_color(unit)
		color = color.lightened(0.2)
		color.a = strength
		var edge := Color(EDGE, EDGE.a * strength)
		var rank := _rank(id)
		var r := unit_px * (6.5 if rank == 2 else 4.2)
		var shape := _shape(rank, r)
		for i in shape.size():
			shape[i] += at
		var making := unit.has("build")
		draw_colored_polygon(shape, edge if making else color)
		shape.append(shape[0])
		draw_polyline(shape, color if making else edge, unit_px * 1.3, true)
		if rank == 2:
			draw_circle(at, unit_px * 1.7, Color(1, 1, 1, strength))
		if id in world.state.selected:
			draw_arc(at, r + unit_px * 3.5, 0.0, TAU, 32, Color(0.85, 1.0, 1.0, strength), unit_px * 1.4, true)

# 0 Gebaeude, 1 beweglich, 2 Kommandant.
func _rank(id: int) -> int:
	if String(world.state.units[id].get("defid", "")).begins_with("dyn"):
		return 2
	return 0 if world.views[id].building else 1

static func _shape(rank: int, r: float) -> PackedVector2Array:
	match rank:
		0:
			var h := r * 0.82
			return PackedVector2Array([Vector2(-h, -h), Vector2(h, -h), Vector2(h, h), Vector2(-h, h)])
		2:
			var star := PackedVector2Array()
			for i in 10:
				var a := TAU * i / 10.0 - PI / 2.0
				star.append(Vector2(cos(a), sin(a)) * (r * 1.25 if i % 2 == 0 else r * 0.62))
			return star
	return PackedVector2Array([Vector2(0, -r * 1.15), Vector2(r, 0), Vector2(0, r * 1.15), Vector2(-r, 0)])
