extends Control
# Zeichnet das Auswahlfenster unten: je Typ eine Kachel mit Anzahl und mittlerem Leben, bei einer Einheit Bild,
# Name, Leben, Bauzustand und Warteschlange. Zeigt nur, was widget.gd uebergibt.

signal type_clicked(def: String, remove: bool)

const Style := preload("res://widgets/shared/style.gd")
const UiTheme := preload("res://widgets/shared/theme.gd")
const Tile := preload("res://widgets/shared/tile.gd")
const Health := preload("res://widgets/shared/health.gd")
const MAX_TILES := 10
const CELL := Vector2(56, 56)

var tiles := {}    # defid, Platz der Warteschlange oder -1 (Bild der Einheit) -> Tile
var defs := {}     # gleicher Schluessel -> defid des Bildes
var signature := ""
var single := {}   # gewaehlte Einheit bei genau einer, siehe widget.gd
var drawn := ""

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = Style.tooltip_theme()
	visible = false

# unit: Werte bei genau einer Einheit, sonst leer; groups: je Typ {"def", "name", "count", "health"}.
func show_selection(unit: Dictionary, groups: Array) -> void:
	visible = not groups.is_empty()
	single = unit
	if not visible:
		signature = ""
		return
	var queue: Array = single.get("queue", [])
	var entries: Array = queue if not single.is_empty() else groups
	var fresh := "%s %s %s" % [single.get("id"), single.get("def"), entries.map(func(e): return e["def"])]
	if fresh != signature:
		signature = fresh
		_rebuild(entries)
	if single.is_empty():
		for i in mini(entries.size(), MAX_TILES):
			var tile: Control = tiles[entries[i]["def"]]
			_show(tile, "count", entries[i]["count"])
			_show(tile, "health", entries[i]["health"])
	else:
		for i in mini(queue.size(), MAX_TILES - 3):
			_show(tiles[i], "count", queue[i]["count"])
			_show(tiles[i], "progress", queue[i]["progress"])
	var look := str([signature, size, single.get("health"), single.get("build")])
	if look != drawn:
		drawn = look
		queue_redraw()

# Beim naechsten show_selection Kacheln und Flaeche neu anlegen.
func reset() -> void:
	signature = ""
	drawn = ""

# At the bottom, right of the command menu while it is open. If the room up to the occupied corner on the
# right (width corner) is too small, the panel shrinks.
func place(beside_menu: bool, corner := 0.0) -> void:
	var left := UiTheme.EDGE_GAP + (UiTheme.MENU_WIDTH + UiTheme.EDGE_GAP if beside_menu else 0.0)
	var view := get_viewport_rect().size
	var fit := 1.0
	if corner > 0.0 and size.x > 0.0:
		fit = clampf((view.x - left - corner - UiTheme.EDGE_GAP) / size.x, 0.1, 1.0)
	scale = Vector2(fit, fit)
	position = Vector2(left, view.y - size.y * fit - UiTheme.EDGE_GAP)

# Modellbilder entstehen verzoegert; texture(defid) liefert null, solange es keines gibt.
func show_pictures(texture: Callable) -> void:
	for key in tiles:
		_show(tiles[key], "picture", texture.call(defs[key]))

func _rebuild(entries: Array) -> void:
	for child in get_children():
		child.queue_free()
	tiles.clear()
	defs.clear()
	if single.is_empty():
		for i in mini(entries.size(), MAX_TILES):
			var def: String = entries[i]["def"]
			var tile := _tile(def, def, CELL, Vector2(8 + i * (CELL.x + 4), 8))
			tile.short = entries[i]["name"].left(3)
			tile.tooltip_text = entries[i]["name"]
			tile.clicked.connect(func(button, event):
				if button == MOUSE_BUTTON_LEFT:
					type_clicked.emit(def, event.shift_pressed))
		size = Vector2(16 + mini(entries.size(), MAX_TILES) * (CELL.x + 4) - 4, CELL.y + 16)
		return
	var face := _tile(-1, single["def"], Vector2(76, 76), Vector2(8, 8))
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.short = single["name"].left(3)
	var shown := mini(entries.size(), MAX_TILES - 3)
	for i in shown:
		var tile := _tile(i, entries[i]["def"], CELL, Vector2(266 + i * (CELL.x + 4), 18))
		tile.short = entries[i]["name"].left(3)
		tile.tooltip_text = entries[i]["name"]
		tile.mouse_filter = Control.MOUSE_FILTER_PASS
	size = Vector2(266 + shown * (CELL.x + 4) + 4 if shown > 0 else 262.0, 92)

func _tile(key: Variant, def: String, cell: Vector2, at: Vector2) -> Control:
	var tile := Tile.new(cell)
	tile.position = at
	add_child(tile)
	tiles[key] = tile
	defs[key] = def
	return tile

static func _show(tile: Control, field: String, value) -> void:
	if tile.get(field) != value:
		tile.set(field, value)
		tile.queue_redraw()

func _draw() -> void:
	Style.panel(self, Rect2(Vector2.ZERO, size))
	if single.is_empty():
		return
	Style.text(self, Vector2(94, 28), single["name"], 16, Style.TEXT, HORIZONTAL_ALIGNMENT_LEFT, 164, true)
	if single.has("health"):
		Style.bar(self, Rect2(94, 40, 156, 10), single["health"], Health.color(single["health"]))
		if single["max"] > 0:
			Style.text(self, Vector2(94, 68), "%d / %d" % [roundi(single["health"] * single["max"]), single["max"]], 12,
				Style.TEXT)
	if single.has("build"):
		Style.bar(self, Rect2(94, 76, 156, 6), single["build"], Style.ACCENT)
