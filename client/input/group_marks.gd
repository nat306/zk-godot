extends Control
# Nummer der Kontrollgruppe als kleine Marke unter jeder eigenen Einheit (wie ZK unit_auto_group.lua, DrawWorld).

const Style := preload("res://widgets/shared/style.gd")
const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const SIZE := Vector2(13, 15)
const FONT_SIZE := 11

var state: WorldState
var view: WorldView
var marks: Array = []  # [{"id", "number", "at" (linke obere Ecke)}] des letzten Bildes

func _init(world: WorldState, world_view: WorldView) -> void:
	state = world
	view = world_view
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _process(_delta: float) -> void:
	var fresh := _collect()
	if fresh != marks:
		marks = fresh
		queue_redraw()

func _collect() -> Array:
	var out := []
	var screen := get_viewport_rect()
	for id in state.units:
		var unit: Dictionary = state.units[id]
		if not unit.has("group") or unit["visibility"] != "own":
			continue
		var foot := view.ground(unit["pos"])
		if view.camera.is_position_behind(foot):
			continue
		var at := (view.camera.unproject_position(foot) + Vector2(-SIZE.x / 2.0, 4.0)).round()
		if screen.has_point(at):
			out.append({"id": id, "number": unit["group"], "at": at})
	return out

func _draw() -> void:
	var font := get_theme_default_font()
	for mark in marks:
		var rect := Rect2(mark["at"], SIZE)
		draw_rect(rect, Color(0.05, 0.07, 0.09, 0.78))
		draw_rect(rect, Color(Style.ACCENT, 0.9), false, 1.0)
		draw_string(font, mark["at"] + Vector2(0, SIZE.y - 3.5), str(mark["number"]),
			HORIZONTAL_ALIGNMENT_CENTER, SIZE.x, FONT_SIZE, Color.WHITE)
