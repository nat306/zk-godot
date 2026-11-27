extends RefCounted
# Erzeugt command- und select-Nachrichten (Vertrag v3) aus der Auswahl und merkt offene Ziele im Zustand.
# Jede Befehlsfunktion liefert die Befehls-id, leer wenn nichts gesendet wurde. Jede Auswahlaenderung
# geht als select an die Bridge (ADR 0011 W12), immer vor spaeteren Befehlen.

const WorldState := preload("res://state/world_state.gd")
const MAX_UNITS := 256
# Ratengrenzen der Bridge (zkg_bridge.lua): je Update hoechstens 32 Zeilen aus 8192 Byte Empfangspuffer.
const BURST_LINES := 32
const BURST_BYTES := 8000
const BURST_MS := 50

var state: WorldState
var send: Callable  # (Dictionary) -> bool, von aussen gesetzt (Verbindung)
var seq := 0
var outbox: Array = []  # [Nachricht] wartet auf das naechste Zeitfenster; Reihenfolge = seq
var burst_at := -BURST_MS
var burst_lines := 0
var burst_bytes := 0

func _init(world: WorldState) -> void:
	state = world
	state.selection_changed.connect(_mirror_selection)

# Auswahl an die Bridge; eine noch wartende aeltere Auswahl am Ende der Schlange wird ersetzt.
func _mirror_selection() -> void:
	if not send.is_valid() or state.spectator:
		return
	var msg := {"protocol_version": WorldState.PROTOCOL_VERSION, "msg": "select",
		"units": state.selected.slice(0, MAX_UNITS)}
	if not outbox.is_empty() and outbox.back()["msg"] == "select":
		outbox[outbox.size() - 1] = msg
	else:
		outbox.append(msg)
	pump()

# Neue oder verlorene Verbindung.
func reset() -> void:
	seq = 0
	outbox.clear()
	burst_at = -BURST_MS
	burst_lines = 0
	burst_bytes = 0

# Wartende Befehle senden, soweit das Zeitfenster reicht (je Bild von main.gd aufgerufen).
func pump(now := Time.get_ticks_msec()) -> void:
	while not outbox.is_empty():
		var msg: Dictionary = outbox[0]
		if msg["msg"] == "select":
			if not _take(msg, now):
				return
			outbox.pop_front()
			send.call(msg)  # ohne Verbindung hinfaellig: die neue beginnt mit leerer Auswahl
			continue
		if not state.can_command():
			outbox.pop_front()
			state.fail_command(msg["id"])
			continue
		if not _take(msg, now):
			return
		outbox.pop_front()
		if not send.call(msg):
			state.fail_command(msg["id"])

# Platz im laufenden Zeitfenster belegen.
func _take(msg: Dictionary, now: int) -> bool:
	if now - burst_at >= BURST_MS:
		burst_at = now
		burst_lines = 0
		burst_bytes = 0
	var size := JSON.stringify(msg).to_utf8_buffer().size() + 1
	if burst_lines >= BURST_LINES or (burst_lines > 0 and burst_bytes + size > BURST_BYTES):
		return false
	burst_lines += 1
	burst_bytes += size
	return true

# Ausgewaehlte eigene Einheiten, deren Typ den Befehl annimmt.
func able(type: String) -> Array:
	return state.selected.filter(func(id): return type in state.catalog.orders_of(state.units[id]["defid"]))

# Ausgewaehlte Einheiten, die def bauen koennen (factory: Fabriken, sonst mobile Bauer).
func builders(def: String, factory: bool) -> Array:
	return state.selected.filter(func(id):
		var t: Dictionary = state.catalog.info(state.units[id]["defid"])
		return not t.is_empty() and t["factory"] == factory and def in t["build_options"])

# Befehl mit Bodenziel: move, fight, patrol, attack.
# right: aus einem Rechtsklick auf die Karte (ZK-Widgets werten das aus).
func ground(type: String, point: Vector3, queue := false, right := false) -> String:
	return _send(type, able(type), _right({"target": _list(point)}, right), queue, {"target": point})

