extends RefCounted
# Reichweitenringe der ausgewaehlten eigenen Einheiten (Sicht, Radar, Stoersender) und der Radar- und
# Stoersendergebaeude am Bauplatz. Waehlt hoechstens MAX Kreise aus und gibt sie als Uniform-Feld an den
# Gelaendeshader (range_rings.gdshaderinc); ohne Ringe bleibt dort nur die Abfrage ring_count.
# Einstellungen (widgets.cfg, Abschnitt [ranges]) gelten fuer die Auswahl, die Vorschau erscheint immer.

const RangePick := preload("res://view/range_pick.gd")
const ID := "ranges"
const SETTINGS := [
	{"schluessel": "sicht", "typ": "bool", "standard": true},
	{"schluessel": "radar", "typ": "bool", "standard": true},
	{"schluessel": "stoersender", "typ": "bool", "standard": true},
]
const MAX := 32          # wie range_rings.gdshaderinc
const SENSORS := ["los", "radar", "jammer"]  # Reihenfolge = Art im Shader
const PREVIEW := 3       # Art + PREVIEW: Vorschau am Bauplatz
const REPICK := 0.2      # s nach einer Wahl bis zur naechsten, nur bei neuem Spielbild; Mittelpunkte folgen jedes Bild
const BUDGET := 800      # us: so lange arbeitet die Wahl je Bild (range_pick.gd), der Rest folgt in den naechsten
# Ueber MAX Kreisen entfaellt, wer hoechstens diesen Anteil seines Radius ueber einen gewaehlten Kreis hinausragt.
const SLACK := 0.05

var world: Node3D        # world_view.gd
var settings: RefCounted = null
var rings := PackedVector4Array()  # zuletzt gezeigte Kreise: x, z, Radius, Art
var picked := []         # [Einheit, Radius, Art] aus der Auswahl, wichtigste zuerst
var every := []          # alle Kreise der Auswahl, wenn es hoechstens MAX sind
var job: RangePick = null  # laufende Wahl
var budget := BUDGET
var age := 0.0           # Sekunden seit der letzten fertigen Wahl
var frame := -1          # Spielbild beim Beginn der letzten Wahl
var stale := true        # Auswahl, Einstellungen oder Katalog sind neuer als die letzte Wahl
var fresh := true        # die laufende Wahl gilt einer neuen Anfrage: Zwischenstaende zeigen
var reselected := true
var current := {}        # ausgewaehlte Einheiten als Menge
var shown: Material = null

func _init(view: Node3D) -> void:
	world = view
	view.state.selection_changed.connect(_selection_changed)
	view.state.catalog_changed.connect(invalidate)

func bind(store: RefCounted) -> void:
	settings = store
	settings.declare(ID, SETTINGS)
	settings.changed.connect(_setting_changed)  # Methode, kein Lambda: das hielte self und damit den Speicher fest
	invalidate()

func _setting_changed(id: String, _key: String) -> void:
	if id == ID:
		invalidate()

func _selection_changed() -> void:
	reselected = true  # ausgewertet hoechstens einmal je Bild

# Einstellungen oder Katalog geaendert: neu waehlen, Abgeschaltetes sofort weg.
func invalidate() -> void:
	job = null
	stale = true
	fresh = true
	var on := func(entry): return _enabled(entry[2])
	picked = picked.filter(on)
	every = every.filter(on)

func update(delta: float) -> void:
	age += delta
	var next := _preview()
	var room := MAX - next.size()
	if room > 0:  # sonst fuellt die Vorschau alles: keine Wahl
		_choose()
		var entries := every if not every.is_empty() and every.size() <= room else picked.slice(0, room)
		for entry in entries:
			var id: int = entry[0]
			if not world.state.units.has(id):
				continue
			var at: Vector3 = world.views[id].position if world.views.has(id) else world.state.units[id]["pos"]
			next.append(Vector4(at.x, at.z, entry[1], entry[2]))
	_show(next)

# Fuehrt die Wahl um hoechstens budget Mikrosekunden weiter und beginnt bei Bedarf eine neue.
func _choose() -> void:
	if reselected:
		_reselect()
	if job == null:
		if not stale and (age < REPICK or world.state.frame == frame):
			return
		job = _new_pick(MAX)
		current = job.member
		frame = world.state.frame
		stale = false
	job.work(Time.get_ticks_usec() + budget)
	if job.done:
		picked = _selected(job.out)
		every = _selected(job.all) if job.all.size() <= MAX else []
		job = null
		fresh = false
		age = 0.0
	elif fresh and not job.out.is_empty() and job.out.size() >= maxi(picked.size(), every.size()):
		picked = _selected(job.out)  # wichtigste zuerst: Ringe erscheinen nach und nach
		every = []

# Neue Auswahl: Abgewaehltes sofort weg. Kamen Einheiten dazu oder fiel mehr als ein Zehntel weg, beginnt die Wahl
# neu; sonst (Verluste im Gefecht) laeuft sie zu Ende, damit sie nicht staendig von vorn beginnt.
func _reselect() -> void:
	reselected = false
	var now := {}
	var added := false
	for id in world.state.selected:
		now[id] = true
		added = added or not current.has(id)
	if added or now.size() * 10 < (current.size() if job == null else job.ids.size()) * 9:
		job = null
		fresh = true
	current = now
	stale = true
	picked = _selected(picked)
	every = _selected(every)

func _selected(entries: Array) -> Array:
	return entries.filter(func(entry): return current.has(entry[0]))

func _new_pick(limit: int) -> RangePick:
	return RangePick.new(world.state, SENSORS, range(SENSORS.size()).filter(_enabled), limit, SLACK)

# Hoechstens room Kreise der Auswahl in einem Zug (Tests und Messung; im Spiel verteilt _choose die Arbeit).
func _pick(room: int) -> Array:
	if room <= 0:
		return []
	var pick := _new_pick(room)
	pick.work(9223372036854775807)
	return pick.all if pick.all.size() <= room else pick.out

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
