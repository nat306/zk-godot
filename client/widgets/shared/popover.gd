extends Control
# A tile in the second row at the top right and the card below it. The owner fills the card when asked.

signal opened                  # the card was opened by the tile
signal filling(card: Card)     # add the content to the empty card and set its size

const Style := preload("res://widgets/shared/style.gd")
const Tile := preload("res://widgets/shared/tile.gd")
const Card := preload("res://widgets/shared/card.gd")
const CHIP := 32.0
const ROW := 48.0              # top of the second row

var chip := Tile.new(Vector2(CHIP, CHIP))
var card: Card = null
var right := 8.0               # distance of the tile to the right edge

func _init(icon := "", tip := "", from_right := 8.0) -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # the map stays usable beside the tile
	theme = Style.tooltip_theme()
	right = from_right
	chip.icon = icon
	chip.tooltip_text = tip
	chip.visible = false
	chip.clicked.connect(func(_button, _event):
		set_open(card == null)
		if card != null:
			opened.emit())
	add_child(chip)

func offer(on: bool) -> void:
	chip.visible = on
	if not on:
		set_open(false)

func set_open(on: bool) -> void:
	if card != null:
		remove_child(card)
		card.queue_free()
		card = null
	chip.active = on
	chip.queue_redraw()
	if on:
		card = Card.new()
		add_child(card)
		filling.emit(card)
		_place()

# Fills an open card again.
func refresh() -> void:
	if card != null:
		set_open(true)

func _place() -> void:
	var wide := get_viewport_rect().size.x if is_inside_tree() else size.x
	chip.position = Vector2(wide - right - CHIP, ROW)
	if card != null:
		card.position = Vector2(wide - 8.0 - card.size.x, ROW + CHIP + 8.0)

func _process(_delta: float) -> void:
	_place()
