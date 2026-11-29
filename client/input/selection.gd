extends RefCounted
# Auswahlregeln wie Zero-K v1.14.10.3, ohne Szenenknoten. Quelle je Regel (Pfade unter LuaUI/, "Engine" =
# Recoil rts/Game): Klick mit Zusatztasten, Rahmen, Doppelklick, Rangfilter und die Auswahltasten.

const WorldState := preload("res://state/world_state.gd")
# Wer als untaetiger Bauer nie zaehlt (Widgets/gui_chili_core_selector.lua:122-125).
const NO_IDLE_CON := ["staticrearm", "reef"]
const TOP_RANK := 3
const ALT_HIGHEST := 2   # Widgets/gui_selection_hierarchy.lua "altFilterHighRank"
const CTRL_CAP := 1      # "ctrlFlattenRank"
const SHIFT_CAP := 0     # "shiftFlattenRank"
const GROUP_CAP := 1     # "controlGroupFlattenRank"
# Auswahltasten: ZK-Name (Option in Widgets/gui_selectkeys.lua) -> [Standard (Configs/zk_keys.lua:173-183),
# Ausgangsmenge ("all": alle eigenen, "visible": im Bild, "selected": Auswahl), Bedingungen]. Bedingungen wie
# die Engine (UI/SelectionKeyHandler.cpp), "!" verneint; "same": Typ ist in der Auswahl (InPrevSel),
# "name:X": Anzeigename enthaelt X, "healthy:N": mehr als N Prozent Leben (RelativeHealth).
const FILTER_KEYS := {
	"select_all": ["Ctrl+A", "all", []],
	"lowhealth_30": ["Ctrl+E", "selected", ["!healthy:30"]],
	"uikey3": ["Ctrl+F", "all", ["!builder", "!building"]],
	"uikey2": ["Ctrl+G", "all", ["name:Raptor"]],
	"select_nonidle": ["Ctrl+I", "selected", ["idle"]],
	"uikey4": ["Ctrl+S", "all", ["!builder", "!building", "!transport", "aircraft", "radar"]],
	"uikey5": ["Ctrl+T", "all", ["!builder", "!building", "transport", "aircraft"]],
	"select_vissame": ["Ctrl+X", "visible", ["same"]],
	"select_same": ["Ctrl+Z", "all", ["same"]],
	# gui_selectkeys.lua: unbound in Zero-K. "grouped": the unit is in a control group (InHotkeyGroup). A fourth
	# entry names what happens with the matches, see apply().
	"select_all_visible": ["", "visible", []],
	"select_landw": ["", "visible", ["!builder", "!building", "!aircraft", "armed"]],
	"selectairw": ["", "visible", ["!building", "!transport", "aircraft", "armed"]],
	"select_visible_constructor": ["", "visible", ["builder", "!building"]],
	"select_same_except_builder": ["", "all", ["same", "!builder"]],
	"select_half": ["", "selected", [], "half"],
	"select_one": ["", "selected", [], "one"],
	"select_idle": ["", "selected", ["!idle"]],
	"select_constructor": ["", "selected", ["!builder"]],
	"select_non_constructor": ["", "selected", ["builder"]],
	"highhealth_no_rearm_30": ["", "selected", ["healthy:30"]],
	"lowhealth_60": ["", "selected", ["!healthy:60"]],
	"highhealth_no_rearm_60": ["", "selected", ["healthy:60"]],
	"lowhealth_100": ["", "selected", ["!healthy:99"]],
	"highhealth_no_rearm_100": ["", "selected", ["healthy:99"]],
	"uikey1": ["", "all", ["!builder", "!building", "!transport", "aircraft", "armed", "!name:Raptor", "!radar"]],
	"uikey1a": ["", "all", ["name:Athena"]],
	"uikey1b": ["", "all", ["name:Swift"]],
	"uikey2a": ["", "all", ["name:Thunderbird"]],
	"uikey6": ["", "all", ["same", "!grouped"], "add"],
	"uikey7": ["", "all", ["name:Athena"]],
	"clear_selection": ["", "selected", [], "none"],
}
# Bauer und Commander (Widgets/gui_chili_core_selector.lua; zk_keys.lua:92, 174, 181).
const UNIT_KEYS := {"selectcomm": "Ctrl+C", "selectidlecon_all": "Ctrl+B", "selectidlecon": "Any+Z"}

