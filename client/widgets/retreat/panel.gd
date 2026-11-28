extends Control
# The retreat tile left of the camera tile (left click: place or remove a zone, right click: options) and its
# options card with one icon tile per choice.

signal place_wanted
signal cancel_wanted
signal option_wanted(key: String, value: Variant)
signal card_opened

const Style := preload("res://widgets/shared/style.gd")
const Tile := preload("res://widgets/shared/tile.gd")
const Card := preload("res://widgets/shared/card.gd")
const CHIP := 32.0
const CHIP_RIGHT := 224.0  # distance to the right edge: left of the camera tile
const GAP := 4.0
const COLOURS := {"red": "ff1a1acc", "yellow": "ffd91acc", "cyan": "1ae6ffcc", "white": "ffffffcc"}

# A tile with a coloured dot; without colour: the team colour (a ring).
class Swatch extends Tile:
	var dot := Color.TRANSPARENT

	func _draw() -> void:
		super()
		if dot.a > 0.0:
			draw_circle(size / 2.0, 8.0, Color(dot, 1.0), true, -1.0, true)
		else:
			draw_arc(size / 2.0, 7.0, 0.0, TAU, 24, Style.TEXT, 2.0, true)

var chip := Tile.new(Vector2(CHIP, CHIP))
var card: Card = null
var tiles := {}  # "cancel", "allies", "names", "team", colour name -> Tile
var _open := false
var _can_cancel := false
var _values := {}

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # the map stays usable beside the tile
	theme = Style.tooltip_theme()
	chip.icon = "retreat"
	chip.visible = false
	chip.clicked.connect(func(button, _event):
		if button == MOUSE_BUTTON_LEFT:
			place_wanted.emit()
		else:
			toggle_card())
	add_child(chip)

func show_state(player: bool, can_place: bool, placing: bool, can_cancel: bool, values: Dictionary) -> void:
	chip.visible = player
	chip.disabled = not can_place
	chip.active = placing
	chip.tooltip_text = ("Retreat zone: click the map, inside a zone to remove it\nShift: keep placing" if can_place
		else "Retreat zone: select mobile units first") + "\nRight click: options"
	chip.queue_redraw()
	var changed := values != _values or can_cancel != _can_cancel
	_values = values
	_can_cancel = can_cancel
	if not player:
		_open = false
	if changed or (card != null) != _open:
		_build()

func toggle_card() -> void:
	_open = not _open
	_build()
	if _open:
		card_opened.emit()

func close_card() -> void:
	if _open:
		toggle_card()

func _build() -> void:
	if card != null:
		remove_child(card)
		card.queue_free()
		card = null
	tiles = {}
	if not _open:
		return
	card = Card.new()
	add_child(card)
	var x := GAP * 2.0
	var cancel := _tile(Tile.new(Vector2(CHIP, CHIP)), "cancel", x, "Retreat off for the selected units")
	cancel.icon = "stop"
	cancel.disabled = not _can_cancel
	cancel.clicked.connect(func(_button, _event): cancel_wanted.emit())
	x += CHIP + GAP * 3.0
	var allies := _tile(Tile.new(Vector2(CHIP, CHIP)), "allies", x, "Show zones of allies")
	allies.icon = "assist"
	allies.active = _values.get("zones") == "allies"
	allies.clicked.connect(func(_button, _event):
		option_wanted.emit("zones", "own" if _values.get("zones") == "allies" else "allies"))
	x += CHIP + GAP
	var names := _tile(Tile.new(Vector2(CHIP, CHIP)), "names", x, "Show player names")
	names.short = "Aa"
	names.active = _values.get("names") == true
	names.clicked.connect(func(_button, _event): option_wanted.emit("names", _values.get("names") != true))
	x += CHIP + GAP * 3.0
	var team := _tile(Swatch.new(Vector2(CHIP, CHIP)), "team", x, "Own zones in team colour")
	team.active = _values.get("own_colour") == false
	team.clicked.connect(func(_button, _event): option_wanted.emit("own_colour", false))
	for shade in COLOURS:
		x += CHIP + GAP
		var colour := Color.html(COLOURS[shade])
		var swatch: Swatch = _tile(Swatch.new(Vector2(CHIP, CHIP)), shade, x, "Own zones in %s" % shade)
		swatch.dot = colour
		swatch.active = _values.get("own_colour") == true and colour.is_equal_approx(_values.get("colour", Color.BLACK))
		swatch.clicked.connect(func(_button, _event):
			option_wanted.emit("colour", colour)
			option_wanted.emit("own_colour", true))
	card.size = Vector2(x + CHIP + GAP * 2.0, CHIP + GAP * 4.0)
	_place()

func _tile(tile: Tile, key: String, x: float, tip: String) -> Tile:
	tile.position = Vector2(x, GAP * 2.0)
	tile.tooltip_text = tip
	tiles[key] = tile
	card.add_child(tile)
	return tile

func _place() -> void:
	var wide := get_viewport_rect().size.x if is_inside_tree() else size.x
	chip.position = Vector2(wide - CHIP_RIGHT - CHIP, 8)
	if card != null:  # too wide to end at the tile: it would cover the economy bar at 1280 pixels
		card.position = Vector2(wide - GAP * 2.0 - card.size.x, 8 + CHIP + GAP * 2.0)

func _process(_delta: float) -> void:
	_place()
