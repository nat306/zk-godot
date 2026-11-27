extends RefCounted
# Reiter und Raster des Baumenues (Zero-K: gui_chili_integral_menu.lua laut Inventur).

const COLUMNS := 6
const ROWS := 3
const QUEUE_ROW := 2     # Fabriken: zwei Reihen Einheiten, darunter die Bauschlange
const FACTORY_ATTACK := Vector2i(0, 1)  # Taste A bleibt in der Fabrik Kampfmarsch (ZK)
const FACTORY_TAB := "units_factory"
# Reiter -> [deutscher Name, Symbol, Tastenaktion ohne Vorsilbe]; "" sind die Befehle.
const TABS := {
	"": ["Befehle", "orders", ""],
	"economy": ["Wirtschaft", "economy", "tab_economy"],
	"defence": ["Verteidigung", "defence", "tab_defence"],
	"special": ["Spezial", "special", "tab_special"],
	"factory": ["Fabriken", "factory", "tab_factory"],
	"units_mobile": ["Mobile Bauten", "units_mobile", "tab_units"],
	"units_factory": ["Einheiten", "units_factory", "tab_units"],
}

# Zellen eines Reiters: Eintraege mit "cell" im Raster bleiben dort, die uebrigen fuellen freie Zellen,
# was dann nicht passt, entfaellt. Ergebnis: Zelle -> defid.
static func cells(entries: Array, factory: bool) -> Dictionary:
	var rows := QUEUE_ROW if factory else ROWS
	var used := {}
	var late := []
	for entry in entries:
		var cell: Vector2i = entry["cell"]
		if cell.y < rows and not (factory and cell == FACTORY_ATTACK) and not used.has(cell):
			used[cell] = entry["def"]
		else:
			late.append(entry["def"])
	for row in rows:
		for column in COLUMNS:
			var cell := Vector2i(column, row)
			if not late.is_empty() and not used.has(cell) and not (factory and cell == FACTORY_ATTACK):
				used[cell] = late.pop_front()
	return used
