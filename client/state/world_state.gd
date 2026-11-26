extends RefCounted
# Zustandsmodell ohne Szenenknoten: deutet alle Nachrichten der Bridge (Vertrag v0), haelt Karte, Einheiten,
# Auswahl und offene Ziele und erzeugt Befehle. Positionen in Protokollkoordinaten (x, Hoehe y, z).

signal map_changed
signal frame_changed(frame: int)
signal unit_added(id: int)
signal unit_changed(id: int)
signal unit_removed(id: int)
signal selection_changed(id: int)  # -1: keine
signal order_added(unit: int)
signal order_removed(unit: int)
signal command_answered(command: String, accepted: bool, code: String)  # command "-": ohne Bezug

const PROTOCOL_VERSION := 0
const ARRIVED := 40.0
const STALL_TIME := 4.0
const MAX_ID := 9007199254740992.0  # 2^53
const MAX_COORD := 1.0e6
const VISIBILITY := ["own", "ally", "enemy", "radar"]

var map_name := ""
var map_size := Vector2(8192, 8192)
var frame := 0
var units := {}   # id -> {"id": int, "defid": String, "team": int, "pos": Vector3, "dir": float, "visibility": String}
var orders := {}  # id -> {"command": String, "target": Vector3, "age": float, "still": float, "last": Vector3}
var selected := -1
var command_seq := 0
var send: Callable  # (Dictionary) -> bool, von aussen gesetzt (Verbindung)

# ---- Nachrichten (einziger Ort, der sie deutet)

func handle(msg: Dictionary) -> void:
	var version = msg.get("protocol_version")
	if not _is_number(version) or int(version) != PROTOCOL_VERSION:
		push_warning("Andere protocol_version")
		return
	match msg.get("msg"):
		"hello":
			print("hello: %s / %s / %s" % [_text(msg.get("engine")), _text(msg.get("game")), _text(msg.get("map"))])
			_hello(msg)
		"status":
			if msg.has("command_id"):
				print("status: %s: %s" % [_text(msg.get("command_id")), _text(msg.get("text"))])
				command_answered.emit(_text(msg.get("command_id")), true, "")
			elif _is_integer(msg.get("frame")):
				set_frame(int(msg["frame"]))
		"error":
			var command := _text(msg.get("command_id"), "-")
			var code := _text(msg.get("code"), "?")
			print("error: Fehler %s: %s command_id=%s" % [code, _text(msg.get("text")), command])
			fail_command(command)
			command_answered.emit(command, false, code)
		"snapshot":
			if _is_integer(msg.get("frame")):
				set_frame(int(msg["frame"]))
			var list = msg.get("units")
			if list is Array:
				var clean := []
				for u in list:
					var unit := parse_unit(u)
					if not unit.is_empty():
						clean.append(unit)
				apply_snapshot(clean)
		"unit_created":
			var unit := parse_unit(msg.get("unit"))
			if not unit.is_empty():
				apply_unit(unit)
		"unit_removed":
			if _is_integer(msg.get("id")):
				remove_unit(int(msg["id"]))

func _hello(msg: Dictionary) -> void:
	map_name = _text(msg.get("map"))
	var size = msg.get("map_size")
	if size is Array and size.size() == 2 and _is_number(size[0]) and _is_number(size[1]) \
			and size[0] > 0 and size[1] > 0 and size[0] <= MAX_COORD and size[1] <= MAX_COORD:
		map_size = Vector2(size[0], size[1])
	map_changed.emit()

# Einheit aus dem Protokoll in festen Typen; leer, wenn ungueltig.
static func parse_unit(u) -> Dictionary:
	if not u is Dictionary or not _is_integer(u.get("id")) or u["id"] < 0 or u["id"] > MAX_ID:
		return {}
	var p = u.get("pos")
	if not p is Array or p.size() != 3:
		return {}
	for c in p:
		if not _is_number(c) or absf(c) > MAX_COORD:
			return {}
	var visibility = u.get("visibility")
	if not visibility in VISIBILITY:
		return {}
	return {"id": int(u["id"]), "defid": _text(u.get("defid")),
		"team": int(u["team"]) if _is_integer(u.get("team")) else -1,
		"pos": Vector3(p[0], p[1], p[2]),
		"dir": float(u["dir"]) if _is_number(u.get("dir")) else 0.0,
		"visibility": visibility}

