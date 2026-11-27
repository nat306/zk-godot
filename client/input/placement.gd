extends RefCounted
# Platzierung eines Gebaeudes: Einrasten (16-Elmo-Raster, Extraktoren auf Metallpunkte), Drehung und
# Vorpruefung gegen Karte und sichtbare Gebaeude. Endgueltig entscheidet die Bridge (build_blocked, status.pos).

const WorldState := preload("res://state/world_state.gd")
const GRID := 16.0
const SPOT_RADIUS := 100.0
const SPACING_STEP := 16.0  # Elmos je Stufe "buildspacing" (Engine: zwei Felder zu 8)
const DEFAULT_SPACING := 4  # Zero-K "Persistent Build Spacing"
const MAX_LINE_SPOTS := 256
const Store := preload("res://widgets/host/store.gd")

var state: WorldState
var def := ""        # leer: nicht aktiv
var facing := 0
var position := Vector3.ZERO
var valid := false
var has_position := false
var spacing_path := "user://build_spacing.cfg"
var _spacings: ConfigFile = null  # gemerkter Bauabstand je Gebaeudetyp, beim ersten Zugriff gelesen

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

# Bauabstand des Gebaeudetyps (ohne defid: des gewaehlten).
func spacing(defid := "") -> int:
	if _spacings == null:
		_spacings = Store.read(spacing_path)
	var value = _spacings.get_value("spacing", def if defid == "" else defid, DEFAULT_SPACING)
	return maxi(0, int(value)) if value is int or value is float else DEFAULT_SPACING

# Bauabstand des gewaehlten Gebaeudes aendern (nie unter 0) und je Typ speichern.
func change_spacing(step: int) -> void:
	if not active():
		return
	var value := maxi(0, spacing() + step)
	_spacings.set_value("spacing", def, value)
	var err := Store.write(_spacings, spacing_path)
	if err != OK:
		push_warning("Bauabstand nicht gespeichert: %s" % error_string(err))

# Bauplaetze eines Zugs wie die Engine (GuiHandler GetBuildPositions): Reihe entlang der laengeren Achse,
# Schritt = Gebaeudeseite plus Abstand, die andere Achse anteilig; ctrl: gerade entlang der Achse.
# alt: gefuelltes Rechteck in Schlangenlinie; alt und ctrl: nur der Rand. Liefert [{"position", "valid"}].
func line(from: Vector3, to: Vector3, alt := false, ctrl := false) -> Array:
	var step := size_of(def, facing) + Vector2.ONE * spacing() * SPACING_STEP
	var start := Vector2(snappedf(from.x, GRID), snappedf(from.z, GRID))
	var delta := Vector2(snappedf(to.x, GRID), snappedf(to.z, GRID)) - start
	var nx := int((absf(delta.x) + step.x * 1.4) / step.x)
	var nz := int((absf(delta.y) + step.y * 1.4) / step.y)
	var sx := step.x if delta.x > 0.0 else -step.x
	var sz := step.y if delta.y > 0.0 else -step.y
	var rows := []  # [Anfang, Schritt, Anzahl]
	if alt and ctrl:
		if nx > 1 and nz > 1:
			rows = [[start + Vector2(0, sz), Vector2(0, sz), nz - 1],
				[start + Vector2(sx, (nz - 1) * sz), Vector2(sx, 0), nx - 1],
				[start + Vector2((nx - 1) * sx, (nz - 2) * sz), Vector2(0, -sz), nz - 1],
				[start + Vector2((nx - 2) * sx, 0), Vector2(-sx, 0), nx - 1]]
		elif nx == 1:
			rows = [[start, Vector2(0, sz), nz]]
		else:
			rows = [[start, Vector2(sx, 0), nx]]
	elif alt:
		for z in mini(nz, MAX_LINE_SPOTS):
			var back := z % 2 == 1
			rows.append([start + Vector2((nx - 1) * sx if back else 0.0, z * sz), Vector2(-sx if back else sx, 0), nx])
	elif absf(delta.x) > absf(delta.y):
		rows = [[start, Vector2(sx, 0.0 if ctrl else sx * delta.y / delta.x), nx]]
	else:
		rows = [[start, Vector2(0.0 if ctrl else sz * delta.x / (delta.y if delta.y != 0.0 else 1.0), sz), nz]]
	var out := []
	for row in rows:
		for i in row[2]:
			if out.size() >= MAX_LINE_SPOTS:
				return out
			var p: Vector2 = row[0] + row[1] * i
			var part := clampf((p - start).dot(delta) / delta.length_squared(), 0.0, 1.0) if delta != Vector2.ZERO else 0.0
			var at := Vector3(snappedf(p.x, GRID), lerpf(from.y, to.y, part), snappedf(p.y, GRID))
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
