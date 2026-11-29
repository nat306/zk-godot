extends RefCounted
# Plaetze, Namen und Symbole der Befehle und Zustaende (Zero-K: integral_menu_commands_orders.lua laut Inventur).

const COLUMNS := 6
const SLOTS := 18
const STATE_ROWS := 4
const STATE_COLUMNS := 3
# Grundbefehle der api -> Aktionsname (Tasten, Platz) und deutscher Name.
const CORE := {"move": "rawmove", "fight": "fight", "patrol": "patrol", "attack": "attack", "stop": "stop",
	"repair": "repair"}
const NAMES := {"move": "Bewegen", "fight": "Kampfmarsch", "patrol": "Patrouille", "attack": "Angriff",
	"stop": "Halt", "repair": "Reparieren"}
# Katalogeintraege, die schon ein Grundbefehl sind (ZK blendet CMD.MOVE immer aus).
const COVERED := ["move", "rawmove", "fight", "patrol", "attack", "stop", "repair"]
# Catalog commands that start the target selection instead of acting at once.
const TARGETED := ["jump", "areaguard", "reclaim", "resurrect", "loadunits", "unloadunits", "manualfire",
	"airmanualfire", "placebeacon", "settargetcircle", "areamex"]
# Command (action name) -> the action whose key it shares (zk_keys.lua).
const SHARED_KEYS := {"airmanualfire": "manualfire", "placebeacon": "manualfire", "oneclickwep": "manualfire",
	"resurrect": "settargetcircle", "stopproduction": "uikey4"}
# Hidden by default as in ZK, shown with the widget setting of the same name.
const OPTIONAL := ["areaguard", "settargetcircle"]
# ZK blendet diese Befehle ab Werk aus.
const HIDDEN := ["areaattack", "areaguard", "areaterramex", "canceltarget", "disembark", "excludepad", "guard",
	"settarget", "settargetcircle", "wait"]
# ZK blendet diese Zustaende ab Werk aus (integral_menu_culling.lua; Formationsraenge bleiben ueber Befehle setzbar).
const HIDDEN_STATES := ["autocalltransport", "fireatshields", "formation_rank", "preventoverkill", "selection_rank",
	"unitai"]
# Gruppen ab Platz 1, 7 und 13, darin in dieser Reihenfolge.
const GROUPS := [
	[0, ["stop", "fight", "rawmove", "patrol", "attack", "jump", "guard", "areaguard", "areaattack"]],
	[6, ["morph", "newton", "manualfire", "airmanualfire", "placebeacon", "oneclickwep", "stockpile", "evacuate", "globalbuildcancel",
		"stopproduction", "globalbuild", "areamex", "repair", "reclaim", "resurrect", "wait", "findpad", "loadunits",
		"unloadunits", "recalldrones"]],
	[12, ["field_fac_select", "miscbuild", "areaterramex", "settargetcircle", "settarget", "canceltarget", "embark", "disembark",
		"excludepad"]],
]
# Zustand (Aktionsname) -> gezeichnetes Symbol; unbekannte bekommen "state".
const STATE_ICONS := {"wantcloak": "cloak", "retreat": "retreat", "priority": "priority", "miscpriority": "priority",
	"autoassist": "assist", "repeat": "repeat", "movestate": "movestate", "firestate": "firestate",
	"wantonoff": "onoff", "onoff": "onoff", "idlemode": "idle", "avoidantiair": "avoid_aa"}
const KEYED_STATES := ["firestate", "wantcloak", "movestate", "repeat", "priority", "wantonoff"]  # wie widget.json
# State -> keyed state whose key it takes when the selection has no such state (zk_keys.lua: O).
const STATE_FALLBACKS := {"wantonoff": "pushpull"}

# [Platzgruppe, Rang] eines Befehls; unbekannte ans Ende.
static func rank(action: String) -> Array:
	for group in GROUPS:
		var at: int = group[1].find(action)
		if at >= 0:
			return [group[0], at]
	return [12, 1000]

# Jedem Eintrag (mit "action") einen Platz geben: Gruppen beginnen an ihrem Platz, belegte schieben weiter.
# Was hinten nicht mehr passt, fuellt Luecken; mehr als 18 entfallen.
static func place(entries: Array) -> Array:
	for i in entries.size():
		entries[i]["order"] = rank(entries[i]["action"]) + [i]
	entries.sort_custom(func(a, b): return a["order"] < b["order"])
	var used := {}
	var late := []
	var next := 0
	for entry in entries:
		var slot := maxi(entry["order"][0], next)
		if slot < SLOTS:
			entry["slot"] = slot
			used[slot] = true
			next = slot + 1
		else:
			late.append(entry)
	var free := 0
	for entry in late:
		while used.has(free):
			free += 1
		if free < SLOTS:
			entry["slot"] = free
			used[free] = true
	return entries.filter(func(e): return e.has("slot"))

# Zustandsplaetze: von oben nach unten, von rechts nach links.
static func state_cell(index: int) -> Vector2i:
	return Vector2i(STATE_COLUMNS - 1 - index / STATE_ROWS, index % STATE_ROWS)