# Optionale Katalogfelder fuer diese Regeln in den Typ eintragen.
static func catalog_fields(type: Dictionary, raw: Dictionary) -> void:
	var rank = raw.get("rank")
	if (rank is float or rank is int) and rank >= 0 and rank <= TOP_RANK:
		type["rank"] = int(rank)
	for key in ["commander", "aircraft", "transport"]:
		type[key] = raw.get(key) == true
	type["armed"] = raw.get("weapons") is Array and not raw["weapons"].is_empty()
	var sensors = raw.get("sensors")
	type["radar"] = sensors is Dictionary and ["radar", "sonar"].any(func(key):
		return (sensors.get(key) is float or sensors.get(key) is int) and sensors[key] > 0)

# ---- Rang

# Auswahlrang eines Typs (Configs/selection_rank.lua:6-18). Die Bridge meldet ihn; ohne Feld gilt dieselbe
# Formel ohne customParams: Gebaeude ausser Fabriken 1, Bauer und Fabriken ausser Commandern 2, sonst 3.
static func rank(type: Dictionary) -> int:
	if type.is_empty():
		return TOP_RANK
	if type.has("rank"):
		return type["rank"]
	if not type["mobile"] and not type["factory"]:
		return 1
	if (type["builder"] or type["factory"]) and not type.get("commander", false):
		return 2
	return TOP_RANK

# Rangfilter (Widgets/gui_selection_hierarchy.lua:315-422): von der neuen Auswahl bleibt nur der hoechste
# wirksame Rang. Alt streicht Raenge ueber 2, Ctrl, Shift und eine Kontrollgruppentaste heben Unterschiede
# oberhalb ihrer Grenze auf. ranks: Einheit -> Rang. (Meta begrenzt auf 3 und wirkt damit nie.)
static func filtered(wanted: Array, before: Array, ranks: Callable, ctrl: bool, shift: bool, alt: bool,
		group := false) -> Array:
	# Reine Abwahl (:332-338) und eine einzelne Einheit ohne Alt (:340) bleiben unberuehrt.
	if wanted.size() <= 1 and not alt or _contains_all(before, wanted):
		return wanted
	var best := -2
	var kept := []
	for id in wanted:
		var value: int = ranks.call(id)
		if alt and value > ALT_HIGHEST:
			value = -1
		if ctrl:
			value = mini(value, CTRL_CAP)
		if shift:
			value = mini(value, SHIFT_CAP)
		if group:
			value = mini(value, GROUP_CAP)
		if value > best:
			best = value
			kept = [id]
		elif value == best:
			kept.append(id)
	return kept

# ---- Maus

# Klick auf eine eigene Einheit (Widgets/gui_selection_modkeys.lua:127-158). same: die sichtbaren eigenen
# Einheiten ihres Typs (nur bei Ctrl gebraucht). Alt aendert nur den Rangfilter.
static func click(before: Array, target: int, same: Array, ctrl: bool, shift: bool) -> Array:
	if ctrl:
		if not shift:
			return same
		return without(before, same) if target in before else union(before, same)
	if shift:
		return without(before, [target]) if target in before else union(before, [target])
	return [target]

# Rahmen (Engine MouseHandler.cpp MouseRelease und SelectedUnitsHandler.cpp HandleUnitBoxSelection): ohne Shift
# und Ctrl ersetzt er; mit Ctrl waehlt er schon gewaehlte Einheiten im Rahmen ab und die uebrigen dazu.
static func box(before: Array, inside: Array, ctrl: bool, shift: bool) -> Array:
	if ctrl:
		return union(without(before, inside), without(inside, before))
	return union(before, inside) if shift else inside

