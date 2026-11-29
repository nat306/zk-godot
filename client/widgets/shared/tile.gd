extends Control
# Kachel (Befehl, Reiter, Einheitentyp): Symbol oder Modellbild, Anzahl, Kosten, Fortschritt, Lebensbalken.

signal clicked(button: int, event: InputEventMouseButton)
signal dragged(at: Vector2)  # the pointer moved with the left button held since the press on this tile
signal released             # the left button was let go

const Style := preload("res://widgets/shared/style.gd")
const Health := preload("res://widgets/shared/health.gd")

var icon := ""
var picture: Texture2D = null
var glyph: Texture2D = null  # original icon, replaces icon
var short := ""      # Kuerzel ohne Bild
var key := ""        # Tastenkuerzel
var tint := Style.TEXT
var active := false
var disabled := false  # grau, ohne Hervorhebung
var count := 0
var cost := 0
var progress := -1.0
var health := -1.0
var hover := false

func _init(size_px := Vector2(52, 52)) -> void:
	custom_minimum_size = size_px
	size = size_px
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mouse_entered.connect(func(): _hovered(true))
	mouse_exited.connect(func(): _hovered(false))

func _hovered(on: bool) -> void:
	hover = on
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		accept_event()
		clicked.emit(event.button_index, event)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		released.emit()
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		dragged.emit(get_global_transform() * event.position)

func _draw() -> void:
	var all := Rect2(Vector2.ZERO, size)
	var lit := hover and not disabled
	var fill := Style.TILE_ACTIVE if active else (Style.TILE_HOVER if lit else Style.TILE)
	var edge := Color(Style.ACCENT, 0.55) if lit else Color(Style.EDGE, Style.EDGE.a * 0.55)
	Style.box(self, all, fill, Style.TILE_RADIUS, edge)
	var shade := Style.OFF if disabled else (Color(1.18, 1.18, 1.18) if lit else Color.WHITE)
	if glyph != null:
		# With a key slightly smaller and towards the lower right, so the key stays readable.
		var inner := all.grow(-3.0) if key == "" else Rect2(7, 8, size.x - 10, size.y - 10)
		draw_texture_rect(glyph, fit(glyph, inner), false, shade)
	elif icon != "":
		var middle := size / 2.0 + (Vector2(2, 2) if key != "" else Vector2.ZERO)  # Platz fuer die Taste
		Style.icon(self, icon, middle, minf(size.x, size.y) * 0.28, Style.DIM if disabled else tint)
	elif picture != null:
		draw_texture_rect(picture, fit(picture, all.grow(-2.0)), false, shade)
	elif short != "":
		Style.text(self, Vector2(0, size.y * 0.58), short, int(size.y * 0.28), Style.DIM, HORIZONTAL_ALIGNMENT_CENTER,
			size.x, true)
	if progress >= 0.0:
		draw_rect(Rect2(3, 3 + (size.y - 6) * progress, size.x - 6, (size.y - 6) * (1.0 - progress)), Color(0, 0, 0, 0.45))
	if cost > 0:
		Style.shade(self, Rect2(2, size.y - 22, size.x - 4, 20), Color(0, 0, 0, 0.88))
		var amount := str(cost)
		var left := size.x - 5.0 - Style.text_width(amount, 11, true)
		Style.icon(self, "metal", Vector2(left - 7.0, size.y - 8.5), 4.5, Style.METAL)
		Style.text(self, Vector2(left, size.y - 4.5), amount, 11, Style.METAL, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
	if progress >= 0.0:
		Style.bar(self, Rect2(4, size.y - (20 if cost > 0 else 8), size.x - 8, 4), progress, Style.ACCENT)
	if health >= 0.0:
		Style.bar(self, Rect2(5, size.y - 9, size.x - 10, 5), health, Health.color(health))
	# Rahmen der aktiven Kachel ueber Bild und Verlauf.
	if active:
		Style.box(self, all, Color.TRANSPARENT, Style.TILE_RADIUS, Style.ACCENT, 2)
	if count > 0:
		var label := str(count)
		var wide := maxf(17.0, Style.text_width(label, 12, true) + 9.0)
		var badge := Rect2(size.x - wide - 2, 2, wide, 16)
		Style.box(self, badge, Style.ACCENT, 5)
		Style.text(self, Vector2(badge.position.x, 14.5), label, 12, Color(Style.BADGE, 1.0),
			HORIZONTAL_ALIGNMENT_CENTER, wide, true)
	if key != "":
		var wide := maxf(14.0, Style.text_width(key, 10, true) + 7.0)
		Style.box(self, Rect2(2, 2, wide, 14), Style.BADGE, 4)
		Style.text(self, Vector2(2, 12.5), key, 10, Style.KEY, HORIZONTAL_ALIGNMENT_CENTER, wide, true)

# Largest rectangle with the aspect of the texture, centred in area.
static func fit(texture: Texture2D, area: Rect2) -> Rect2:
	var full := texture.get_size()
	var wide := full * minf(area.size.x / full.x, area.size.y / full.y)
	return Rect2(area.position + (area.size - wide) / 2.0, wide)
