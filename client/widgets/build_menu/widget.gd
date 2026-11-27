extends "res://widgets/host/api_widget.gd"
# Baumenue nach dem Chili-Integral-Menue: Reiter, Raster mit Bautasten, Fabrikauftraege und Bauschlange.
# Fabrik: Klick +1, Shift +5, Ctrl/Cmd +20, Ctrl+Shift +100, Alt hinter den laufenden Bau, Rechtsklick entfernt.

const View := preload("res://widgets/build_menu/panel.gd")
const Layout := preload("res://widgets/build_menu/layout.gd")

var panel: View
var stale := true
var tabs := {}       # Reiter -> Eintraege aus state.build_menu
var cells := {}      # Raster des offenen Reiters: Zelle -> defid
var building := ""   # laufende Platzierung

func start() -> void:
	panel = View.new()
	api.screen.add_child(panel)
	panel.tab_clicked.connect(_show_tab)
	panel.build_clicked.connect(_on_build)
	for name in Layout.TABS:
		if name != "" and name != "units_mobile":
			api.bind("build_menu." + Layout.TABS[name][2], _tab_key.bind(name))
	api.bind("build_menu.close", _close)
	for row in Layout.ROWS:
		for column in Layout.COLUMNS:
			api.bind(_action(Vector2i(column, row)), _grid_key.bind(Vector2i(column, row)))
	api.state.selection_changed.connect(_refresh)  # sofort, damit die Bautasten gleich gelten
	api.state.catalog_changed.connect(_refresh)
	api.state.game_changed.connect(_refresh)
	api.state.unit_changed.connect(_mark.unbind(1))
	api.state.unit_added.connect(_mark.unbind(1))
	api.state.unit_removed.connect(_mark.unbind(1))
	api.mode_changed.connect(_on_mode)
	api.keys_changed.connect(_refresh)
	api.menu.tab_changed.connect(_refresh)
	_refresh()

func stop() -> void:
	api.menu.tab_changed.disconnect(_refresh)  # der Reiter ist geteilt und ueberlebt das Widget
	api.menu.show_tab("")

func _process(_delta: float) -> void:
	if stale:
		_refresh()
	if panel.visible:
		panel.place()

func _mark() -> void:
	stale = true

func _refresh() -> void:
	stale = false
	var selected: Array = api.state.selected
	var open: bool = not selected.is_empty() and api.state.can_command()
	var defs := {}
	for id in selected:
		defs[api.state.unit(id).get("defid", "")] = true
	var had_factory := tabs.has(Layout.FACTORY_TAB)
	tabs = api.state.build_menu(defs.keys()) if open else {}
	# ZK: kommt der Fabrikreiter neu hinzu, oeffnet er sich; sonst bleibt der Reiter, solange es ihn gibt.
	var wanted: String = api.menu.tab
	if not had_factory and tabs.has(Layout.FACTORY_TAB):
		wanted = Layout.FACTORY_TAB
	elif not tabs.has(wanted):
		wanted = ""
	if wanted != api.menu.tab:
		api.menu.show_tab(wanted)  # ruft _refresh erneut
		return
	var factory := wanted == Layout.FACTORY_TAB
	cells = Layout.cells(tabs[wanted], factory) if wanted != "" else {}
	var queue := _queue(selected) if factory else {"counts": {}, "progress": {}, "list": []}
	var shown := {}
	for cell in cells:
		var def: String = cells[cell]
		var entry := _picture(def)
		var type: Dictionary = api.state.info(def)
		var key: String = api.key_label(_action(cell))
		entry["cost"] = int(type.get("metal", 0))
		entry["key"] = key
		entry["tip"] = "%s%s\nMetall %d   Energie %d" % [api.state.human(def), "" if key == "" else " (%s)" % key,
			type.get("metal", 0), type.get("energy", 0)]
		entry["count"] = queue["counts"].get(def, 0)
		entry["progress"] = queue["progress"].get(def, -1.0)
		entry["active"] = api.mode()["build"] == def
		shown[cell] = entry
	var bar := []
	for name in Layout.TABS:
		if name == "" or tabs.has(name):
			var key: String = "" if name == "" else api.key_label("build_menu." + Layout.TABS[name][2])
			var title: String = Layout.TABS[name][0]
			bar.append({"name": name, "icon": Layout.TABS[name][1], "active": name == wanted,
				"tip": title if key == "" else "%s (%s)" % [title, key]})
	if not open or tabs.is_empty():
		bar.clear()
	for name in Layout.TABS:
		if name != "" and name != "units_mobile":
			api.enable_key("build_menu." + Layout.TABS[name][2],
				tabs.has(name) or name == Layout.FACTORY_TAB and tabs.has("units_mobile"))
	# ZK: im Baureiter schliesst jede Rastertaste ohne Knopf den Reiter; waehrend einer Platzierung ruhen sie.
	# In der Fabrik gelten nur belegte Plaetze, die uebrigen Tasten behalten ihre Bedeutung (A Kampfmarsch).
	for row in Layout.ROWS:
		for column in Layout.COLUMNS:
			var cell := Vector2i(column, row)
			api.enable_key(_action(cell), cells.has(cell) if factory else api.mode()["build"] == "")
	api.enable_key("build_menu.close", not factory)  # ZK: im Fabrikreiter bleibt Escape beim Kern
	api.menu_keys(wanted != "")
	panel.show_menu(not bar.is_empty(), bar, wanted, shown, _queue_tiles(queue["list"], queue["progress"]))
	if panel.visible:
		panel.place()

