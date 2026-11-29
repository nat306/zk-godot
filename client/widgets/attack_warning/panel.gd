extends Control
# The warning line below the economy bar: triangle, unit name and the jump key. A click jumps there.

signal pressed

const Style := preload("res://widgets/shared/style.gd")
const FONT := 15
const HEIGHT := 28.0
const TOP := 118.0

var text := ""
var key := ""
var since := 0

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	visible = false

func warn(line: String, jump_key: String) -> void:
	text = line
	key = jump_key
	since = Time.get_ticks_msec()
	var wide := Style.text_width(text, FONT, true) + 44.0
	if key != "":
		wide += Style.text_width(key, FONT) + 12.0
	offset_left = -wide / 2.0
	offset_right = wide / 2.0
	offset_top = TOP
	offset_bottom = TOP + HEIGHT
	tooltip_text = "Show on the map"
	visible = true
	queue_redraw()

func clear() -> void:
	visible = false

func expire(before: int) -> void:
	if visible and since < before:
		clear()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		pressed.emit()

func _draw() -> void:
	Style.box(self, Rect2(Vector2.ZERO, size), Style.PANEL, 6, Style.BAD)
	var mid := Vector2(18.0, size.y / 2.0)
	draw_colored_polygon(PackedVector2Array([mid + Vector2(0, -8), mid + Vector2(9, 7), mid + Vector2(-9, 7)]),
		Style.BAD)
	draw_rect(Rect2(mid + Vector2(-1, -3), Vector2(2, 5)), Style.PANEL)
	draw_rect(Rect2(mid + Vector2(-1, 4), Vector2(2, 2)), Style.PANEL)
	Style.text(self, Vector2(34.0, 19.0), text, FONT, Style.TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	if key != "":
		Style.text(self, Vector2(size.x - Style.text_width(key, FONT) - 10.0, 19.0), key, FONT, Style.KEY)
