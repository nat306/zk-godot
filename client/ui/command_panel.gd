extends Control
# Befehls- und Baumenue unten links nach dem Chili-Integral-Menue: Befehle, Reiter, Raster 6 x 3.
# Fabrik: Klick +1, Shift +5, Ctrl/Cmd +20, Alt vorn einreihen, Rechtsklick entfernt.

const Style := preload("res://widgets/shared/style.gd")
const Tile := preload("res://widgets/shared/tile.gd")
const Portraits := preload("res://widgets/shared/portraits.gd")
const UiTheme := preload("res://widgets/shared/theme.gd")
const WorldState := preload("res://state/world_state.gd")
const Controls := preload("res://input/controls.gd")
const CELL := Vector2(54, 54)
const GAP := 4.0
const PAD := 8.0
const MARGIN := UiTheme.EDGE_GAP  # Abstand zum Bildrand
const ORDER_SIZE := Vector2(40, 40)
const ORDER_TINT := {"move": Color(1.0, 0.8, 0.3), "fight": Color(1.0, 0.58, 0.22), "patrol": Color(0.5, 0.75, 1.0),
	"attack": Color(1.0, 0.4, 0.34), "stop": Color(0.95, 0.35, 0.35), "repair": Color(0.4, 0.95, 0.55)}
const TAB_NAMES := {"economy": "Wirtschaft", "defence": "Verteidigung", "special": "Spezial", "factory": "Fabriken",
	"units_factory": "Einheiten", "units_mobile": "Mobil"}
const ORDER_NAMES := {"move": "Bewegen", "fight": "Kampfmarsch", "patrol": "Patrouille", "attack": "Angriff",
	"stop": "Halt", "repair": "Reparieren"}

var state: WorldState
var controls: Controls
var portraits: Portraits
var tab := ""
var order_tiles := {}  # Befehl -> Tile
var tab_tiles := {}    # Reiter -> Tile
var build_tiles := {}  # defid -> Tile
var signature := ""
var slots: Array[Rect2] = []  # Plaetze des Rasters, leere bleiben als Andeutung sichtbar

func setup(world: WorldState, input: Controls, pictures: Portraits) -> void:
	state = world
	controls = input
	portraits = pictures
	mouse_filter = Control.MOUSE_FILTER_STOP  # Klicks auf die Flaeche treffen nicht die Welt
	theme = Style.tooltip_theme()
	visible = false
	controls.keys.changed.connect(func(): signature = "")  # Beschriftungen neu

func _process(_delta: float) -> void:
	if state == null:
		return
	var defs: Array = state.selected_defs()
	defs.sort()
	var open: bool = not defs.is_empty() and state.can_command()
	var menu: Dictionary = state.catalog.build_menu(defs) if open else {}
	var tabs: Array = state.catalog.TABS.filter(func(t): return menu.has(t))
	if not tab in tabs:
		tab = tabs[0] if not tabs.is_empty() else ""
	var orders: Array = state.catalog.common_orders(defs) if open else []
	var fresh := "%s %s %s %s %d %s" % [open, defs, tabs, tab, state.catalog.units.size(), orders]
	if fresh != signature:
		signature = fresh
		_rebuild(orders, tabs, menu)
	visible = open
	_refresh()

