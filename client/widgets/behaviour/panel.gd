extends Control
# The tile left of the retreat tile and its card with one icon switch per order option.

signal opened
signal card_opened
signal toggled(key: String)

const Style := preload("res://widgets/shared/style.gd")
const Tile := preload("res://widgets/shared/tile.gd")
const Card := preload("res://widgets/shared/card.gd")
const CHIP := 32.0
const CHIP_RIGHT := 264.0  # distance to the right edge: left of the retreat tile
const GAP := 4.0
# Setting of the core input -> icon and tooltip.
const OPTIONS := {
	"double_click_fight": ["fight", "Double right-click to attack-move"],
	"shift_removes_guard": ["defence", "Queueing a command removes guard and patrol"],
}

var chip := Tile.new(Vector2(CHIP, CHIP))
var card: Card = null
var tiles := {}  # setting -> Tile
var _open := false
var _values := {}

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # the map stays usable beside the tile
	theme = Style.tooltip_theme()
	chip.icon = "orders"
	chip.tooltip_text = "Order options"
	chip.visible = false
	chip.clicked.connect(func(_button, _event):
		_set_open(not _open)
		opened.emit()
		if _open:
			card_opened.emit())
	add_child(chip)

func close_card() -> void:
	if _open:
		_set_open(false)

func _set_open(on: bool) -> void:
	_open = on
	chip.active = on
	chip.queue_redraw()
	_build()

func show_state(player: bool, values: Dictionary) -> void:
	chip.visible = player
	var changed := values != _values
	_values = values
	if not player:
		_open = false
		chip.active = false
	if changed or (card != null) != _open:
		_build()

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
	for key in OPTIONS:
		var tile := Tile.new(Vector2(CHIP, CHIP))
		var on: bool = _values.get(key) == true
		tile.icon = OPTIONS[key][0]
		tile.active = on
		tile.tint = Style.TEXT if on else Style.DIM
		tile.tooltip_text = "%s (%s)" % [OPTIONS[key][1], "on" if on else "off"]
		tile.position = Vector2(x, GAP * 2.0)
		tile.clicked.connect(func(_button, _event): toggled.emit(key))
		card.add_child(tile)
		tiles[key] = tile
		x += CHIP + GAP
	card.size = Vector2(x + GAP, CHIP + GAP * 4.0)
	_place()

func _place() -> void:
	var wide := get_viewport_rect().size.x if is_inside_tree() else size.x
	chip.position = Vector2(wide - CHIP_RIGHT - CHIP, 8)
	if card != null:
		card.position = Vector2(wide - CHIP_RIGHT - card.size.x, 8 + CHIP + GAP * 2.0)

func _process(_delta: float) -> void:
	_place()