# Doppelklick (Engine SelectedUnitsHandler.cpp HandleSingleUnitClickSelection): alle des Typs im Bild, mit Ctrl
# auf der ganzen Karte; Shift und Ctrl behalten die Auswahl.
static func double_click(before: Array, visible: Array, all: Array, ctrl: bool, shift: bool) -> Array:
	return union(before if ctrl or shift else [], all if ctrl else visible)

static func union(first: Array, second: Array) -> Array:
	return first + without(second, first)

static func without(list: Array, gone: Array) -> Array:
	var drop := {}
	for id in gone:
		drop[id] = true
	return list.filter(func(id): return not drop.has(id))

# The entries of list that are in other too, in the order of list.
static func common(list: Array, other: Array) -> Array:
	var keep := {}
	for id in other:
		keep[id] = true
	return list.filter(func(id): return keep.has(id))

static func _contains_all(list: Array, part: Array) -> bool:
	return without(part, list).is_empty()

# ---- Auswahltasten

# Neue Auswahl einer Filtertaste; visible: die eigenen Einheiten im Bild.
static func by_key(action: String, state: WorldState, visible: Array) -> Array:
	var entry: Array = FILTER_KEYS[action]
	var source: Array = visible if entry[1] == "visible" else \
		state.selected if entry[1] == "selected" else state.own_units()
	var defs := state.selected_defs()
	return source.filter(func(id): return entry[2].all(func(rule: String):
		return _meets(state.units[id], state.catalog.info(state.units[id]["defid"]), defs,
			rule.trim_prefix("!")) != rule.begins_with("!")))

# The selection after a select key with these matches. "half" and "one" take from a place that moves on with each
# use, "next" (engine SelectionKeyHandler.cpp, selectNumber): returns {"select": ids, "next": place}.
static func apply(action: String, matches: Array, before: Array, next: int) -> Dictionary:
	var entry: Array = FILTER_KEYS[action]
	var mode: String = entry[3] if entry.size() > 3 else ""
	if mode == "none":
		return {"select": [], "next": next}
	if mode == "add":
		return {"select": union(before, matches), "next": next}
	if mode == "" or matches.is_empty():
		return {"select": matches, "next": next}
	if mode == "one":
		next = next + 1 if next + 1 < matches.size() else 0
		return {"select": [matches[next]], "next": next}
	var count := int(matches.size() * 0.5)
	next = next if next < matches.size() else 0
	var part := []
	for i in count:
		part.append(matches[(next + i) % matches.size()])
	return {"select": part, "next": next + count}

static func _meets(unit: Dictionary, type: Dictionary, defs: Array, rule: String) -> bool:
	if rule == "same":
		return unit["defid"] in defs
	if rule == "idle":
		return unit.get("idle", false)
	if rule.begins_with("healthy:"):
		return unit.get("hp", 1.0) > rule.get_slice(":", 1).to_float() / 100.0
	if rule == "grouped":
		return unit.has("group")
	if type.is_empty():
		return false  # unbekannter Typ: keine Eigenschaft
	if rule.begins_with("name:"):
		return type["human"].contains(rule.get_slice(":", 1))
	if rule == "building":
		return not type["mobile"]
	return type.get(rule, false)

# Untaetige Bauer (gui_chili_core_selector.lua:138-142: Bauer, keine Fabrik, fertig, ohne Befehl).
static func idle_cons(state: WorldState) -> Array:
	return state.own_units().filter(func(id):
		var unit: Dictionary = state.units[id]
		var type := state.catalog.info(unit["defid"])
		return unit.get("idle", false) and type.get("builder", false) and not type["factory"] \
			and not unit["defid"] in NO_IDLE_CON)

static func commanders(state: WorldState) -> Array:
	return state.own_units().filter(func(id):
		return state.catalog.info(state.units[id]["defid"]).get("commander", false))
