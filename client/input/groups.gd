extends RefCounted
# Kontrollgruppen 0-9 wie Zero-K. Die Gruppen fuehrt die Engine (Snapshot-Feld group); hier steht nur, was ein
# Tastendruck auf die Ziffer bewirkt: Engine UI/Groups/GroupHandler.cpp GroupCommand und das ZK-Widget
# LuaUI/Widgets/gui_group_recall_fix.lua, dessen Tastenereignisse der Engine die Eingaben des Clients nicht
# sehen.

const WorldState := preload("res://state/world_state.gd")
# gui_group_recall_fix.lua:24-36: die Kamera faehrt erst beim zweiten Druck innerhalb von 0,4 s.
const RECALL_MS := 400

var last := -1
var last_ms := 0

static func members(state: WorldState, number: int) -> Array:
	return state.own_units().filter(func(id): return state.units[id].get("group", -1) == number)

# Wirkung der Taste: {"assign": anhaengen (bool)}, {"select": Einheiten}, {"camera": Einheiten} oder {}.
func press(state: WorldState, number: int, ctrl: bool, shift: bool, alt: bool, meta: bool, now: int) -> Dictionary:
	if ctrl:
		# Ctrl setzt die Gruppe auf die Auswahl, Ctrl+Shift nimmt die Auswahl dazu.
		return {"assign": shift}
	if alt:
		return {}  # Alt+Ziffer ist in ZK die automatische Gruppe (unit_auto_group.lua), hier ohne Wirkung
	var group := members(state, number)
	var same := not group.is_empty() and state.selected == group  # beide nach ID sortiert
	var quick := last == number and now - last_ms < RECALL_MS
	if not meta:
		last = number
		last_ms = now
	if group.is_empty():
		return {}
	if shift:
		return {"select": state.selected + group.filter(func(id): return not id in state.selected)}
	if not same:
		return {"select": group}
	return {"camera": group} if quick or meta else {}