# Befehl mit Zieleinheit: attack (Gegner), repair (eigene oder verbuendete).
func on_unit(type: String, target: int, queue := false, right := false) -> String:
	if not state.units.has(target):
		return ""
	var units := able(type).filter(func(id): return id != target)
	return _send(type, units, _right({"target_unit": target}, right), queue,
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

# Befehl je Einheit aus einer gezogenen Linie: pairs [[id, Ziel], ...]. Weitere Ziele derselben Einheit
# werden angehaengt. Liefert die Anzahl der Befehle.
func formation(type: String, pairs: Array, queue := false, right := false) -> int:
	var able_now := {}
	for id in able(type):
		able_now[id] = true
	var seen := {}
	var count := 0
	for pair in pairs:
		var id: int = pair[0]
		if able_now.has(id) and _send(type, [id], _right({"target": _list(pair[1])}, right), queue or seen.has(id),
				{"target": pair[1]}) != "":
			seen[id] = true
			count += 1
	return count

# Befehl eines Rechtsklicks auf target (-1: Boden): "attack", "repair" oder "move".
func context_type(target: int) -> String:
	if state.units.has(target):
		var u: Dictionary = state.units[target]
		if u["visibility"] in ["enemy", "radar"] and not able("attack").is_empty():
			return "attack"
		if u["visibility"] in ["own", "ally"] and (u.has("build") or u.get("hp", 1.0) < 0.999) \
				and not able("repair").filter(func(id): return id != target).is_empty():
			return "repair"
	return "move"

# Rechtsklick wie Zero-K: Gegner angreifen, beschaedigte oder unfertige eigene mit Bauer reparieren, sonst fahren.
func context(target: int, point, queue := false) -> String:
	var type := context_type(target)
	if type != "move":
		return on_unit(type, target, queue, true)
	if point == null and state.units.has(target):
		point = state.units[target]["pos"]
	return "" if point == null else ground("move", point, queue, true)

# Befehl aus dem Befehlskatalog (cmd mit ZK-ID) fuer die gewaehlten Einheiten, die ihn anbieten.
# options: "alt", "ctrl", "meta", "right" (bool).
func cmd(command: int, params := [], queue := false, options := {}) -> String:
	var entry := state.catalog.command(command)
	if entry.is_empty() or entry["disabled"]:
		return ""
	var units := state.selected.filter(func(id): return id in entry["units"])
	var extra := {"cmd": command, "params": params}
	for name in ["alt", "ctrl", "meta", "right"]:
		if options.get(name) == true:
			extra[name] = true
	return _send("cmd", units, extra, queue, {})

# Zustandsknopf auf einen absoluten Wert setzen (key: Befehls-ID oder Aktionsname).
func set_state(key, value: int) -> String:
	var entry := state.catalog.command(key)
	if not entry.has("states") or value < 0 or value >= entry["states"].size():
		return ""
	return cmd(entry["id"], [value])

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
	if outbox.is_empty() and _take(msg, Time.get_ticks_msec()):
		if not send.call(msg):
			return ""
	else:
		outbox.append(msg)
	print("%s gesendet: id=%s units=%s %s" % [type, id, units, JSON.stringify(extra)])
	if type == "stop":
		state.clear_orders(units)
	elif type == "cmd":
		# Ziele aus dem Befehlskatalog zeigt der Client nicht; ein Zustand laesst offene Ziele stehen.
		if not queue and not state.catalog.command(extra["cmd"]).has("states"):
			state.clear_orders(units)
	elif type != "factory":
		for unit in units:
			var entry := order.duplicate()
			entry.merge({"command": id, "type": type})
			state.add_order(unit, entry, queue)
	return id

static func _right(extra: Dictionary, right: bool) -> Dictionary:
	if right:
		extra["right"] = true
	return extra

static func _list(p: Vector3) -> Array:
	return [snappedf(p.x, 0.1), snappedf(p.y, 0.1), snappedf(p.z, 0.1)]
