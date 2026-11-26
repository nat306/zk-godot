extends Control
# Auswahl unten neben dem Befehlsmenue: eine Einheit mit Bild, Leben und Warteschlange, mehrere nach Typ
# gruppiert (Klick: nur dieser Typ, Shift-Klick: Typ abwaehlen).

const Style := preload("res://widgets/shared/style.gd")
const Tile := preload("res://widgets/shared/tile.gd")
const Portraits := preload("res://widgets/shared/portraits.gd")
const Health := preload("res://widgets/shared/health.gd")
const WorldState := preload("res://state/world_state.gd")
const MAX_TILES := 10
const CELL := Vector2(56, 56)

var state: WorldState
var portraits: Portraits
var panel: Control = null  # command_panel.gd: Anker links
var tiles := {}   # Schluessel -> Tile
var signature := ""
var single := {}  # Einheit bei Einzelauswahl
var drawn := []   # zuletzt gezeichnete Werte: neu gezeichnet wird nur bei Aenderung

func setup(world: WorldState, pictures: Portraits, commands: Control) -> void:
	state = world
	portraits = pictures
	panel = commands
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = Style.tooltip_theme()
	visible = false

func _process(_delta: float) -> void:
	if state == null:
		return
	visible = not state.selected.is_empty()
	if not visible:
		signature = ""
		return
	single = state.units[state.selected[0]] if state.selected.size() == 1 else {}
	var groups := {}  # defid -> [ids]
	for id in state.selected:
		var def: String = state.units[id]["defid"]
		if not groups.has(def):
			groups[def] = []
		groups[def].append(id)
	var queue: Array = single.get("queue", [])
	var keys: Array = queue.map(func(e): return e["def"]) if not single.is_empty() else groups.keys()
	var fresh := "%s %s %s %d" % [single.get("id", -1), single.get("defid", ""), keys, state.catalog.units.size()]
	if fresh != signature:
		signature = fresh
		_rebuild(keys)
	if single.is_empty():
		for i in mini(keys.size(), MAX_TILES):
			var tile: Control = tiles[i]
			var ids: Array = groups[keys[i]]
			var total := 0.0
			for id in ids:
				total += state.units[id].get("hp", 1.0)
			_show(tile, "count", ids.size())
			_show(tile, "health", total / ids.size())
			_show(tile, "picture", portraits.texture(keys[i]))
	else:
		_show(tiles[-1], "picture", portraits.texture(single["defid"]))
		for i in mini(queue.size(), MAX_TILES - 3):
			var tile: Control = tiles[i]
			_show(tile, "count", queue[i]["count"])
			_show(tile, "picture", portraits.texture(queue[i]["def"]))
			var making: Dictionary = single.get("producing", {})
			_show(tile, "progress", making["build"] if i == 0 and making.get("def") == queue[i]["def"] else -1.0)
	var margin: float = panel.MARGIN
	var left := margin + (panel.size.x + 8.0 if panel.visible else 0.0)
	position = Vector2(left, get_viewport_rect().size.y - size.y - margin)
	var values := [signature, size, single.get("hp"), single.get("build")]
	if values != drawn:
		drawn = values
		queue_redraw()

func _rebuild(keys: Array) -> void:
	for child in get_children():
		child.queue_free()
	tiles.clear()
	if single.is_empty():
		for i in mini(keys.size(), MAX_TILES):
			var def: String = keys[i]
			var tile := Tile.new(CELL)
			tile.short = state.catalog.human(def).left(3)
			tile.tooltip_text = state.catalog.human(def)
			tile.position = Vector2(8 + i * (CELL.x + 4), 8)
			tile.clicked.connect(func(button, event):
				if button == MOUSE_BUTTON_LEFT:
					state.select(state.selected.filter(func(id):
						return (state.units[id]["defid"] != def) == event.shift_pressed)))
			add_child(tile)
			tiles[i] = tile
		size = Vector2(16 + mini(keys.size(), MAX_TILES) * (CELL.x + 4) - 4, CELL.y + 16)
		return
	var face := Tile.new(Vector2(76, 76))
	face.short = state.catalog.human(single["defid"]).left(3)
	face.position = Vector2(8, 8)
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(face)
	tiles[-1] = face
	var shown := mini(keys.size(), MAX_TILES - 3)
	for i in shown:
		var tile := Tile.new(CELL)
		tile.short = state.catalog.human(keys[i]).left(3)
		tile.tooltip_text = state.catalog.human(keys[i])
		tile.position = Vector2(266 + i * (CELL.x + 4), 18)
		tile.mouse_filter = Control.MOUSE_FILTER_PASS
		add_child(tile)
		tiles[i] = tile
	size = Vector2(266 + shown * (CELL.x + 4) + 4 if shown > 0 else 262, 92)

static func _show(tile: Control, field: String, value) -> void:
	if tile.get(field) != value:
		tile.set(field, value)
		tile.queue_redraw()

func _draw() -> void:
	Style.panel(self, Rect2(Vector2.ZERO, size))
	if single.is_empty():
		return
	var type: Dictionary = state.catalog.info(single["defid"])
	Style.text(self, Vector2(94, 28), state.catalog.human(single["defid"]), 16, Style.TEXT, HORIZONTAL_ALIGNMENT_LEFT,
		164, true)
	if single.has("hp"):
		var hp: float = single["hp"]
		Style.bar(self, Rect2(94, 40, 156, 10), hp, Health.color(hp))
		if type.get("health", 0.0) > 0.0:
			Style.text(self, Vector2(94, 68), "%d / %d" % [roundi(hp * type["health"]), type["health"]], 12, Style.TEXT)
	if single.has("build"):
		Style.bar(self, Rect2(94, 76, 156, 6), single["build"], Style.ACCENT)
