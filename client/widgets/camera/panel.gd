extends Control
# Draws the tile left of the pause tile: left click turns the view (flipped), right click switches the
# automatic turn at the start (automatic_toggled); a dot marks that it is on.

signal flipped
signal automatic_toggled

const Style := preload("res://widgets/shared/style.gd")
const Tile := preload("res://widgets/shared/tile.gd")
const CHIP := 32.0
const CHIP_RIGHT := 184.0  # distance to the right edge: left of pause tile, game clock and menu button

class Flip extends Tile:
	var automatic := false

	# Two half circles with arrow heads.
	func _draw() -> void:
		super()
		var middle := size / 2.0
		for turn in [0.0, PI]:
			draw_arc(middle, 8.0, turn + 0.35, turn + PI - 0.35, 12, Style.TEXT, 2.0, true)
			var end: float = turn + PI - 0.35
			var tip := middle + Vector2.from_angle(end) * 8.0
			var ahead := Vector2.from_angle(end + PI / 2.0)
			var side := Vector2.from_angle(end)
			draw_colored_polygon(PackedVector2Array([tip + ahead * 4.5, tip + side * 3.5, tip - side * 3.5]), Style.TEXT)
		if automatic:
			draw_circle(Vector2(size.x - 5.0, size.y - 5.0), 2.5, Style.ACCENT, true, -1.0, true)

var chip := Flip.new(Vector2(CHIP, CHIP))

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # the map stays usable beside the tile
	theme = Style.tooltip_theme()
	chip.visible = false
	chip.clicked.connect(func(button, _event):
		if button == MOUSE_BUTTON_LEFT:
			flipped.emit()
		else:
			automatic_toggled.emit())
	add_child(chip)

func show_state(player: bool, automatic: bool) -> void:
	chip.visible = player
	chip.automatic = automatic
	chip.tooltip_text = "Flip: own team at the bottom\nRight click: turn at match start (%s)" \
		% ("on" if automatic else "off")
	chip.queue_redraw()

func _process(_delta: float) -> void:
	chip.position = Vector2(get_viewport_rect().size.x - CHIP_RIGHT - CHIP, 8)
