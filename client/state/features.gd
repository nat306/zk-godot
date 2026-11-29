extends RefCounted
## Map features the player can see: wrecks, debris heaps and the like (PROTOCOL.md, snapshot.features).

## added: ids that are new or replaced (data in items); removed: ids that are gone; full: drop everything first.
signal changed(added: Array, removed: Array, full: bool)

const MAX_ITEMS := 4000
const MAX_NAME := 64
const MAX_COORD := 1.0e6
const MAX_SIZE := 4096.0

var items := {}  # id -> {"model": String, "pos": Vector2 (x, z), "dir": float, "size": float}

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
			items[id] = {"model": e[1], "pos": Vector2(e[2], e[3]), "dir": float(e[4]), "size": float(e[5])}
			added.append(id)
	if full or not added.is_empty() or not removed.is_empty():
		changed.emit(added, removed, full)

func clear() -> void:
	if items.is_empty():
		return
	items.clear()
	changed.emit([], [], true)

static func _is_id(v) -> bool:
	return _num(v) and v >= 0 and v <= 2147483647 and float(v) == floorf(float(v))

static func _num(v) -> bool:
	return (v is float or v is int) and is_finite(float(v))

static func _valid(e) -> bool:
	return e is Array and e.size() == 6 and _is_id(e[0]) and e[1] is String and e[1] != "" \
			and (e[1] as String).length() <= MAX_NAME and _num(e[2]) and absf(e[2]) <= MAX_COORD \
			and _num(e[3]) and absf(e[3]) <= MAX_COORD and _num(e[4]) and absf(e[4]) <= 100.0 \
			and _num(e[5]) and e[5] >= 0 and e[5] <= MAX_SIZE