func _rebuild(orders: Array, tabs: Array, menu: Dictionary) -> void:
	for child in get_children():
		child.queue_free()
	order_tiles.clear()
	tab_tiles.clear()
	build_tiles.clear()
	slots.clear()
	var width := PAD * 2 + CELL.x * 6 + GAP * 5
	var y := PAD
	for i in orders.size():
		var order: String = orders[i]
		var tile := Tile.new(ORDER_SIZE)
		tile.icon = order
		tile.tint = ORDER_TINT[order]
		var key: String = controls.keys.label(controls.ORDER_ACTIONS.find_key(order))
		tile.key = key
		tile.tooltip_text = ORDER_NAMES[order] if key == "" else "%s (%s)" % [ORDER_NAMES[order], key]
		tile.position = Vector2(PAD + i * (ORDER_SIZE.x + GAP), y)
		tile.clicked.connect(func(button, _e):
			if button == MOUSE_BUTTON_LEFT:
				controls.start_order(order))
		add_child(tile)
		order_tiles[order] = tile
	if not orders.is_empty():
		y += ORDER_SIZE.y + PAD
	if tab != "":
		var tab_width := (width - PAD * 2 - GAP * (tabs.size() - 1)) / tabs.size()
		for i in tabs.size():
			var name: String = tabs[i]
			var tile := Tile.new(Vector2(tab_width, 28))
			tile.icon = name
			tile.tint = Style.DIM if name != tab else (Style.ENERGY if name == "economy" else Style.TEXT)
			tile.active = name == tab
			tile.tooltip_text = TAB_NAMES[name]
			tile.position = Vector2(PAD + i * (tab_width + GAP), y)
			tile.clicked.connect(func(_b, _e):
				controls.cancel_mode()
				tab = name)
			add_child(tile)
			tab_tiles[name] = tile
		y += 28 + GAP
		var rows := 1  # so hoch wie der vollste Reiter, damit nichts beim Umschalten springt
		for name in tabs:
			for entry in menu[name]:
				rows = maxi(rows, entry["cell"].y + 1)
		for row in rows:
			for column in state.catalog.COLUMNS:
				slots.append(Rect2(Vector2(PAD, y) + Vector2(column, row) * (CELL + Vector2(GAP, GAP)), CELL))
		for entry in menu[tab]:
			var def: String = entry["def"]
			var tile := Tile.new(CELL)
			var type: Dictionary = state.catalog.info(def)
			tile.short = state.catalog.human(def).left(3)
			tile.cost = int(type.get("metal", 0))
			tile.tooltip_text = "%s\nMetall %d   Energie %d" % [state.catalog.human(def), type.get("metal", 0), type.get("energy", 0)]
			tile.position = Vector2(PAD, y) + Vector2(entry["cell"]) * (CELL + Vector2(GAP, GAP))
			tile.clicked.connect(_on_build.bind(def))
			add_child(tile)
			build_tiles[def] = tile
		y += rows * (CELL.y + GAP) - GAP + PAD
	size = Vector2(width, y)
	position = Vector2(MARGIN, get_parent_viewport_height() - y - MARGIN)
	queue_redraw()

func get_parent_viewport_height() -> float:
	return get_viewport_rect().size.y

# Veraenderliche Anzeige: Zielmodus, Warteschlange, Fortschritt, Bilder.
func _refresh() -> void:
	if not visible:
		return
	position = Vector2(MARGIN, get_parent_viewport_height() - size.y - MARGIN)
	for order in order_tiles:
		_show(order_tiles[order], "active", controls.order == order)
	var counts := {}
	var progress := {}
	for id in state.selected:
		var unit: Dictionary = state.units[id]
		for e in unit.get("queue", []):
			counts[e["def"]] = counts.get(e["def"], 0) + e["count"]
		if unit.has("producing"):
			var p: Dictionary = unit["producing"]
			progress[p["def"]] = maxf(progress.get(p["def"], 0.0), p["build"])
	for def in build_tiles:
		var tile: Control = build_tiles[def]
		_show(tile, "picture", portraits.texture(def))
		_show(tile, "count", counts.get(def, 0))
		_show(tile, "progress", progress.get(def, -1.0))
		_show(tile, "active", controls.placement.def == def)

static func _show(tile: Control, field: String, value) -> void:
	if tile.get(field) != value:
		tile.set(field, value)
		tile.queue_redraw()

func _on_build(button: int, event: InputEventMouseButton, def: String) -> void:
	if tab != "units_factory":
		if button == MOUSE_BUTTON_LEFT:
			controls.start_build(def)
		else:
			controls.cancel_mode()
		return
	var count := 1
	if event.ctrl_pressed or event.meta_pressed:
		count = 20
	if event.shift_pressed:
		count = 100 if count == 20 else 5
	controls.commands.factory(def, count, button == MOUSE_BUTTON_RIGHT, event.alt_pressed)

func _draw() -> void:
	Style.panel(self, Rect2(Vector2.ZERO, size))
	for slot in slots:
		Style.box(self, slot, Style.SLOT)
