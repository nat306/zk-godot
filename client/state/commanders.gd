# Commanderwahl vor Spielbeginn (Nachricht commanders der Bridge, protocol/PROTOCOL.md); ohne Szenenknoten.
extends RefCounted

const MAX_OPTIONS := 32

var open := false
var options: Array = []  # {"id", "name", "def", "chassis"} in der Reihenfolge der Bridge
var default_id := ""     # gilt ohne Wahl; leer: nicht angeboten
var chosen := ""         # von den Spielregeln bestaetigte Wahl; leer: noch keine

func read(msg: Dictionary) -> void:
	clear()
	var list = msg.get("options")
	if msg.get("open") != true or not list is Array:
		return
	for o in list.slice(0, MAX_OPTIONS):
		if not o is Dictionary or not ["id", "def"].all(func(k): return o.get(k) is String and o[k] != ""):
			continue
		if offers(o["id"]):
			continue
		var label = o.get("name")
		var chassis = o.get("chassis")
		options.append({"id": o["id"], "def": o["def"], "name": label if label is String and label != "" else o["id"],
			"chassis": chassis if chassis is String else ""})
	open = not options.is_empty()
	default_id = _offered(msg.get("default"))
	chosen = _offered(msg.get("chosen"))

func clear() -> void:
	open = false
	options = []
	default_id = ""
	chosen = ""

func offers(id: String) -> bool:
	return options.any(func(o): return o["id"] == id)

# Kopie fuer die Widgets.
func copy() -> Dictionary:
	return {"open": open, "options": options.duplicate(true), "default": default_id, "chosen": chosen}

func _offered(id) -> String:
	return id if id is String and offers(id) else ""
