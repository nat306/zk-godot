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
# Build height as ZK gui_persistent_build_height.lua: steps and default in elmos, remembered per building type.
const HEIGHT_STEP := 20
const DEFAULT_HEIGHT := 40
var height := DEFAULT_HEIGHT  # of the selected building
var height_toggled := false   # switched on with the toggle key or Alt
var option := Callable()      # settings of input/controls.gd
var ground := Callable()      # point -> point on the terrain (view/world_view.gd)
var height_path := "user://build_height.cfg"
var _heights: ConfigFile = null

func _init(world: WorldState) -> void:
	state = world

func active() -> bool:
	return def != ""

func start(defid: String) -> void:
	def = defid
	has_position = false
	valid = false
	_load_height()

func cancel() -> void:
	def = ""
	has_position = false
	height_toggled = false  # ZK: leaving the build command ends the height mode

func rotate(step: int) -> void:
	facing = posmod(facing + step, 4)
	if has_position:
		valid = _judge(position)

# ---- Build height (ZK gui_persistent_build_height.lua)

# Is the height mode on? With the setting "enterSetHeightWithB" off it always is while placing.
func height_mode() -> bool:
	return active() and (height_toggled or not _option("enterSetHeightWithB", true))

func toggle_height() -> void:
	if active():
		height_toggled = not height_toggled
		_load_height()

# Raise (1) or lower (-1) while the mode is on; otherwise the key does nothing.
func change_height(step: int) -> void:
	if not height_mode():
		return
	height += step * HEIGHT_STEP
	if _heights == null:
		_heights = Store.read(height_path)
	_heights.set_value("height", def, height)
	var err := Store.write(_heights, height_path)
	if err != OK:
		push_warning("Build height not saved: %s" % error_string(err))

# Alt+wheel: the first notch only switches the mode on, as ZK reloads the remembered height then.
func wheel_height(step: int) -> void:
	if not active():
		return
	var was := height_mode()
	height_toggled = true
	if was:
		change_height(step)
	else:
		_load_height()

# Over water and the building can float: the height counts from the water surface.
func floating() -> bool:
	return has_position and state.catalog.info(def).get("floats", false) and ground.is_valid() \
		and ground.call(position).y < 0.0

# Must this click terraform whatever the ground is like (ZK MousePress)? Then there are no rows. With height 0
# on solid ground the bridge decides by the engine's build test.
func forces_height() -> bool:
	return height_mode() and (height != 0 or floating())

# Height at which the building would stand, for the preview. The bridge also applies the water depth limit.
func level() -> float:
	var base: float = ground.call(position).y if ground.is_valid() else position.y
	if floating():
		return 2.0 if height == 0 else float(height)
	return base + height

func _load_height() -> void:
	if _heights == null:
		_heights = Store.read(height_path)
	var value = _heights.get_value("height", def, DEFAULT_HEIGHT)
	height = int(value) if value is int or value is float else DEFAULT_HEIGHT

func _option(key: String, fallback: bool) -> bool:
	return option.call(key) if option.is_valid() else fallback

# In height mode only the map border counts: terraforming makes the ground buildable.
func _judge(at: Vector3) -> bool:
	return _free(at, {} if height_mode() else _taken(_rect(at)))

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
		# ZK height mode snaps an extractor to the closest spot at any distance.
		if height_mode() or Vector2(best.x - p.x, best.z - p.z).length() <= SPOT_RADIUS:
			position = Vector3(best.x, best.y, best.z)
			valid = _judge(position)
		else:
			position = p
			valid = false  # Extraktor nur auf einem Metallpunkt
		return
	if height_mode():
		# ZK widget:Update: buildings with an odd number of 16 elmo squares stand half a square off the grid.
		var size := size_of(def, facing)
		var odd := Vector2(fmod(size.x / GRID, 2.0), fmod(size.y / GRID, 2.0)) * 8.0
		position = Vector3(floorf((p.x + 8.0 - odd.x) / GRID) * GRID + odd.x, p.y,
			floorf((p.z + 8.0 - odd.y) / GRID) * GRID + odd.y)
	else:
		position = Vector3(snappedf(p.x, GRID), p.y, snappedf(p.z, GRID))
	valid = _judge(position)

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
