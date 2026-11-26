extends Control
# Bildschirmanzeige ueber den Einheiten: Lebensbalken (beschaedigt oder ausgewaehlt), Baufortschritt,
# Radarkontakte als Marke in fester Groesse. Rein darstellend.

var world: Node3D = null  # world_view.gd
var clock := 0.0

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _process(delta: float) -> void:
	clock += delta
	queue_redraw()

static func health_color(hp: float) -> Color:
	return Color(0.95, 0.25, 0.2).lerp(Color(1.0, 0.8, 0.2), clampf(hp * 2.0, 0, 1)) if hp < 0.5 \
		else Color(1.0, 0.8, 0.2).lerp(Color(0.3, 0.92, 0.4), clampf(hp * 2.0 - 1.0, 0, 1))

func _draw() -> void:
	if world == null:
		return
	var camera: Camera3D = world.camera
	for id in world.views:
		var view: Node3D = world.views[id]
		var unit: Dictionary = world.state.units[id]
		if unit["visibility"] == "radar":
			var mid: Vector3 = view.position + Vector3(0, 18, 0)
			if not camera.is_position_behind(mid):
				var at := camera.unproject_position(mid)
				var r := 8.0 + 1.5 * sin(clock * 4.0 + id)
				draw_polyline(PackedVector2Array([at + Vector2(0, -r), at + Vector2(r, 0), at + Vector2(0, r),
					at + Vector2(-r, 0), at + Vector2(0, -r)]), Color(1.0, 0.42, 0.32, 0.95), 1.8, true)
				draw_circle(at, 2.0, Color(1.0, 0.42, 0.32))
			continue
		var chosen: bool = id in world.state.selected
		var hp: float = unit.get("hp", -1.0)
		var making := unit.has("build")
		if not (making or chosen or (hp >= 0.0 and hp < 0.999)):
			continue
		var top: Vector3 = view.position + Vector3(0, view.radius * 1.7 + 6.0, 0)
		if camera.is_position_behind(top):
			continue
		var at := camera.unproject_position(top)
		var side := camera.unproject_position(top + camera.global_basis.x * view.radius)
		var width := clampf(at.distance_to(side) * 1.6, 22.0, 84.0)
		var y := at.y
		if hp >= 0.0:
			_bar(Vector2(at.x - width / 2.0, y), width, hp, health_color(hp))
			y += 6.0
		if making:
			_bar(Vector2(at.x - width / 2.0, y), width, unit["build"], Color(0.35, 0.8, 1.0))

func _bar(at: Vector2, width: float, part: float, color: Color) -> void:
	draw_rect(Rect2(at - Vector2.ONE, Vector2(width + 2.0, 6.0)), Color(0.02, 0.03, 0.05, 0.82))
	draw_rect(Rect2(at, Vector2(width * part, 4.0)), color)
