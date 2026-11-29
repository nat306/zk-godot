extends Control
# Draws the player list at the right edge: own side first, then the others by ally team. Rows and tiles stay
# the same objects while the list updates, so an armed tile stays armed.

signal folded
signal give(team: int, player: int)

const Style := preload("res://widgets/shared/style.gd")
const Card := preload("res://widgets/shared/card.gd")
const Tile := preload("res://widgets/shared/tile.gd")
const ShareTile := preload("res://widgets/shared/share_tile.gd")
const Row := preload("res://widgets/shared/player_row.gd")
const WIDTH := 214.0
const ROW := 24.0
const PAD := 6.0
const HEAD := 24.0
const SHOWN := 10.5  # rows before the list scrolls

var card := Card.new()
var fold := Tile.new(Vector2(HEAD, HEAD))
var scroll := ScrollContainer.new()
var list := Control.new()
var rows := {}   # "team:player" -> Row
var tiles := {}  # "team:player" -> ShareTile
var selection := 0

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = Style.tooltip_theme()
	card.visible = false
	add_child(card)
	fold.icon = "orders"
	fold.tooltip_text = "Players"
	fold.position = Vector2(PAD, PAD)
	fold.clicked.connect(func(mouse, _event):
		if mouse == MOUSE_BUTTON_LEFT:
			folded.emit())
	card.add_child(fold)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.position = Vector2(PAD, PAD + HEAD + 2.0)
	card.add_child(scroll)
	scroll.add_child(list)

func show_selection(count: int) -> void:
	if count == selection:
		return
	selection = count
	for tile in tiles.values():
		tile.disarm()  # what a second press would give has changed
		_enable(tile)

func show_players(players: Array, own_ally: int, closed: bool) -> void:
	var order := players.duplicate()
	order.sort_custom(func(a, b): return _rank(a, own_ally) < _rank(b, own_ally))
	var seen := {}
	for i in order.size():
		var entry: Dictionary = order[i]
		var key := "%d:%d" % [entry["team"], entry["player"]]
		seen[key] = true
		if not rows.has(key):
			rows[key] = Row.new(WIDTH - ROW - 2.0, ROW)
			rows[key].health = true
			list.add_child(rows[key])
		rows[key].position = Vector2(0, i * ROW)
		rows[key].show_row(entry, own_ally)
		var offered: bool = "units" in entry["actions"]
		if offered and not tiles.has(key):
			var tile := ShareTile.new("units_mobile", Style.ACCENT, ROW - 2.0)
			var team: int = entry["team"]
			var player: int = entry["player"]
			tile.fired.connect(func(_mods):
				if selection > 0:
					give.emit(team, player))
			list.add_child(tile)
			tiles[key] = tile
			_enable(tile)
		if tiles.has(key):
			if offered:
				tiles[key].position = Vector2(WIDTH - ROW + 1.0, i * ROW + 1.0)
			else:
				_drop(tiles, key)
	for key in rows.keys():
		if not seen.has(key):
			_drop(rows, key)
			if tiles.has(key):
				_drop(tiles, key)
	var high := minf(order.size(), SHOWN) * ROW
	list.custom_minimum_size = Vector2(WIDTH, order.size() * ROW)
	scroll.size = Vector2(WIDTH + (8.0 if order.size() > SHOWN else 0.0), high)
	scroll.visible = not closed
	fold.active = not closed
	fold.queue_redraw()
	card.visible = not order.is_empty()
	card.size = Vector2(PAD * 2.0 + HEAD, PAD * 2.0 + HEAD) if closed \
		else Vector2(PAD * 2.0 + scroll.size.x, PAD * 2.0 + HEAD + 2.0 + high)
	_place()

static func _rank(row: Dictionary, own_ally: int) -> Array:
	return [0 if row["ally_team"] == own_ally else 1, row["ally_team"], 0 if row["me"] else 1, row["team"],
		row["player"]]

func _enable(tile: ShareTile) -> void:
	tile.disabled = selection == 0
	tile.ask = Callable() if selection > 0 else func(_mods): return false
	tile.tooltip_text = "Give %d selected units (press twice)" % selection if selection > 0 else "Select units to give"
	tile.queue_redraw()

func _drop(from: Dictionary, key: String) -> void:
	list.remove_child(from[key])
	from[key].queue_free()
	from.erase(key)

func _place() -> void:
	var view := get_viewport_rect().size if is_inside_tree() else size
	card.position = Vector2(view.x - card.size.x - 8.0, maxf(96.0, (view.y - card.size.y) * 0.42)).round()

func _process(_delta: float) -> void:
	_place()
