extends RefCounted
# Zustandsmodell ohne Szenenknoten: Karte, Einheiten, Auswahl, offene Ziele.
# Positionen in Protokollkoordinaten (x, Hoehe y, z).

signal map_changed
signal frame_changed(frame: int)
signal unit_added(id: int)
signal unit_updated(id: int)
signal unit_removed(id: int)
signal selection_changed(id: int)  # -1: keine
signal order_added(unit: int)
signal order_removed(unit: int)

const ARRIVED := 40.0
const STALL_TIME := 4.0

var map_size := Vector2(8192, 8192)
var frame := 0
var units := {}   # id -> Dictionary aus dem Protokoll
var orders := {}  # id -> {"command": String, "target": Vector3, "age": float, "still": float, "last": Vector3}
var selected := -1

func set_map(size: Vector2) -> void:
	map_size = size
	map_changed.emit()

func set_frame(value: int) -> void:
	frame = value
	frame_changed.emit(value)

func position_of(id: int) -> Vector3:
	var p: Array = units[id]["pos"]
	return Vector3(p[0], p[1], p[2])

func is_own(id: int) -> bool:
	return units.has(id) and units[id].get("visibility") == "own"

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
	var id := int(u["id"])
	var added := not units.has(id)
	units[id] = u
	if added:
		unit_added.emit(id)
	else:
		unit_updated.emit(id)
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
