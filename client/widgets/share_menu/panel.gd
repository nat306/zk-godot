extends Control
# Draws the share menu in the middle of the screen: one row per ally with something to do. Metal and energy:
# 100, with Ctrl 20, Shift 500, Alt everything (which asks twice, like units and squad control).

signal asked(action: String, team: int, player: int, amount: int)
signal closed

const Style := preload("res://widgets/shared/style.gd")
const Card := preload("res://widgets/shared/card.gd")
const Tile := preload("res://widgets/shared/tile.gd")
const ShareTile := preload("res://widgets/shared/share_tile.gd")
const Row := preload("res://widgets/shared/player_row.gd")
const ALL := 10000000
const WIDTH := 400.0
const PAD := 12.0
const HEAD := 34.0
const ROW := 34.0
const SIDE := 30.0
const NAME := 190.0
const SHOWN := 11.5
# Column, symbol, colour and tooltip per action; invite and accept, kick and leave share a column.
const ACTIONS := {
	"units": [0, "units_mobile", Style.ACCENT, "Give %d selected units"],
	"metal": [1, "metal", Style.METAL, "Give metal: 100 (Ctrl 20, Shift 500, Alt all)"],
	"energy": [2, "energy", Style.ENERGY, "Give energy: 100 (Ctrl 20, Shift 500, Alt all)"],
	"invite": [3, "join", Style.TEXT, "Invite to share control (press twice)"],
	"accept": [3, "join", Style.GOOD, "Accept invitation, %d s (press twice)"],
	"kick": [4, "kick", Style.BAD, "Remove from your squad (press twice)"],
	"leave": [4, "exit", Style.BAD, "Leave the squad (press twice)"],
}

var card := Card.new()
var close := Tile.new(Vector2(24, 24))
var head := Control.new()
var scroll := ScrollContainer.new()
var list := Control.new()
var rows := {}   # "team:player" -> Row
var tiles := {}  # "team:player:action" -> ShareTile
var selection := 0
var stock := {}  # state.economy

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = Style.tooltip_theme()
	card.visible = false
	add_child(card)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.draw.connect(_draw_head)
	card.add_child(head)
	close.icon = "kick"
	close.tooltip_text = "Close (Tab)"
	close.position = Vector2(WIDTH - PAD - 24.0, PAD)
	close.clicked.connect(func(mouse, _event):
		if mouse == MOUSE_BUTTON_LEFT:
			closed.emit())
	card.add_child(close)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.position = Vector2(PAD, PAD + HEAD)
	card.add_child(scroll)
	scroll.add_child(list)

func show_open(on: bool) -> void:
	card.visible = on
	if not on:
		for tile in tiles.values():
			tile.disarm()

func show_players(players: Array, own_ally: int, selected: int, economy: Dictionary) -> void:
	if selected != selection:
		for key in tiles:
			if key.ends_with(":units"):
				tiles[key].disarm()
	selection = selected
	stock = economy
	var shown := players.filter(func(row): return not row["actions"].is_empty())
	var seen := {}
	for i in shown.size():
		var entry: Dictionary = shown[i]
		var key := "%d:%d" % [entry["team"], entry["player"]]
		seen[key] = true
		if not rows.has(key):
			rows[key] = Row.new(NAME, ROW)
			list.add_child(rows[key])
		rows[key].position = Vector2(0, i * ROW)
		rows[key].show_row(entry, own_ally)
		for action in entry["actions"]:
			var name: String = "%s:%s" % [key, action]
			seen[name] = true
			if not tiles.has(name):
				tiles[name] = _tile(action, entry["team"], entry["player"])
				list.add_child(tiles[name])
			var tile: ShareTile = tiles[name]
			tile.position = Vector2(NAME + 4.0 + ACTIONS[action][0] * (SIDE + 5.0), i * ROW + 2.0)
			var tip: String = ACTIONS[action][3]
			if action == "units":
				tile.count = selected
				tile.disabled = selected == 0
				tip = tip % selected + " (press twice)" if selected > 0 else "Select units to give"
			elif action == "accept":
				tip = tip % entry.get("invite", 0)
			tile.tooltip_text = tip
			tile.queue_redraw()
	for part in [rows, tiles]:
		for key in part.keys():
			if not seen.has(key):
				list.remove_child(part[key])
				part[key].queue_free()
				part.erase(key)
	var high := clampf(shown.size(), 1.0, SHOWN) * ROW
	list.custom_minimum_size = Vector2(WIDTH - PAD * 2.0, shown.size() * ROW)
	scroll.size = Vector2(WIDTH - PAD * 2.0 + 4.0, high)
	card.size = Vector2(WIDTH, PAD * 2.0 + HEAD + high)
	head.size = Vector2(WIDTH, card.size.y)
	head.queue_redraw()
	_place()

func _tile(action: String, team: int, player: int) -> ShareTile:
	var tile := ShareTile.new(ACTIONS[action][1], ACTIONS[action][2], SIDE)
	if action in ["metal", "energy"]:
		tile.ask = func(mods): return mods["alt"]
	elif action == "units":
		tile.ask = func(_mods): return selection > 0
	tile.fired.connect(func(mods):
		if action == "units" and selection == 0:
			return
		var amount := 0
		if action in ["metal", "energy"]:
			amount = amount_of(mods)
		asked.emit(action, team, player, amount))
	return tile

# Zero-K's steps (gui_chili_share.lua).
static func amount_of(mods: Dictionary) -> int:
	if mods["alt"]:
		return ALL
	if mods["ctrl"]:
		return 20
	return 500 if mods["shift"] else 100

# Title symbol and the own storage, so that one sees what there is to give.
func _draw_head() -> void:
	Style.icon(head, "assist", Vector2(PAD + 12.0, PAD + 12.0), 11.0, Style.ACCENT)
	var x := PAD + 40.0
	for kind in ["metal", "energy"]:
		var color: Color = Style.METAL if kind == "metal" else Style.ENERGY
		var value := str(int(stock.get(kind, {}).get("current", 0)))
		Style.icon(head, kind, Vector2(x + 7.0, PAD + 12.0), 7.0, color)
		Style.text(head, Vector2(x + 19.0, PAD + 17.0), value, 14, color, HORIZONTAL_ALIGNMENT_LEFT, -1, true)
		x += 32.0 + Style.text_width(value, 14, true)
	if list.custom_minimum_size.y <= 0.0:
		Style.text(head, Vector2(0, PAD + HEAD + 21.0), "No ally to share with", 13, Style.DIM,
			HORIZONTAL_ALIGNMENT_CENTER, WIDTH)

func _place() -> void:
	var view := get_viewport_rect().size if is_inside_tree() else size
	card.position = ((view - card.size) / 2.0).round()

func _process(_delta: float) -> void:
	if card.visible:
		_place()
