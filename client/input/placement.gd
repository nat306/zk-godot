extends RefCounted
# Platzierung eines Gebaeudes: Einrasten (16-Elmo-Raster, Extraktoren auf Metallpunkte), Drehung und
# Vorpruefung gegen Karte und sichtbare Gebaeude. Endgueltig entscheidet die Bridge (build_blocked, status.pos).

const WorldState := preload("res://state/world_state.gd")
const GRID := 16.0
const SPOT_RADIUS := 100.0
const LINE_GAP := 4 * GRID  # Abstand in Bauzeilen (Zero-K-Voreinstellung "buildspacing" 4)
const MAX_LINE_SPOTS := 100

var state: WorldState
var def := ""        # leer: nicht aktiv
var facing := 0
var position := Vector3.ZERO
var valid := false
var has_position := false

func _init(world: WorldState) -> void:
	state = world

func active() -> bool:
	return def != ""

func start(defid: String) -> void:
	def = defid
	has_position = false
	valid = false

func cancel() -> void:
	def = ""
	has_position = false

func rotate(step: int) -> void:
	facing = posmod(facing + step, 4)
	if has_position:
		valid = _free(position)

# Seiten des Fussabdrucks; bei facing 1 und 3 vertauscht.
func size_of(defid: String, turn: int) -> Vector2:
	var foot: Vector2 = state.catalog.info(defid).get("footprint", Vector2(32, 32))
	return Vector2(foot.y, foot.x) if turn % 2 == 1 else foot

func aim(point) -> void:
	has_position = active() and point != null
	if not has_position:
		valid = false
		return
	var p: Vector3 = point
	if state.catalog.info(def).get("extractor", false) and not state.catalog.spots.is_empty():
		var best: Vector4 = state.catalog.spots[0]
		for s in state.catalog.spots:
			if Vector2(s.x - p.x, s.z - p.z).length() < Vector2(best.x - p.x, best.z - p.z).length():
				best = s
		if Vector2(best.x - p.x, best.z - p.z).length() <= SPOT_RADIUS:
			position = Vector3(best.x, best.y, best.z)
			valid = _free(position)
		else:
			position = p
			valid = false  # Extraktor nur auf einem Metallpunkt
		return
	position = Vector3(snappedf(p.x, GRID), p.y, snappedf(p.z, GRID))
	valid = _free(position)

# Extraktoren stehen auf Metallpunkten und werden einzeln gesetzt.
func lines() -> bool:
	return active() and not state.catalog.info(def).get("extractor", false)

# Bauplaetze einer gezogenen Reihe wie Zero-K: Schritt entlang der laengeren Achse (Gebaeudeseite plus
# Abstand), die andere Achse anteilig. Liefert [{"position", "valid"}], der erste liegt am Anfang.
func line(from: Vector3, to: Vector3) -> Array:
	var side := size_of(def, facing)
	var delta := Vector2(to.x - from.x, to.z - from.z)
	var wide := absf(delta.x) >= absf(delta.y)
	var reach := absf(delta.x if wide else delta.y)
	var step := (side.x if wide else side.y) + LINE_GAP
	var out := []
	for i in mini(int(reach / step) + 1, MAX_LINE_SPOTS):
		var p := from.lerp(to, i * step / reach if reach > 0.0 else 0.0)
		var at := Vector3(snappedf(p.x, GRID), p.y, snappedf(p.z, GRID))
		out.append({"position": at, "valid": _free(at)})
	return out

func _free(at: Vector3) -> bool:
	var half := size_of(def, facing) * 0.5
	if at.x < half.x or at.z < half.y or at.x > state.map_size.x - half.x or at.z > state.map_size.y - half.y:
		return false
	for id in state.units:
		var u: Dictionary = state.units[id]
		var type: Dictionary = state.catalog.info(u["defid"])
		if u["visibility"] == "radar" or type.is_empty() or type["mobile"]:
			continue
		if _overlap(at, half, u["pos"], size_of(u["defid"], 0) * 0.5):
			return false
	# Auch geplante Bauplaetze gelten als belegt.
	for unit in state.orders:
		for o in state.orders[unit]:
			if o["type"] == "build" and _overlap(at, half, o["target"], size_of(o["def"], o["facing"]) * 0.5):
				return false
	return true

static func _overlap(a: Vector3, ha: Vector2, b: Vector3, hb: Vector2) -> bool:
	return absf(a.x - b.x) < ha.x + hb.x and absf(a.z - b.z) < ha.y + hb.y
