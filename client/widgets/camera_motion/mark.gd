extends Control
# Middle button scrolling: line from the anchor (red end) to the pointer (green end).

var shown := {}  # {"anchor", "pointer"}, empty: nothing

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)

func show_mark(next: Dictionary) -> void:
	if next != shown:
		shown = next
		queue_redraw()

func _draw() -> void:
	if shown.is_empty():
		return
	var anchor: Vector2 = shown["anchor"] - global_position
	var pointer: Vector2 = shown["pointer"] - global_position
	var near := Color(0.35, 1.0, 0.45)
	var far := Color(1.0, 0.35, 0.3)
	draw_polyline_colors(PackedVector2Array([anchor, pointer]), PackedColorArray([far, near]), 2.0, true)
	draw_arc(anchor, 7.0, 0.0, TAU, 24, far, 2.0, true)
	draw_circle(pointer, 4.0, near, true, -1.0, true)