static func _is_number(v) -> bool:
	return (v is float or v is int) and is_finite(float(v))

static func _is_integer(v) -> bool:
	return _is_number(v) and float(v) == floorf(float(v)) and absf(float(v)) <= MAX_ID

static func _text(v, fallback := "") -> String:
	return v if v is String else fallback

# ---- Modell

func set_map(size: Vector2, name := "") -> void:
	map_size = size
	map_name = name
	map_changed.emit()

func set_frame(value: int) -> void:
	frame = value
	frame_changed.emit(value)

func position_of(id: int) -> Vector3:
	return units[id]["pos"]

func is_own(id: int) -> bool:
	return units.has(id) and units[id]["visibility"] == "own"

func own_units() -> Array:
	var own := units.keys().filter(is_own)
	own.sort()
	return own

# Vollstaendiger Sichtstand: was fehlt, ist nicht mehr sichtbar.
func apply_snapshot(list: Array) -> void:
	var seen := {}
	for u in list:
		seen[apply_unit(u)] = true
	for id in units.keys():
		if not seen.has(id):
			remove_unit(id)

func apply_unit(u: Dictionary) -> int:
	var id: int = u["id"]
	var added := not units.has(id)
	units[id] = u
	if added:
		unit_added.emit(id)
	else:
		unit_changed.emit(id)
	if not is_own(id):
		clear_order(id)
		if id == selected:
			select(-1)
	return id

func remove_unit(id: int) -> void:
	if not units.has(id):
		return
	clear_order(id)
	if id == selected:
		select(-1)
	units.erase(id)
	unit_removed.emit(id)

func clear() -> void:
	for id in units.keys():
		remove_unit(id)
	set_frame(0)

func select(id: int) -> void:
	selected = id if is_own(id) else -1
	if selected >= 0:
		print("Auswahl: ", selected)
	selection_changed.emit(selected)

# ---- Befehle

# Erzeugt und sendet move; liefert die Befehls-id, leer wenn nicht gesendet.
func request_move(unit: int, target: Vector3) -> String:
	if not is_own(unit) or not send.is_valid():
		return ""
	command_seq += 1
	# Zeitanteil haelt die id ueber Neustarts des Clients eindeutig.
	var id := "g%d-%d" % [int(Time.get_unix_time_from_system()), command_seq]
	var msg := {"protocol_version": PROTOCOL_VERSION, "msg": "command", "id": id, "seq": command_seq,
		"type": "move", "unit": unit, "target": [target.x, target.y, target.z]}
	if not send.call(msg):
		return ""
	print("move gesendet: id=%s unit=%d target=(%.1f, %.1f, %.1f)" % [id, unit, target.x, target.y, target.z])
	add_order(unit, id, target)
	return id

func add_order(unit: int, command: String, target: Vector3) -> void:
	if not units.has(unit):
		return
	clear_order(unit)
	orders[unit] = {"command": command, "target": target, "age": 0.0, "still": 0.0, "last": position_of(unit)}
	order_added.emit(unit)

func clear_order(unit: int) -> void:
	if orders.erase(unit):
		order_removed.emit(unit)

func fail_command(command: String) -> void:
	for unit in orders.keys():
		if orders[unit]["command"] == command:
			clear_order(unit)

# Ziel erledigt: angekommen, oder die Einheit steht (blockiert, anderer Befehl im Spiel).
func tick(delta: float) -> void:
	for unit in orders.keys():
		var order: Dictionary = orders[unit]
		var pos := position_of(unit)
		var target: Vector3 = order["target"]
		order["age"] += delta
		order["still"] = order["still"] + delta if pos.distance_to(order["last"]) < 0.5 else 0.0
		order["last"] = pos
		if Vector2(pos.x - target.x, pos.z - target.z).length() <= ARRIVED \
				or (order["age"] > STALL_TIME and order["still"] > STALL_TIME):
			clear_order(unit)
