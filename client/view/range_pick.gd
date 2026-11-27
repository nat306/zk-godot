extends RefCounted
# Eine Wahl der Reichweitenringe (range_rings.gd), auf mehrere Bilder verteilbar: work() sammelt erst die Kreise der
# Auswahl und waehlt dann nacheinander den, der am weitesten ueber die schon gewaehlten seiner Art hinausragt (jede
# Art zuerst mit ihrem groessten Kreis), bis limit erreicht ist oder keiner mehr mehr als slack seines Radius
# hinausragt. Das Ergebnis haengt nicht davon ab, wie oft work() unterbrochen wurde.

const CHUNK := 64  # so viele Einheiten oder Kreise zwischen zwei Blicken auf die Uhr

var state: RefCounted    # world_state.gd
var ids: Array           # Auswahl beim Beginn
var member := {}         # dieselbe als Menge
var sensors: Array       # Namen der Sensoren, Index = Art
var wanted: Array        # eingeschaltete Arten
var limit := 0
var slack := 0.0
var all := []            # [Einheit, Radius, Art] in Reihenfolge der Auswahl
var out := []            # gewaehlte Eintraege aus all, wichtigste zuerst
var done := false

var _next := 0           # naechste Einheit beim Sammeln
var _centers := PackedVector2Array()
var _radii := PackedFloat32Array()
var _kinds := PackedInt32Array()
var _excess := PackedFloat32Array()  # Ueberstand ueber den naechsten gewaehlten Kreis
var _open := PackedInt32Array()      # Kreise, die noch weit genug hinausragen, in alter Reihenfolge
var _count := 0          # gueltige Eintraege in _open
var _read := 0           # Durchgang durch _open: gelesen, behalten, bester
var _kept := 0
var _best := -1
var _most := 0.0
var _last := -1          # zuletzt gewaehlter Kreis

func _init(world_state: RefCounted, sensor_names: Array, kinds: Array, count: int, tolerance: float) -> void:
	state = world_state
	ids = world_state.selected.duplicate()
	for id in ids:
		member[id] = true
	sensors = sensor_names
	wanted = kinds
	limit = count
	slack = tolerance

# Arbeitet bis zur Uhrzeit until (Time.get_ticks_usec), mindestens einen Abschnitt weit.
func work(until: int) -> void:
	while _next < ids.size():
		var end := mini(_next + CHUNK, ids.size())
		while _next < end:
			_collect(ids[_next])
			_next += 1
		if Time.get_ticks_usec() >= until:
			return
	while not done:
		var end := mini(_read + CHUNK, _count)
		var chosen := _last >= 0
		var center := _centers[_last] if chosen else Vector2.ZERO
		var radius := _radii[_last] if chosen else 0.0
		var kind := _kinds[_last] if chosen else -1
		while _read < end:
			var i := _open[_read]
			_read += 1
			if _kinds[i] == kind:
				_excess[i] = minf(_excess[i], center.distance_to(_centers[i]) + _radii[i] - radius)
			var over := _excess[i]
			if over > slack * _radii[i]:
				_open[_kept] = i
				_kept += 1
				if _best < 0 or over > _most or (over == _most and _radii[i] > _radii[_best]):
					_best = i
					_most = over
		if _read >= _count:  # Durchgang zu Ende
			if _best >= 0 and out.size() < limit:
				out.append(all[_best])
				_last = _best
				_count = _kept
				_read = 0
				_kept = 0
				_best = -1
				done = out.size() >= limit
			else:
				done = true
		if Time.get_ticks_usec() >= until:
			return

# Kreise einer Einheit: der Wert der Einheit, sonst der aus dem Katalog; 0: keiner.
func _collect(id: int) -> void:
	if not state.is_own(id):  # auch: inzwischen zerstoert
		return
	var unit: Dictionary = state.units[id]
	var own: Dictionary = unit.get("sensors", {})
	var typed: Dictionary = state.catalog.info(unit["defid"]).get("sensors", {})
	var pos: Vector3 = unit["pos"]
	for kind in wanted:
		var radius: float = own.get(sensors[kind], typed.get(sensors[kind], 0.0))
		if radius > 0.0:
			_open.append(all.size())
			_count += 1
			all.append([id, radius, kind])
			_centers.append(Vector2(pos.x, pos.z))
			_radii.append(radius)
			_kinds.append(kind)
			_excess.append(INF)
