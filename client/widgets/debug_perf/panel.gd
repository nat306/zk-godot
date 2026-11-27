extends Control
# Zeichnet die kleine Anzeige oben links.

const Style := preload("res://widgets/shared/style.gd")

var text := "– FPS"

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = Vector2(8, 8)
	size = Vector2(150, 30)
	visible = false

func show_text(fresh: String) -> void:
	text = fresh
	queue_redraw()

func _draw() -> void:
	Style.panel(self, Rect2(Vector2.ZERO, size))
	Style.text(self, Vector2(12, 20), text, 12, Style.TEXT, HORIZONTAL_ALIGNMENT_LEFT, size.x - 16)
