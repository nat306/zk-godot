extends Control
# Zeichnet die Pause: Kachel links der Spieluhr und, solange das Spiel steht, ein Banner im oberen Drittel.
# Klick auf Kachel oder Banner meldet toggled; Zuschauer sehen nur das Banner.

signal toggled

const Style := preload("res://widgets/shared/style.gd")
const Tile := preload("res://widgets/shared/tile.gd")
const CHIP := 32.0
const CHIP_RIGHT := 144.0  # distance to the right edge: left of game clock and menu button
const BANNER := Vector2(232, 60)

class Toggle extends Tile:
	var paused := false

	# Zwei Balken (anhalten) oder Dreieck (weiter).
	static func mark(canvas: CanvasItem, at: Vector2, r: float, play: bool, color: Color) -> void:
		if play:
			canvas.draw_colored_polygon(PackedVector2Array([at + Vector2(-0.6, -0.9) * r, at + Vector2(0.85, 0) * r,
				at + Vector2(-0.6, 0.9) * r]), color)
		else:
			for x in [-0.65, 0.2]:
				canvas.draw_rect(Rect2(at + Vector2(x, -0.85) * r, Vector2(0.45, 1.7) * r), color)

	func _draw() -> void:
		super()
		mark(self, size / 2.0, 8.0, paused, Style.ENERGY if paused else Style.TEXT)

class Banner extends Control:
	var resumes := true  # false: Zuschauer

	func _gui_input(event: InputEvent) -> void:
		if resumes and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			accept_event()
			get_parent().toggled.emit()

	func _draw() -> void:
		Style.panel(self, Rect2(Vector2.ZERO, size))
		Toggle.mark(self, Vector2(36, size.y / 2.0), 13.0, false, Style.ENERGY)
		Style.text(self, Vector2(64, size.y / 2.0 + 8), "PAUSE", 22, Style.ENERGY, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
		if resumes:
			Toggle.mark(self, Vector2(size.x - 32, size.y / 2.0), 10.0, true, Style.TEXT)

var chip := Toggle.new(Vector2(CHIP, CHIP))
var banner := Banner.new()

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # die Karte bleibt ausserhalb der Flaechen bedienbar
	chip.visible = false
	chip.clicked.connect(func(button, _event):
		if button == MOUSE_BUTTON_LEFT:
			toggled.emit())
	add_child(chip)
	banner.visible = false
	banner.size = BANNER
	add_child(banner)

func show_game(running: bool, paused: bool, spectator: bool, key: String) -> void:
	chip.visible = running and not spectator
	chip.paused = paused
	chip.active = paused
	chip.tooltip_text = ("Weiter" if paused else "Pause") + ("" if key == "" else " (%s)" % key)
	chip.queue_redraw()
	banner.visible = running and paused
	banner.resumes = not spectator
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE if spectator else Control.MOUSE_FILTER_STOP
	banner.mouse_default_cursor_shape = Control.CURSOR_ARROW if spectator else Control.CURSOR_POINTING_HAND
	banner.queue_redraw()

func _process(_delta: float) -> void:
	var view := get_viewport_rect().size
	chip.position = Vector2(view.x - CHIP_RIGHT - CHIP, 8)
	banner.position = Vector2((view.x - banner.size.x) / 2.0, view.y * 0.22).round()
