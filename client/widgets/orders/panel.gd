extends Control
# Zeichnet den unteren Teil des Befehlsmenues: links 3 x 6 Befehle (nur im Befehlsreiter), rechts 4 x 3
# Zustaende. Zeigt nur, was widget.gd uebergibt.

signal command_clicked(name: String, button: int, event: InputEventMouseButton)
signal state_clicked(name: String, button: int)

const Style := preload("res://widgets/shared/style.gd")
const UiTheme := preload("res://widgets/shared/theme.gd")
const Tile := preload("res://widgets/shared/tile.gd")
const Card := preload("res://widgets/shared/card.gd")
const StateTile := preload("res://widgets/orders/state_tile.gd")
const Layout := preload("res://widgets/orders/layout.gd")
const TINT := {"move": Color(1.0, 0.8, 0.3), "fight": Color(1.0, 0.58, 0.22), "patrol": Color(0.5, 0.75, 1.0),
	"attack": Color(1.0, 0.4, 0.34), "stop": Color(0.95, 0.35, 0.35), "repair": Color(0.4, 0.95, 0.55)}
const STATE_SIZE := Vector2(28, 33)

var tiles := {}        # Befehl (Grundbefehl oder Aktionsname) -> Tile
var state_tiles := {}  # Zustand (Aktionsname) -> StateTile
var commands: Card
var states: Card
var signature := ""

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = Style.tooltip_theme()
	visible = false
	var grid := UiTheme.MENU_GRID
	size = Vector2(UiTheme.MENU_WIDTH, grid.y)
	commands = Card.new(Rect2(Vector2.ZERO, grid))
	var left := grid.x + UiTheme.MENU_SPLIT
	states = Card.new(Rect2(left, 0, size.x - left, grid.y))
	add_child(commands)
	add_child(states)

# Unten links.
func place() -> void:
	position = Vector2(UiTheme.EDGE_GAP, get_viewport_rect().size.y - size.y - UiTheme.EDGE_GAP)

# entries: commands {"name", "slot", "icon", "glyph", "short", "key", "tip", "active", "disabled"};
# values: states {"name", "icon", "glyph", "key", "tip", "value", "states", "mixed", "disabled"}.
# glyph: original icon or null (then icon or short applies).
func show_menu(open: bool, orders_tab: bool, entries: Array, values: Array) -> void:
	visible = open
	commands.visible = orders_tab
	var fresh := str([entries.map(func(e): return [e["name"], e["slot"]]), values.map(func(v): return v["name"])])
	if fresh != signature:
		signature = fresh
		_rebuild(entries, values)
	for entry in entries:
		var tile: Control = tiles[entry["name"]]
		for field in ["icon", "glyph", "short", "key", "active", "disabled"]:
			_show(tile, field, entry[field])
		tile.tint = TINT.get(entry["name"], Style.TEXT)
		tile.tooltip_text = entry["tip"]
	for entry in values:
		var tile: Control = state_tiles[entry["name"]]
		for field in ["icon", "glyph", "key", "value", "states", "mixed", "disabled"]:
			_show(tile, field, entry[field])
		tile.tooltip_text = entry["tip"]

func _rebuild(entries: Array, values: Array) -> void:
	commands.clear()
	states.clear()
	tiles.clear()
	state_tiles.clear()
	var cell := Vector2.ONE * UiTheme.MENU_TILE
	var pad := Vector2.ONE * UiTheme.MENU_PAD
	var step := cell + Vector2.ONE * UiTheme.MENU_SPACE
	for slot in Layout.SLOTS:
		commands.slots.append(Rect2(pad + Vector2(slot % Layout.COLUMNS, slot / Layout.COLUMNS) * step, cell))
	for entry in entries:
		var name: String = entry["name"]
		var tile := Tile.new(cell)
		tile.position = commands.slots[entry["slot"]].position
		tile.clicked.connect(func(button, event): command_clicked.emit(name, button, event))
		commands.add_child(tile)
		tiles[name] = tile
	var gap := Vector2((states.size.x - 2 * pad.x - Layout.STATE_COLUMNS * STATE_SIZE.x) / (Layout.STATE_COLUMNS - 1),
		(states.size.y - 2 * pad.y - Layout.STATE_ROWS * STATE_SIZE.y) / (Layout.STATE_ROWS - 1))
	for index in Layout.STATE_ROWS * Layout.STATE_COLUMNS:
		var at := pad + Vector2(Layout.state_cell(index)) * (STATE_SIZE + gap)
		states.slots.append(Rect2(at, STATE_SIZE))
	for index in values.size():
		var name: String = values[index]["name"]
		var tile := StateTile.new(STATE_SIZE)
		tile.position = states.slots[index].position
		tile.clicked.connect(func(button, _event): state_clicked.emit(name, button))
		states.add_child(tile)
		state_tiles[name] = tile

static func _show(tile: Control, field: String, value) -> void:
	if tile.get(field) != value:
		tile.set(field, value)
		tile.queue_redraw()
