extends RefCounted
# Reichweitenringe der ausgewaehlten eigenen Einheiten (Sicht, Radar, Stoersender) und der Radar- und
# Stoersendergebaeude am Bauplatz. Waehlt hoechstens MAX Kreise aus und gibt sie als Uniform-Feld an den
# Gelaendeshader (range_rings.gdshaderinc); ohne Ringe bleibt dort nur die Abfrage ring_count.
# Einstellungen (widgets.cfg, Abschnitt [ranges]) gelten fuer die Auswahl, die Vorschau erscheint immer.

const ID := "ranges"
const SETTINGS := [
	{"schluessel": "sicht", "typ": "bool", "standard": true},
	{"schluessel": "radar", "typ": "bool", "standard": true},
	{"schluessel": "stoersender", "typ": "bool", "standard": true},
]
const MAX := 32          # wie range_rings.gdshaderinc
const SENSORS := ["los", "radar", "jammer"]  # Reihenfolge = Art im Shader
const PREVIEW := 3       # Art + PREVIEW: Vorschau am Bauplatz
const REPICK := 0.2      # s: so oft wird die Auswahl der Kreise erneuert; Mittelpunkte folgen jedes Bild
# Ueber MAX Kreisen entfaellt, wer hoechstens diesen Anteil seines Radius ueber einen gewaehlten Kreis hinausragt.
const SLACK := 0.05

var world: Node3D        # world_view.gd
var settings: RefCounted = null
var rings := PackedVector4Array()  # zuletzt gezeigte Kreise: x, z, Radius, Art
var picked := []         # [Einheit, Radius, Art] aus der Auswahl
var age := INF           # Sekunden seit der letzten Wahl
var previews := 0        # Zahl der Vorschaukreise bei der letzten Wahl
var shown: Material = null

func _init(view: Node3D) -> void:
	world = view
	view.state.selection_changed.connect(invalidate)
	view.state.catalog_changed.connect(invalidate)

func bind(store: RefCounted) -> void:
	settings = store
	settings.declare(ID, SETTINGS)
	settings.changed.connect(_setting_changed)  # Methode, kein Lambda: das hielte self und damit den Speicher fest
	invalidate()

func _setting_changed(id: String, _key: String) -> void:
	if id == ID:
		invalidate()

func invalidate() -> void:
	age = INF

func update(delta: float) -> void:
	age += delta
	var front := _preview()
	if age >= REPICK or front.size() != previews:
		age = 0.0
		previews = front.size()
		picked = _pick(MAX - front.size())
	var next := front
	for entry in picked:
		var id: int = entry[0]
		if not world.state.units.has(id):
			age = INF
			continue
		var at: Vector3 = world.views[id].position if world.views.has(id) else world.state.units[id]["pos"]
		next.append(Vector4(at.x, at.z, entry[1], entry[2]))
	_show(next)

# Reichweite eines Sensors: der Wert der Einheit, sonst der aus dem Katalog; 0: keiner.
func reach(id: int, sensor: String) -> float:
	var unit: Dictionary = world.state.units[id]
	var own: Dictionary = unit.get("sensors", {})
	if own.has(sensor):
		return own[sensor]
	return world.state.catalog.info(unit["defid"]).get("sensors", {}).get(sensor, 0.0)

func _enabled(sensor: int) -> bool:
	return settings == null or settings.value(ID, SETTINGS[sensor]["schluessel"])

# Radar- und Stoersenderringe der Bauvorschau (Gebaeude am Mauszeiger oder gezogene Reihe).
func _preview() -> PackedVector4Array:
	var out := PackedVector4Array()
	for site in world.ghost.sites():
		var type: Dictionary = world.state.catalog.info(site[0])
		if type.get("mobile", true):
			continue
		for kind in [1, 2]:
			var radius: float = type.get("sensors", {}).get(SENSORS[kind], 0.0)
			if radius > 0.0 and out.size() < MAX:
				out.append(Vector4(site[1].x, site[1].z, radius, kind + PREVIEW))
	return out

# Hoechstens room Kreise der Auswahl. Passen nicht alle, wird nacheinander der genommen, der am weitesten ueber die
# schon gewaehlten seiner Art hinausragt (jede Art zuerst mit ihrem groessten Kreis).
func _pick(room: int) -> Array:
	var all := []
	var centers := PackedVector2Array()
	var wanted := range(SENSORS.size()).filter(_enabled)
	for id in world.state.selected:
		if not world.state.is_own(id):
			continue
		var pos: Vector3 = world.state.units[id]["pos"]
		for kind in wanted:
			var radius := reach(id, SENSORS[kind])
			if radius > 0.0:
				all.append([id, radius, kind])
				centers.append(Vector2(pos.x, pos.z))
	if all.size() <= room:
		return all
	var radii := PackedFloat32Array()
	var kinds := PackedInt32Array()
	var excess := PackedFloat32Array()  # Ueberstand ueber den naechsten gewaehlten Kreis
	for entry in all:
		radii.append(entry[1])
		kinds.append(entry[2])
		excess.append(INF)
	var out := []
	while out.size() < room:
		var best := -1
		var most := 0.0
		for i in all.size():
			var over := excess[i]
			if over > SLACK * radii[i] and (best < 0 or over > most or (over == most and radii[i] > radii[best])):
				best = i
				most = over
		if best < 0:
			break
		out.append(all[best])
		var center := centers[best]
		var radius := radii[best]
		var kind := kinds[best]
		for i in all.size():
			if kinds[i] == kind:
				excess[i] = minf(excess[i], center.distance_to(centers[i]) + radii[i] - radius)
	return out

func _show(next: PackedVector4Array) -> void:
	var material: ShaderMaterial = world.terrain.surface
	if next == rings and material == shown:
		return
	rings = next
	shown = material
	material.set_shader_parameter("ring_count", rings.size())
	if rings.is_empty():
		return
	var box := Vector4(INF, INF, -INF, -INF)
	for r in rings:
		box = Vector4(minf(box.x, r.x - r.z), minf(box.y, r.y - r.z), maxf(box.z, r.x + r.z), maxf(box.w, r.y + r.z))
	var data := rings.duplicate()
	data.resize(MAX)
	material.set_shader_parameter("ring_data", data)
	material.set_shader_parameter("ring_box", box)
