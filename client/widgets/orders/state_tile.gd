extends "res://widgets/shared/tile.gd"
# Zustandsknopf: grosses Symbol, kurze Taste, darunter je Wert ein Punkt (der geltende leuchtet).
# Gemischte Auswahl: Symbol und Punkte gelb, nur der Wert der ersten Einheit gefuellt.

var value := 0
var states := 2
var mixed := false

func _init(size_px := Vector2(28, 33)) -> void:
	super(size_px)

func _draw() -> void:
	var all := Rect2(Vector2.ZERO, size)
	var lit := hover and not disabled
	var edge := Color(Style.ACCENT, 0.55) if lit else Color(Style.EDGE, Style.EDGE.a * 0.55)
	if mixed and glyph != null:  # the original picture is not recoloured: yellow border
		edge = Style.ENERGY
	Style.box(self, all, Style.TILE_HOVER if lit else Style.TILE, Style.TILE_RADIUS, edge)
	var color := Style.ENERGY if mixed else (Style.DIM if value == 0 or disabled else Style.TEXT)
	var middle := Vector2(size.x / 2.0, size.y * (0.52 if key != "" else 0.42))
	if glyph != null:
		# The picture shows the value itself (also "off"); grey only when disabled.
		# As large as the dots allow; with a key towards the lower right, the badge only covers its corner.
		var inset := 5.0 if key != "" else 2.0
		draw_texture_rect(glyph, fit(glyph, Rect2(inset, inset, size.x - inset - 2.0, size.y - inset - 7.0)), false,
			Style.OFF if disabled else (Color(1.18, 1.18, 1.18) if lit else Color.WHITE))
	else:
		Style.icon(self, icon, middle, size.x * 0.25, color)
	var step := minf(7.0, (size.x - 4.0) / states)
	var left := size.x / 2.0 - step * (states - 1) / 2.0
	for i in states:
		var at := Vector2(left + i * step, size.y - 4.5)
		var on := Style.ENERGY if mixed else Style.ACCENT
		draw_circle(at, 2.0, on if i == value else Style.TRACK)
	if key != "":
		if glyph != null:
			Style.box(self, Rect2(1, 1, maxf(11.0, Style.text_width(key, 9, true) + 5.0), 10), Style.BADGE, 3)
		Style.text(self, Vector2(3, 9), key, 9, Style.KEY, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
