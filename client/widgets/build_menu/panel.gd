extends Control
# Zeichnet den oberen Teil des Befehlsmenues: Reiterleiste ueber die volle Breite, darunter links das
# Bauraster (in Fabriken mit Bauschlange). Zeigt nur, was widget.gd uebergibt.

signal tab_clicked(name: String)
signal build_clicked(def: String, button: int, event: InputEventMouseButton)

const Style := preload("res://widgets/shared/style.gd")
const UiTheme := preload("res://widgets/shared/theme.gd")
const Tile := preload("res://widgets/shared/tile.gd")
const Card := preload("res://widgets/shared/card.gd")
const Layout := preload("res://widgets/build_menu/layout.gd")
const DragIcon := preload("res://widgets/build_menu/drag_icon.gd")

var tab_tiles := {}    # Reiter ("" = Befehle) -> Tile
var build_tiles := {}  # defid -> Tile
var queue_tiles: Array = []  # Bauschlange der Fabrik von links
var tabs: Card
var grid: Card
var signature := ""
var drag := DragIcon.new()  # ZK api_draw_mouse_build.lua: follows the pointer while a queue tile is dragged

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = Style.tooltip_theme()
	visible = false
	var top := UiTheme.MENU_TABS + UiTheme.MENU_SPLIT
	size = Vector2(UiTheme.MENU_WIDTH, top + UiTheme.MENU_GRID.y)
	tabs = Card.new(Rect2(0, 0, size.x, UiTheme.MENU_TABS))
	grid = Card.new(Rect2(Vector2(0, top), UiTheme.MENU_GRID))
	add_child(tabs)
	add_child(grid)
	add_child(drag)

# Unten links; der Befehlsteil liegt in derselben Hoehe wie das Raster.
func place() -> void:
	position = Vector2(UiTheme.EDGE_GAP, get_viewport_rect().size.y - size.y - UiTheme.EDGE_GAP)

# bar: Reiter {"name", "icon", "tip", "active"}; open: offener Reiter ("" = Befehle, Raster verborgen);
# cells: Zelle -> {"def", "short", "cost", "key", "tip", "picture", "count", "progress", "active"};
# queue: {"def", "short", "tip", "picture", "count", "progress"}.
func show_menu(visible_now: bool, bar: Array, open: String, cells: Dictionary, queue: Array) -> void:
	visible = visible_now
	tabs.visible = bar.size() > 1
	grid.visible = open != ""
	var factory := open == Layout.FACTORY_TAB
	var fresh := str([bar.map(func(t): return t["name"]), open,
		cells.keys().map(func(c): return [c, cells[c]["def"]]), queue.map(func(q): return q["def"])])
	if fresh != signature:
		signature = fresh
		_rebuild(bar, factory, cells, queue)
	for entry in bar:
		var tile: Control = tab_tiles[entry["name"]]
		_show(tile, "active", entry["active"])
		tile.tint = Style.DIM if not entry["active"] else (Style.ENERGY if entry["name"] == "economy" else Style.TEXT)
		tile.tooltip_text = entry["tip"]
		tile.queue_redraw()
	for cell in cells:
		_fill(build_tiles[cells[cell]["def"]], cells[cell])
	for i in queue.size():
		_fill(queue_tiles[i], queue[i])

func _fill(tile: Control, entry: Dictionary) -> void:
	for field in ["picture", "short", "cost", "key", "count", "progress", "active"]:
		if entry.has(field):
			_show(tile, field, entry[field])
	tile.tooltip_text = entry["tip"]

func _rebuild(bar: Array, factory: bool, cells: Dictionary, queue: Array) -> void:
	drag.drop()  # the dragged tile goes away, its release would never arrive
	tabs.clear()
	grid.clear()
	tab_tiles.clear()
	build_tiles.clear()
	queue_tiles.clear()
	var inner := tabs.size.x - 8.0
	var width := (inner - UiTheme.MENU_SPACE * (bar.size() - 1)) / maxi(bar.size(), 1)
	for i in bar.size():
		var name: String = bar[i]["name"]
		var tile := Tile.new(Vector2(width, UiTheme.MENU_TABS - 6.0))
		tile.icon = bar[i]["icon"]
		tile.position = Vector2(4.0 + i * (width + UiTheme.MENU_SPACE), 3.0)
		tile.clicked.connect(func(button, _event):
			if button == MOUSE_BUTTON_LEFT:
				tab_clicked.emit(name))
		tabs.add_child(tile)
		tab_tiles[name] = tile
	var cell_size := Vector2.ONE * UiTheme.MENU_TILE
	var step := cell_size + Vector2.ONE * UiTheme.MENU_SPACE
	var pad := Vector2.ONE * UiTheme.MENU_PAD
	for row in Layout.ROWS:
		for column in Layout.COLUMNS:
			grid.slots.append(Rect2(pad + Vector2(column, row) * step, cell_size))
	for cell in cells:
		var def: String = cells[cell]["def"]
		var tile := Tile.new(cell_size)
		tile.position = pad + Vector2(cell) * step
		tile.clicked.connect(func(button, event): build_clicked.emit(def, button, event))
		grid.add_child(tile)
		build_tiles[def] = tile
	if factory:
		for i in queue.size():
			var tile := Tile.new(cell_size)
			tile.position = pad + Vector2(i, Layout.QUEUE_ROW) * step
			tile.mouse_default_cursor_shape = Control.CURSOR_ARROW  # nur Anzeige
			tile.dragged.connect(func(at): drag.follow(tile, at))
			tile.released.connect(drag.drop)
			grid.add_child(tile)
			queue_tiles.append(tile)

static func _show(tile: Control, field: String, value) -> void:
	if tile.get(field) != value:
		tile.set(field, value)
		tile.queue_redraw()
