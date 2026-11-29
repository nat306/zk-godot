extends Control
# The banner: radiation sign and text, centred at the top or, if huge, in the middle of the screen.

const Style := preload("res://widgets/shared/style.gd")
const TEXT := "Nuclear Launch Detected"
const COLOURS := [Color(1.0, 0.2, 0.0), Color(0.9, 0.6, 0.1)]
const OUTLINES := [Color(0.3, 0.1, 0.0), Color(0.25, 0.15, 0.0)]
const TOP := 109.0  # ZK: the offset below the economy panel

var font_size := 32
var lift := 0.0
var huge := false
var shade := 0

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false

func configure(opacity: float, size_points: int, y_offset: float, in_middle: bool) -> void:
	modulate.a = opacity
	font_size = size_points
	lift = y_offset
	huge = in_middle
	queue_redraw()

func flash(bright: bool) -> void:
	shade = 1 if bright else 0
	queue_redraw()

# Where the banner is drawn.
func banner() -> Rect2:
	var wide := Style.text_width(TEXT, font_size, true) + font_size * 1.4
	var high := font_size * 1.4
	var y := (size.y - high) / 2.0 if huge else lift + TOP
	return Rect2(Vector2((size.x - wide) / 2.0, y).floor(), Vector2(wide, high))

func _draw() -> void:
	var box := banner()
	var colour: Color = COLOURS[shade]
	var mid := box.position + Vector2(font_size * 0.6, box.size.y / 2.0)
	var radius := font_size * 0.45
	draw_circle(mid, radius * 1.15, OUTLINES[shade])
	for i in 3:
		var from := TAU / 3.0 * i - PI / 2.0 - PI / 6.0
		draw_arc(mid, radius * 0.6, from, from + PI / 3.0, 12, colour, radius * 0.7, true)
	draw_circle(mid, radius * 0.17, colour)
	var at := box.position + Vector2(font_size * 1.35, box.size.y / 2.0 + font_size * 0.36)
	draw_string_outline(Style.bold_font(), at, TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size,
		maxi(4, font_size / 6), OUTLINES[shade])
	Style.text(self, at, TEXT, font_size, colour, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
