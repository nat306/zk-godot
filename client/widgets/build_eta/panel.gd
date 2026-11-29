extends Control
# Draws the time chips over the units: a clock for a construction, a missile for a stockpile, then the time.

const Style := preload("res://widgets/shared/style.gd")
const BUILDING := Color(0.45, 1.0, 0.5)
const RECLAIMED := Color(1.0, 0.35, 0.3)
const UNKNOWN := Color(1.0, 0.88, 0.35)
const HEIGHT := 17.0
const FONT := 12

var chips: Array = []  # {"at" (screen), "text", "colour", "missile"}

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)

func show_chips(next: Array) -> void:
	if next != chips:
		chips = next
		queue_redraw()

func _draw() -> void:
	for chip in chips:
		var wide := Style.text_width(chip["text"], FONT, true) + 25.0
		var box := Rect2((chip["at"] - Vector2(wide / 2.0, HEIGHT)).floor(), Vector2(wide, HEIGHT))
		Style.box(self, box, Style.BADGE, 5)
		var colour: Color = chip["colour"]
		var mid := box.position + Vector2(10.0, HEIGHT / 2.0)
		if chip["missile"]:
			draw_colored_polygon(PackedVector2Array([mid + Vector2(0, -6), mid + Vector2(2.5, -2),
				mid + Vector2(2.5, 3), mid + Vector2(5, 6), mid + Vector2(-5, 6), mid + Vector2(-2.5, 3),
				mid + Vector2(-2.5, -2)]), colour)
		else:
			draw_arc(mid, 5.0, 0.0, TAU, 20, colour, 1.4, true)
			draw_polyline(PackedVector2Array([mid + Vector2(0, -3), mid, mid + Vector2(2.5, 1)]), colour, 1.4, true)
		Style.text(self, box.position + Vector2(19.0, 13.0), chip["text"], FONT, colour,
			HORIZONTAL_ALIGNMENT_LEFT, -1, true)