# Auftraege aller gewaehlten Fabriken: Anzahl je Typ, groesster Fortschritt, Reihenfolge (laufende zuerst).
func _queue(selected: Array) -> Dictionary:
	var counts := {}
	var progress := {}
	var running := []
	var waiting := []
	for id in selected:
		var unit: Dictionary = api.state.unit(id)
		for e in unit.get("queue", []):
			counts[e["def"]] = counts.get(e["def"], 0) + e["count"]
			if not e["def"] in waiting:
				waiting.append(e["def"])
		if unit.has("producing"):
			var made: Dictionary = unit["producing"]
			progress[made["def"]] = maxf(progress.get(made["def"], 0.0), made["build"])
			if not made["def"] in running:
				running.append(made["def"])
	var list := []
	for def in running + waiting:
		if counts.has(def) and not list.any(func(e): return e["def"] == def):
			list.append({"def": def, "count": counts[def]})
	return {"counts": counts, "progress": progress, "list": list}

# Hoechstens sechs Felder; passt nicht alles, nennt das letzte ("...") den Rest.
func _queue_tiles(list: Array, progress: Dictionary) -> Array:
	var tiles := []
	var fits := list.size() if list.size() <= Layout.COLUMNS else Layout.COLUMNS - 1
	for i in fits:
		var def: String = list[i]["def"]
		var entry := _picture(def)
		entry["count"] = list[i]["count"]
		entry["progress"] = progress.get(def, -1.0)
		entry["tip"] = "%s x %d" % [api.state.human(def), list[i]["count"]]
		tiles.append(entry)
	if fits < list.size():
		var rest := list.slice(fits).map(func(e): return "%s x %d" % [api.state.human(e["def"]), e["count"]])
		tiles.append({"def": "", "short": "...", "picture": null, "count": 0, "progress": -1.0, "tip": "\n".join(rest)})
	return tiles

func _picture(def: String) -> Dictionary:
	return {"def": def, "short": api.state.human(def).left(3), "picture": api.pictures.texture(def)}

static func _action(cell: Vector2i) -> String:
	return "build_menu.grid_%d%d" % [cell.y + 1, cell.x + 1]

# Reiter waehlen; eine laufende Platzierung bleibt.
func _show_tab(name: String) -> void:
	api.menu.show_tab(name)

# Bautaste eines Reiters. N meint wie ZK zuerst die mobilen Bauten, sonst die Fabrik (nochmals N: Befehle).
func _tab_key(name: String) -> void:
	if name == Layout.FACTORY_TAB and tabs.has("units_mobile"):
		name = "units_mobile"
	if tabs.has(name):
		_show_tab("" if api.menu.tab == name and Layout.TABS[name][2] == "tab_units" else name)

# Escape im Baureiter: Befehlslinie, Zielwahl und Platzierung verwerfen, zurueck zu den Befehlen.
func _close() -> void:
	api.intents.cancel()
	_show_tab("")

func _grid_key(cell: Vector2i) -> void:
	if not cells.has(cell):
		_show_tab("")
	elif api.menu.tab == Layout.FACTORY_TAB:
		var held: Dictionary = api.modifiers()
		api.intents.factory(cells[cell], 5 if held.get("shift", false) else 1, false, held.get("alt", false))
	else:
		api.intents.start_build(cells[cell])

func _on_build(def: String, button: int, event: InputEventMouseButton) -> void:
	if api.menu.tab != Layout.FACTORY_TAB:
		if button == MOUSE_BUTTON_LEFT:
			api.intents.start_build(def)
		else:
			api.intents.cancel()
		return
	var count := 1
	if event.ctrl_pressed or event.meta_pressed:
		count = 20
	if event.shift_pressed:
		count = 100 if count == 20 else 5
	api.intents.factory(def, count, button == MOUSE_BUTTON_RIGHT, event.alt_pressed)

# Endet eine Platzierung (gebaut oder abgebrochen), zeigt das Menue wieder die Befehle (ZK).
func _on_mode() -> void:
	var now: String = api.mode()["build"]
	var ended := building != "" and now == ""
	building = now
	if ended:
		api.menu.show_tab("")
	_refresh()
