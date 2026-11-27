extends "res://widgets/host/api_widget.gd"
# Auswahlfenster: bereitet die Auswahl fuer die Anzeige auf (je Typ bzw. Werte und Warteschlange der einzelnen
# Einheit) und aendert sie bei Klick auf eine Typkachel.

const View := preload("res://widgets/selection/panel.gd")

var panel: View
var stale := true  # Anzeige im naechsten Bild neu aufbauen, nicht je geaenderter Einheit
var watched := {}  # gezeigte Einheiten: id -> true

func start() -> void:
	panel = View.new()
	api.screen.add_child(panel)
	panel.type_clicked.connect(_on_type)
	api.state.selection_changed.connect(_mark)
	api.state.unit_changed.connect(_on_unit)
	api.state.catalog_changed.connect(_on_catalog)

func _process(_delta: float) -> void:
	if stale:
		stale = false
		_refresh()
	if not panel.visible:
		return
	panel.place(api.state.can_command(), 0.0 if api.menu == null else api.menu.corner)
	if api.pictures != null and api.pictures.has_method("texture"):
		panel.show_pictures(api.pictures.texture)

func _mark() -> void:
	stale = true

func _on_unit(id: int) -> void:
	if watched.has(id):
		stale = true

func _on_catalog() -> void:
	panel.reset()  # Namen und Hinweise neu
	stale = true

func _refresh() -> void:
	var ids: Array = api.state.selected
	var groups := {}  # defid -> {"def", "name", "count", "health"}, Leben zunaechst als Summe
	var unit := {}
	watched.clear()
	for id in ids:
		watched[id] = true
		unit = api.state.unit(id)
		var def: String = unit["defid"]
		if not groups.has(def):
			groups[def] = {"def": def, "name": api.state.human(def), "count": 0, "health": 0.0}
		groups[def]["count"] += 1
		groups[def]["health"] += unit.get("hp", 1.0)
	for group in groups.values():
		group["health"] /= group["count"]
	panel.show_selection(_single(unit) if ids.size() == 1 else {}, groups.values())

# Werte einer einzelnen Einheit; "health", "build" und "progress" fehlen bzw. sind -1, wenn unbekannt.
func _single(unit: Dictionary) -> Dictionary:
	var def: String = unit["defid"]
	var out := {"id": unit["id"], "def": def, "name": api.state.human(def),
		"max": api.state.info(def).get("health", 0), "queue": []}
	if unit.has("hp"):
		out["health"] = unit["hp"]
	if unit.has("build"):
		out["build"] = unit["build"]
	for entry in unit.get("queue", []):
		var making: Dictionary = unit.get("producing", {})
		var first: bool = out["queue"].is_empty() and making.get("def") == entry["def"]
		out["queue"].append({"def": entry["def"], "name": api.state.human(entry["def"]), "count": entry["count"],
			"progress": making["build"] if first else -1.0})
	return out

# Klick: nur dieser Typ; Shift-Klick: Typ abwaehlen.
func _on_type(def: String, remove: bool) -> void:
	api.intents.select(api.state.selected.filter(func(id): return (api.state.unit(id)["defid"] != def) == remove))
