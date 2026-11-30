extends "res://widgets/shared/tile.gd"
# A tile with one line of text, for lists and category switches.

var label := ""

func _init(text := "", size_px := Vector2(52, 24)) -> void:
	super(size_px)
	label = text

func _draw() -> void:
	super()
	Style.text(self, Vector2(6, size.y * 0.5 + 4.5), label, 12, Style.TEXT if active else Style.DIM,
		HORIZONTAL_ALIGNMENT_CENTER, size.x - 12, active)
