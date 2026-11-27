extends Control
# Zeichnet die kleine Anzeige oben rechts unter der Statusanzeige; oben links liegt die Minimap.

const Style := preload("res://widgets/shared/style.gd")

var text := "– FPS"

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -158.0
	offset_right = -8.0
	offset_top = 48.0
	offset_bottom = 78.0
	visible = false

func show_text(fresh: String) -> void:
	text = fresh
	queue_redraw()

func _draw() -> void:
	Style.panel(self, Rect2(Vector2.ZERO, size))
	Style.text(self, Vector2(12, 20), text, 12, Style.TEXT, HORIZONTAL_ALIGNMENT_LEFT, size.x - 16)
