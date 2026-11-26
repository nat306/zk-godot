extends RefCounted
# Erzeugt command-Nachrichten (Vertrag v1) aus der Auswahl und merkt offene Ziele im Zustand.
# Jede Funktion liefert die Befehls-id, leer wenn nichts gesendet wurde.

const WorldState := preload("res://state/world_state.gd")
const MAX_UNITS := 256

var state: WorldState
var send: Callable  # (Dictionary) -> bool, von aussen gesetzt (Verbindung)
var seq := 0

func _init(world: WorldState) -> void:
	state = world

# Ausgewaehlte eigene Einheiten, deren Typ den Befehl annimmt.
func able(type: String) -> Array:
	return state.selected.filter(func(id): return type in state.catalog.orders_of(state.units[id]["defid"]))

# Ausgewaehlte Einheiten, die def bauen koennen (factory: Fabriken, sonst mobile Bauer).
func builders(def: String, factory: bool) -> Array:
	return state.selected.filter(func(id):
		var t: Dictionary = state.catalog.info(state.units[id]["defid"])
		return not t.is_empty() and t["factory"] == factory and def in t["build_options"])

# Befehl mit Bodenziel: move, fight, patrol, attack.
func ground(type: String, point: Vector3, queue := false) -> String:
	return _send(type, able(type), {"target": _list(point)}, queue, {"target": point})

# Befehl mit Zieleinheit: attack (Gegner), repair (eigene oder verbuendete).
func on_unit(type: String, target: int, queue := false) -> String:
	if not state.units.has(target):
		return ""
	var units := able(type).filter(func(id): return id != target)
	return _send(type, units, {"target_unit": target}, queue,
		{"target": state.position_of(target), "target_unit": target})

func stop() -> String:
	return _send("stop", able("stop"), {}, false, {})

func build(def: String, point: Vector3, facing: int, queue := false) -> String:
	return _send("build", builders(def, false), {"def": def, "target": _list(point), "facing": facing}, queue,
		{"target": point, "def": def, "facing": facing})

func factory(def: String, count: int, remove := false, front := false) -> String:
	var extra := {"def": def, "count": clampi(count, 1, 100)}
	if remove:
		extra["remove"] = true
	if front:
		extra["front"] = true
	return _send("factory", builders(def, true), extra, false, {})

# Rechtsklick wie Zero-K: Gegner angreifen, beschaedigte oder unfertige eigene mit Bauer reparieren, sonst fahren.
func context(target: int, point, queue := false) -> String:
	if state.units.has(target):
		var u: Dictionary = state.units[target]
		if u["visibility"] in ["enemy", "radar"] and not able("attack").is_empty():
			return on_unit("attack", target, queue)
		if u["visibility"] in ["own", "ally"] and (u.has("build") or u.get("hp", 1.0) < 0.999) \
				and not able("repair").filter(func(id): return id != target).is_empty():
			return on_unit("repair", target, queue)
		if point == null:
			point = u["pos"]
	return "" if point == null else ground("move", point, queue)

func _send(type: String, units: Array, extra: Dictionary, queue: bool, order: Dictionary) -> String:
	if units.is_empty() or not state.can_command() or not send.is_valid():
		return ""
	units = units.slice(0, MAX_UNITS)
	seq += 1
	# Zeitanteil haelt die id ueber Neustarts des Clients eindeutig.
	var id := "g%d-%d" % [int(Time.get_unix_time_from_system()), seq]
	var msg := {"protocol_version": WorldState.PROTOCOL_VERSION, "msg": "command", "id": id, "seq": seq,
		"type": type, "units": units}
	msg.merge(extra)
	if queue:
		msg["queue"] = true
	if not send.call(msg):
		return ""
	print("%s gesendet: id=%s units=%s %s" % [type, id, units, JSON.stringify(extra)])
	if type == "stop":
		state.clear_orders(units)
	elif type != "factory":
		for unit in units:
			var entry := order.duplicate()
			entry.merge({"command": id, "type": type})
			state.add_order(unit, entry, queue)
	return id

static func _list(p: Vector3) -> Array:
	return [snappedf(p.x, 0.1), snappedf(p.y, 0.1), snappedf(p.z, 0.1)]
