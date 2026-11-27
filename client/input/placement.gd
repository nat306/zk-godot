extends RefCounted
# Platzierung eines Gebaeudes: Einrasten (16-Elmo-Raster, Extraktoren auf Metallpunkte), Drehung und
# Vorpruefung gegen Karte und sichtbare Gebaeude. Endgueltig entscheidet die Bridge (build_blocked, status.pos).

const WorldState := preload("res://state/world_state.gd")
const GRID := 16.0
const SPOT_RADIUS := 100.0
const SPACING_STEP := 16.0  # Elmos je Stufe "buildspacing" (Engine: zwei Felder zu 8)
const DEFAULT_SPACING := 4  # Zero-K "Persistent Build Spacing", ohne default_spacing im Katalog
const MAX_LINE_SPOTS := 256
const CELL := 256.0  # Rasterzelle der Belegungspruefung in Elmos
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
		valid = _free(position, _taken(_rect(position)))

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
			valid = _free(position, _taken(_rect(position)))
		else:
			position = p
			valid = false  # Extraktor nur auf einem Metallpunkt
		return
	position = Vector3(snappedf(p.x, GRID), p.y, snappedf(p.z, GRID))
	valid = _free(position, _taken(_rect(position)))

# Extraktoren stehen auf Metallpunkten und werden einzeln gesetzt.
func lines() -> bool:
	return active() and not state.catalog.info(def).get("extractor", false)

# Bauabstand des Gebaeudetyps (ohne defid: des gewaehlten): der gemerkte, sonst der des Katalogs.
func spacing(defid := "") -> int:
	if _spacings == null:
		_spacings = Store.read(spacing_path)
	var type := def if defid == "" else defid
	var fallback: int = state.catalog.info(type).get("default_spacing", DEFAULT_SPACING)
	var value = _spacings.get_value("spacing", type, fallback)
	return maxi(0, int(value)) if value is int or value is float else fallback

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
	var spots := []
	for row in rows:
		for i in mini(row[2], MAX_LINE_SPOTS - spots.size()):
			var p: Vector2 = row[0] + row[1] * i
			var part := clampf((p - start).dot(delta) / delta.length_squared(), 0.0, 1.0) if delta != Vector2.ZERO else 0.0
			spots.append(Vector3(snappedf(p.x, GRID), lerpf(from.y, to.y, part), snappedf(p.y, GRID)))
	if spots.is_empty():
		return []
	var area := _rect(spots[0])
	for at in spots:
		area = area.merge(_rect(at))
	var taken := _taken(area)  # einmal je Aufruf: die Vorschau rechnet je Bild
	return spots.map(func(at): return {"position": at, "valid": _free(at, taken)})

# Grundflaeche des gewaehlten Gebaeudes an at.
func _rect(at: Vector3) -> Rect2:
	var size := size_of(def, facing)
	return Rect2(Vector2(at.x, at.z) - size * 0.5, size)

# Auf der Karte und frei von taken (aus _taken).
func _free(at: Vector3, taken: Dictionary) -> bool:
	var half := size_of(def, facing) * 0.5
	if at.x < half.x or at.z < half.y or at.x > state.map_size.x - half.x or at.z > state.map_size.y - half.y:
		return false
	var own := _rect(at)
	for cell in _cells(own):
		for other in taken.get(cell, []):
			if own.intersects(other):  # Beruehren ist erlaubt
				return false
	return true

# Belegte Flaechen, die area schneiden, je Rasterzelle: Zelle -> [Rect2]. Sichtbare Gebaeude und geplante
# Bauplaetze; denselben Platz haben oft viele Bauer vorgemerkt, er zaehlt einmal.
func _taken(area: Rect2) -> Dictionary:
	var found := {}
	for id in state.units:
		var u: Dictionary = state.units[id]
		var type: Dictionary = state.catalog.info(u["defid"])
		if u["visibility"] == "radar" or type.is_empty() or type["mobile"]:
			continue
		_add(found, area, u["pos"], size_of(u["defid"], 0))
	for unit in state.orders:
		for o in state.orders[unit]:
			if o["type"] == "build":
				_add(found, area, o["target"], size_of(o["def"], o["facing"]))
	var cells := {}
	for rect in found:
		for cell in _cells(rect):
			if not cells.has(cell):
				cells[cell] = []
			cells[cell].append(rect)
	return cells

static func _add(found: Dictionary, area: Rect2, at: Vector3, size: Vector2) -> void:
	var rect := Rect2(Vector2(at.x, at.z) - size * 0.5, size)
	if rect.intersects(area):
		found[rect] = true

static func _cells(rect: Rect2) -> Array:
	var out := []
	for x in range(floori(rect.position.x / CELL), floori(rect.end.x / CELL) + 1):
		for z in range(floori(rect.position.y / CELL), floori(rect.end.y / CELL) + 1):
			out.append(Vector2i(x, z))
	return out
