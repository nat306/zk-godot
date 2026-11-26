extends Control
# Kachel (Befehl, Reiter, Einheitentyp): Symbol oder Modellbild, Anzahl, Kosten, Fortschritt, Lebensbalken.

signal clicked(button: int, event: InputEventMouseButton)

const Style := preload("res://widgets/shared/style.gd")
const Health := preload("res://widgets/shared/health.gd")

var icon := ""
var picture: Texture2D = null
var short := ""      # Kuerzel ohne Bild
var key := ""        # Tastenkuerzel
var tint := Style.TEXT
var active := false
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

func _draw() -> void:
	var all := Rect2(Vector2.ZERO, size)
	var fill := Style.TILE_HOVER if hover else Style.TILE
	Style.box(self, all, fill.lerp(Style.ACCENT, 0.22) if active else fill, 7,
		Style.ACCENT if active else Style.EDGE, 2 if active else 1)
	if icon != "":
		Style.icon(self, icon, size / 2.0, minf(size.x, size.y) * 0.28, tint)
	elif picture != null:
		draw_texture_rect(picture, all.grow(-2.0), false)
	elif short != "":
		Style.text(self, Vector2(0, size.y * 0.58), short, int(size.y * 0.3), Style.DIM, HORIZONTAL_ALIGNMENT_CENTER, size.x)
	if progress >= 0.0:
		draw_rect(Rect2(3, 3 + (size.y - 6) * progress, size.x - 6, (size.y - 6) * (1.0 - progress)), Color(0, 0, 0, 0.45))
		draw_rect(Rect2(4, size.y - 6, (size.x - 8) * progress, 3), Style.ACCENT)
	if health >= 0.0:
		draw_rect(Rect2(4, size.y - 7, size.x - 8, 4), Color(0, 0, 0, 0.75))
		draw_rect(Rect2(4, size.y - 7, (size.x - 8) * health, 4), Health.color(health))
	if cost > 0:
		Style.text(self, Vector2(3, size.y - 4), str(cost), 11, Style.METAL)
	if count > 0:
		var label := str(count)
		var wide := 10.0 + label.length() * 8.0
		Style.box(self, Rect2(size.x - wide - 1, 1, wide, 17), Color(0.05, 0.3, 0.46, 0.96), 8)
		Style.text(self, Vector2(size.x - wide - 1, 14), label, 12, Style.TEXT, HORIZONTAL_ALIGNMENT_CENTER, wide)
	if key != "":
		Style.text(self, Vector2(4, 13), key, 10, Style.DIM)
