extends Control
# Command tiles in the row at the top right, each at a fixed distance to the right edge; shown while offered.

signal clicked(name: String, button: int)

const Style := preload("res://widgets/shared/style.gd")
const Tile := preload("res://widgets/shared/tile.gd")
const CHIP := 32.0

var tiles := {}  # name -> Tile
var _right := {}

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # the map stays usable beside the tiles
	theme = Style.tooltip_theme()

func add_chip(name: String, icon: String, glyph: Texture2D, right: float) -> void:
	var tile := Tile.new(Vector2(CHIP, CHIP))
	tile.icon = icon
	tile.glyph = glyph
	tile.visible = false
	tile.clicked.connect(func(button, _event): clicked.emit(name, button))
	tiles[name] = tile
	_right[name] = right
	add_child(tile)
	_place()

func show_chip(name: String, offered: bool, active: bool, tip: String) -> void:
	var tile: Tile = tiles[name]
	tile.visible = offered
	tile.active = active
	tile.tooltip_text = tip
	tile.queue_redraw()

func _place() -> void:
	var wide := get_viewport_rect().size.x if is_inside_tree() else size.x
	for name in tiles:
		tiles[name].position = Vector2(wide - _right[name] - CHIP, 8)

func _process(_delta: float) -> void:
	_place()
