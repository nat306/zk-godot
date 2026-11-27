# Wahl der Startposition vor Spielbeginn (Nachricht startbox der Bridge, protocol/PROTOCOL.md); ohne
# Szenenknoten. Punkte in Kartenkoordinaten (x, z).
extends RefCounted

const MAX_BOXES := 32
const MAX_CORNERS := 512
const MAX_POINTS := 64

var open := false
var boxes: Array = []   # [PackedVector2Array] erlaubte Flaeche, je Vieleck mindestens drei Ecken
var points: Array = []  # [Vector2] empfohlene Stellen
var chosen = null       # von den Spielregeln bestaetigte Stelle (Vector2); null: noch keine

func read(msg: Dictionary) -> void:
	clear()
	if msg.get("open") != true or not msg.get("boxes") is Array or not msg.get("points") is Array:
		return
	open = true
	for corners in msg["boxes"].slice(0, MAX_BOXES):
		if not corners is Array:
			continue
		var polygon := PackedVector2Array()
		for corner in corners.slice(0, MAX_CORNERS):
			if _numbers(corner, 2):
				polygon.append(Vector2(corner[0], corner[1]))
		if polygon.size() >= 3:
			boxes.append(polygon)
	for point in msg["points"].slice(0, MAX_POINTS):
		if _numbers(point, 2):
			points.append(Vector2(point[0], point[1]))
	if _numbers(msg.get("chosen"), 3):
		chosen = Vector2(msg["chosen"][0], msg["chosen"][2])

func clear() -> void:
	open = false
	boxes = []
	points = []
	chosen = null

# Kopie fuer die Widgets.
func copy() -> Dictionary:
	return {"open": open, "boxes": boxes.duplicate(true), "points": points.duplicate(), "chosen": chosen}

func _numbers(value, count: int) -> bool:
	return value is Array and value.size() == count \
		and value.all(func(v): return (v is float or v is int) and is_finite(v))
