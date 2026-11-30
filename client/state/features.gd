extends RefCounted
## Map features the player can see: wrecks, debris heaps and the like (PROTOCOL.md, snapshot.features).

## added: ids that are new or replaced (data in items); removed: ids that are gone; full: drop everything first.
signal changed(added: Array, removed: Array, full: bool)
## Known features (not among "added" of the same report) whose metal or energy changed.
signal resources_changed(ids: Array)

const MAX_ITEMS := 8000  # the bridge reports up to 4000 wrecks and 4000 other features with resources
const MAX_RESOURCE := 1.0e9
const MAX_NAME := 64
const MAX_COORD := 1.0e6
const MAX_SIZE := 4096.0

var items := {}  # id -> {"model": String, "pos": Vector2 (x, z), "dir": float, "size": float,
                 #        "metal": float, "energy": float}
var revision := 0  # grows with every report that changes items

func apply(value) -> void:
	if not value is Dictionary:
		return
	var full: bool = value.get("full") == true
	var removed: Array = []
	if full:
		items.clear()
	var gone = value.get("remove")
	if gone is Array:
		for id in gone:
			if _is_id(id) and items.erase(int(id)):
				removed.append(int(id))
	var added: Array = []
	var fresh = value.get("add")
	if fresh is Array:
		for e in fresh:
			if not _valid(e):
				continue
			var id := int(e[0])
			if items.size() >= MAX_ITEMS and not items.has(id):
				continue
			items[id] = {"model": e[1], "pos": Vector2(e[2], e[3]), "dir": float(e[4]), "size": float(e[5]),
					"metal": 0.0, "energy": 0.0}
			added.append(id)
	var updated: Array = []
	var rows = value.get("res")
	if rows is Array:
		var fresh_ids := {}
		for id in added:
			fresh_ids[id] = true
		for row in rows:
			if not _valid_resources(row) or not items.has(int(row[0])):
				continue
			var item: Dictionary = items[int(row[0])]
			item["metal"] = float(row[1])
			item["energy"] = float(row[2])
			if not fresh_ids.has(int(row[0])):
				updated.append(int(row[0]))
	if full or not added.is_empty() or not removed.is_empty():
		revision += 1
		changed.emit(added, removed, full)
	if not updated.is_empty():
		revision += 1
		resources_changed.emit(updated)

## Metal and energy of the features closer than radius to center (map x, z): {"metal", "energy"}.
func sum_in(center: Vector2, radius: float) -> Dictionary:
	var metal := 0.0
	var energy := 0.0
	var limit := radius * radius
	for item: Dictionary in items.values():
		if (item["pos"] as Vector2).distance_squared_to(center) < limit:
			metal += item["metal"]
			energy += item["energy"]
	return {"metal": metal, "energy": energy}

func clear() -> void:
	if items.is_empty():
		return
	items.clear()
	revision += 1
	changed.emit([], [], true)

static func _valid_resources(row) -> bool:
	return row is Array and row.size() == 3 and _is_id(row[0]) and _num(row[1]) and row[1] >= 0 \
			and row[1] <= MAX_RESOURCE and _num(row[2]) and row[2] >= 0 and row[2] <= MAX_RESOURCE

static func _is_id(v) -> bool:
	return _num(v) and v >= 0 and v <= 2147483647 and float(v) == floorf(float(v))

static func _num(v) -> bool:
	return (v is float or v is int) and is_finite(float(v))

static func _valid(e) -> bool:
	return e is Array and e.size() == 6 and _is_id(e[0]) and e[1] is String and e[1] != "" \
			and (e[1] as String).length() <= MAX_NAME and _num(e[2]) and absf(e[2]) <= MAX_COORD \
			and _num(e[3]) and absf(e[3]) <= MAX_COORD and _num(e[4]) and absf(e[4]) <= 100.0 \
			and _num(e[5]) and e[5] >= 0 and e[5] <= MAX_SIZE
