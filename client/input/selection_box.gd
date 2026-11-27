extends Control
# Auswahlrahmen beim Ziehen.

const Style := preload("res://widgets/shared/style.gd")
var rect := Rect2()

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

func show_rect(r: Rect2) -> void:
	rect = r
	visible = true
	queue_redraw()

func hide_rect() -> void:
	visible = false

func _draw() -> void:
	draw_rect(rect, Color(Style.ACCENT, 0.12))
	draw_rect(rect, Color(Style.ACCENT, 0.95), false, 1.5)
