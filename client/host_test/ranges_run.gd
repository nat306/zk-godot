extends SceneTree
# Reichweitenringe (view/range_rings.gd, range_rings.gdshaderinc, tests/test_ranges.py).
# Ohne Argument: startet main.tscn ohne Bridge, speist Nachrichten ein und prueft die Kreise am Bodenmaterial.
# --render (mit Grafik): rendert Gelaende und flachen Boden senkrecht von oben und prueft Bildpunkte.

const RangeRings := preload("res://view/range_rings.gd")
const WorldState := preload("res://state/world_state.gd")
const MAP := Vector2(1280, 512)
const IMAGE := Vector2i(640, 256)  # 2 Elmos je Bildpunkt
const SIGHT := 0
const RADAR := 1
const JAMMER := 2

var checks := 0
var failed := false
var finished := false
var main: Node
var viewport: SubViewport

# Nur fuer --render: was range_rings.gd beim Zeigen von der Darstellung braucht.
class Stub extends Node3D:
	var state := WorldState.new()
	var terrain := {"surface": null}

func _init() -> void:
	if "--render" in OS.get_cmdline_user_args():
		_render.call_deferred()
	else:
		_logic.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	print("RANGES %s: %s" % ["ok" if ok else "FAIL", text])
	failed = failed or not ok

func _done() -> void:
	_check(finished, "alle Teile durchgelaufen")
	if not failed:
		print("RANGES OK: %d Pruefungen" % checks)
	quit(1 if failed else 0)

func _frames(n := 2) -> void:
	for i in n:
		await process_frame

# ---- Modell und Wahl der Kreise im echten Client

func _send(kind: String, fields: Dictionary) -> void:
	var msg := fields.merged({"protocol_version": WorldState.PROTOCOL_VERSION, "msg": kind})
	main.state.handle(JSON.parse_string(JSON.stringify(msg)))

func _type(sensors, mobile := true, builds := []) -> Dictionary:
	var t := {"human": "x", "mobile": mobile, "builder": not builds.is_empty(), "footprint": [32, 32],
		"build_options": builds, "orders": ["move", "stop"]}
	if sensors != null:
		t["sensors"] = sensors
	return t

func _unit(id: int, def: String, x: float, z: float, over := {}) -> Dictionary:
	return {"id": id, "defid": def, "team": 0, "pos": [x, 0, z], "visibility": "own"}.merged(over, true)

func _snap(units: Array) -> void:
	main.state.set_frame(main.state.frame + 1)
	_send("snapshot", {"frame": main.state.frame, "units": units})

# Gezeigte Kreise, wie sie am Material stehen: [x, z, Radius, Art].
func _shown() -> Array:
	var material: ShaderMaterial = main.view.terrain.surface
	var count = material.get_shader_parameter("ring_count")
	var out := []
	if count == null or count == 0:
		return out
	var data: PackedVector4Array = material.get_shader_parameter("ring_data")
	var box: Vector4 = material.get_shader_parameter("ring_box")
	for i in count:
		var r := data[i]
		out.append(r)
		if r.x - r.z < box.x or r.y - r.z < box.y or r.x + r.z > box.z or r.y + r.z > box.w:
			_check(false, "Kreis %s ausserhalb der Huelle %s" % [r, box])
	return out

func _kinds(list: Array) -> Array:
	var out := list.map(func(r): return int(r.w))
	out.sort()
	return out

# Grosse Auswahlen waehlt range_rings.gd ueber mehrere Bilder: warten, bis keine Wahl mehr offen ist.
func _settle() -> void:
	await _frames()
	for i in 2000:
		var ranges: RefCounted = main.view.ranges
		if ranges.job == null and not ranges.stale and not ranges.reselected:
			return
		await process_frame
	_check(false, "Wahl wird nicht fertig")

func _select(ids: Array) -> Array:
	main.state.select(ids)
	await _settle()
	return _shown()

func _logic() -> void:
	# Gespeicherte Einstellung gilt beim Start.
	var cfg := ConfigFile.new()
	cfg.set_value("ranges", "stoersender", false)
	cfg.save("user://widgets.cfg")
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	# Einheitensymbole aus: unit_icons.gd meldet bei Einheiten nahe der Kameraebene zufaellig "triangulation failed".
	main.view.icons.world = null
	var settings: RefCounted = main.host.settings
	_check(settings.value("ranges", "sicht") == true and settings.value("ranges", "radar") == true,
		"Sicht- und Radarring ab Werk an")
	_check(settings.value("ranges", "stoersender") == false, "gespeicherter Wert aus widgets.cfg gilt")
	_check(settings.set_value("ranges", "stoersender", true) == "", "Stoersenderring einschalten")
	_check(main.host.errors.is_empty(), "Widgets ohne Ladefehler: %s" % [main.host.errors])

	_send("hello", {"map": "m", "map_size": [8192, 8192], "my_team": 0, "my_ally_team": 0, "spectator": false,
		"teams": [{"id": 0, "ally_team": 0, "color": [0, 0, 1], "name": "a", "ai": false}]})
	_send("catalog", {"units": {
		"scout": _type({"los": 500}),
		"tower": _type({"los": 800, "radar": 2100, "jammer": 0}, false),
		"jam": _type({"los": 250, "jammer": 600, "sonar": 100}, false),
		"con": _type({"los": 300}, true, ["tower", "jam", "wall"]),
		"rover": _type({"radar": 900}),
		"wall": _type(null, false),
		"odd": _type({"los": -5, "radar": "weit", "jammer": [1]}, false)}, "weapons": {}, "menu": {}})
	_send("game", {"phase": "running", "frame": 1})
	var catalog: RefCounted = main.state.catalog
	_check(catalog.info("tower")["sensors"] == {"los": 800.0, "radar": 2100.0, "jammer": 0.0}, "Katalog: sensors gelesen")
	_check(catalog.info("odd")["sensors"] == {} and catalog.info("wall")["sensors"] == {},
		"Katalog: unpassende und fehlende sensors ergeben nichts")
	var units := [_unit(1, "scout", 1000, 1000), _unit(2, "tower", 3000, 1000), _unit(3, "jam", 5000, 1000),
		_unit(4, "con", 1000, 3000), _unit(5, "odd", 2000, 3000), _unit(6, "wall", 2200, 3000),
		_unit(7, "tower", 3000, 5000, {"visibility": "ally"}),
		_unit(8, "tower", 5000, 5000, {"visibility": "enemy", "sensors": {"radar": 50}})]
	_snap(units)
	await _frames()
	_check(main.state.units.size() == 8 and main.state.units[8].get("sensors") == null, "sensors beim Gegner werden ignoriert")
	_check(_shown().is_empty() and main.view.terrain.surface.get_shader_parameter("ring_count") == 0,
		"ohne Auswahl keine Ringe")

	var list := await _select([1])
	_check(list == [Vector4(1000, 1000, 500, SIGHT)], "Auswahl Spaeher: Sichtring (%s)" % [list])
	list = await _select([2])
	_check(_kinds(list) == [SIGHT, RADAR] and list.any(func(r): return r == Vector4(3000, 1000, 2100, RADAR)),
		"Radarturm: Sicht und Radar, Wert 0 ohne Ring (%s)" % [list])
	list = await _select([3])
	_check(_kinds(list) == [SIGHT, JAMMER] and list.any(func(r): return r == Vector4(5000, 1000, 600, JAMMER)),
		"Stoersender: Sicht und Stoersender (%s)" % [list])
	_check((await _select([5, 6])).is_empty(), "ohne Sensorwerte keine Ringe")
	_check((await _select([7, 8])).is_empty(), "Verbuendete und Gegner nicht waehlbar, keine Ringe")

	# Laufzeitwerte der Einheit gehen vor, je Schluessel.
	units[0]["sensors"] = {"los": 0}
	units[1]["sensors"] = {"radar": 0, "jammer": 333}
	units[3]["sensors"] = {"radar": 1800}
	_snap(units)
	_check((await _select([1])).is_empty(), "los 0 der Einheit: kein Sichtring")
	list = await _select([2])
	_check(_kinds(list) == [SIGHT, JAMMER] and list.any(func(r): return r.z == 800 and r.w == SIGHT)
		and list.any(func(r): return r.z == 333), "Einheitenwert vor Katalog, sonst Katalog (%s)" % [list])
	list = await _select([4])
	_check(_kinds(list) == [SIGHT, RADAR] and list.any(func(r): return r.z == 1800), "Radar nur aus der Einheit (%s)" % [list])
	units[3].erase("sensors")
	_snap(units)
	await create_timer(0.3).timeout
	_check(_kinds(_shown()) == [SIGHT], "Feld sensors entfallen: wieder Katalog, ohne neue Auswahl (%s)" % [_shown()])
	units[0].erase("sensors")
	units[1].erase("sensors")

	# Mittelpunkte folgen der angezeigten Einheit.
	_snap(units)
	await create_timer(0.5).timeout
	await _select([1])
	units[0]["pos"] = [1400, 0, 1200]
	_snap(units)
	main.view.ranges.update(0.0)  # im selben Bild: die Einheit ist noch unterwegs
	var from: Vector3 = main.view.views[1].position
	var target: Vector3 = main.state.units[1]["pos"]
	list = _shown()
	_check(Vector2(from.x, from.z).distance_to(Vector2(target.x, target.z)) > 100.0 and list.size() == 1
		and Vector2(list[0].x, list[0].y).distance_to(Vector2(from.x, from.z)) < 0.01,
		"Ringmitte an der angezeigten Position, nicht am Ziel (%s, angezeigt %s, Ziel %s)" % [list, from, target])
	await create_timer(0.5).timeout
	var at: Vector3 = main.view.views[1].position
	list = _shown()
	_check(list.size() == 1 and absf(at.x - 1400) < 1.0 and Vector2(list[0].x, list[0].y).distance_to(Vector2(at.x, at.z)) < 1.0,
		"Ring folgt der Einheit (%s, Einheit %s)" % [list, at])

	# Einstellungen wirken sofort auf die Auswahl.
	await _select([1, 2, 3])
	_check(_kinds(_shown()) == [SIGHT, SIGHT, SIGHT, RADAR, JAMMER], "Mehrfachauswahl (%s)" % [_kinds(_shown())])
	settings.set_value("ranges", "sicht", false)
	await _frames()
	_check(_kinds(_shown()) == [RADAR, JAMMER], "Sichtring abgeschaltet (%s)" % [_kinds(_shown())])
	settings.set_value("ranges", "radar", false)
	await _frames()
	_check(_kinds(_shown()) == [JAMMER], "Radarring abgeschaltet")
	settings.set_value("ranges", "stoersender", false)
	await _frames()
	_check(_shown().is_empty(), "alle abgeschaltet: keine Ringe")
	var saved := ConfigFile.new()
	saved.load("user://widgets.cfg")
	_check(saved.get_value("ranges", "sicht", true) == false, "Abschalten steht in widgets.cfg")

	# Vorschau am Bauplatz: unabhaengig von den Einstellungen, ueber die echte Bedienung.
	main.state.select([4])
	main.controls.follow_start = false
	var motion := InputEventMouseMotion.new()
	motion.position = root.get_visible_rect().size / 2.0
	main.controls.start_build("tower")
	root.push_input(motion)
	await _frames(4)
	var placement: RefCounted = main.controls.placement
	list = _shown()
	_check(placement.has_position and list == [Vector4(placement.position.x, placement.position.z, 2100, RADAR + 3)],
		"Vorschau Radarturm am Bauplatz (%s bei %s)" % [list, placement.position])
	main.controls.start_build("jam")
	root.push_input(motion)
	await _frames(4)
	list = _shown()
	_check(_kinds(list) == [JAMMER + 3] and not list.is_empty() and list[0].z == 600, "Vorschau Stoersender (%s)" % [list])
	main.controls.start_build("wall")
	await _frames(4)
	_check(placement.active() and _shown().is_empty(), "Gebaeude ohne Sensor: keine Vorschau")
	settings.set_value("ranges", "sicht", true)
	main.controls.start_build("tower")
	await _frames(4)
	_check(_kinds(_shown()) == [SIGHT, RADAR + 3], "Vorschau und Sichtring des Bauers (%s)" % [_kinds(_shown())])
	main.controls.cancel_mode()
	await _frames(4)
	_check(_kinds(_shown()) == [SIGHT], "Platzieren abgebrochen: Vorschau weg")
	_rows()

	# Mehr als 32 Kreise.
	for key in ["radar", "stoersender"]:
		settings.set_value("ranges", key, true)
	var many := []
	for i in 300:  # Haufen
		many.append(_unit(100 + i, "scout", 1000 + 6 * (i % 20), 1000 + 6 * (i / 20)))
	_snap(many)
	list = await _select(_ids(many))
	_check(list.size() >= 1 and list.size() <= 16, "dichter Haufen: wenige Kreise (%d)" % list.size())
	_check(_covered(many, list, 500), "dichter Haufen: kein Kreis ragt mehr als 5 % hinaus")
	for i in 100:  # zweiter Haufen weit weg, dazu einzelne Radar- und Stoerfahrzeuge
		many.append(_unit(500 + i, "scout", 6000 + 6 * (i % 10), 6000 + 6 * (i / 10)))
	many.append(_unit(700, "rover", 4000, 7000))
	many.append(_unit(701, "jam", 7000, 2000))
	_snap(many)
	list = await _select(_ids(many))
	_check(list.size() <= 32 and list.any(func(r): return r.x >= 5900 and r.w == SIGHT and r.y >= 5900)
		and list.any(func(r): return r.x < 1200 and r.w == SIGHT), "beide Haufen behalten Ringe (%d)" % list.size())
	_check(list.any(func(r): return r.z == 900 and r.w == RADAR) and list.any(func(r): return r.z == 600 and r.w == JAMMER),
		"einzelner Radar- und Stoerkreis bleiben")
	var again: Array = main.view.ranges._pick(32)
	_check(again == main.view.ranges._pick(32), "Wahl wiederholbar")
	_time("gehaeuft", many.size())
	var spread := []
	for i in 120:  # weit verstreut: mehr als 32 noetig
		spread.append(_unit(1000 + i, "scout", 300 + 650 * (i % 12), 300 + 750 * (i / 12)))
	_snap(spread)
	list = await _select(_ids(spread))
	_check(list.size() == 32, "verstreut: genau 32 (%d)" % list.size())
	_time("verstreut", spread.size())
	_check(main.view.ranges._pick(32) == _reference(spread, 500, 32), "Wahl wie die Regel (Vergleichsrechnung)")
	await _spread_over_frames(spread)
	# Genau 32 Kreise: alle, auch deckungsgleiche.
	var exact := range(33).map(func(i): return _unit(2000 + i, "scout", 4000, 4000))
	_snap(exact.slice(0, 32))
	list = await _select(range(2000, 2032))
	_check(list.size() == 32, "bis 32 Kreise bleiben alle (%d)" % list.size())
	_snap(exact)
	list = await _select(range(2000, 2033))
	_check(list.size() == 1, "33 deckungsgleiche: einer (%d)" % list.size())
	# Vorschau geht vor.
	_snap(spread + [_unit(4, "con", 1000, 3000)])
	main.state.select(_ids(spread) + [4])
	main.controls.start_build("tower")
	root.push_input(motion)
	await _frames(4)
	await _settle()
	list = _shown()
	_check(list.size() == 32 and list.filter(func(r): return r.w == RADAR + 3).size() == 1,
		"Vorschau neben 32er Grenze (%d)" % list.size())
	main.controls.cancel_mode()

	# Neues Bodenmaterial (Kartenwechsel) bekommt die Ringe; Auswahl weg: Zahl 0.
	await _select([1000])
	var fresh := ShaderMaterial.new()
	fresh.shader = load("res://view/ground.gdshader")
	var old: ShaderMaterial = main.view.terrain.surface
	main.view.terrain.surface = fresh
	await _frames()
	_check(_shown().size() == 1, "neues Bodenmaterial bekommt die Ringe")
	main.view.terrain.surface = old
	await _frames()
	_check((await _select([])).is_empty() and old.get_shader_parameter("ring_count") == 0, "Auswahl weg: keine Ringe")
	await _select([1000])
	main.state.remove_unit(1000)
	await _frames()
	_check(_shown().is_empty(), "Einheit zerstoert: Ring weg")
	await _select([1001])
	main.state.clear()
	await _frames()
	_check(_shown().is_empty(), "Verbindung verloren: keine Ringe")
	main.queue_free()
	await _frames()
	finished = true
	_done.call_deferred()  # erst nach dem Ende hier: sonst haelt quit() die lokalen Verweise

# Die Regel schlicht nachgerechnet (nur Sichtkreise mit gleichem Radius radius).
func _reference(units: Array, radius: float, room: int) -> Array:
	var sorted := units.duplicate()
	sorted.sort_custom(func(a, b): return a["id"] < b["id"])
	var excess := sorted.map(func(_u): return INF)
	var out := []
	while out.size() < room:
		var best := -1
		for i in sorted.size():
			if excess[i] > RangeRings.SLACK * radius and (best < 0 or excess[i] > excess[best]):
				best = i
		if best < 0:
			break
		out.append([sorted[best]["id"], radius, SIGHT])
		var at := Vector2(sorted[best]["pos"][0], sorted[best]["pos"][2])
		for i in sorted.size():
			excess[i] = minf(excess[i], at.distance_to(Vector2(sorted[i]["pos"][0], sorted[i]["pos"][2])))
	return out

# Wahl ueber viele Bilder (budget 0: ein Abschnitt je Bild).
func _spread_over_frames(spread: Array) -> void:
	var ranges: RefCounted = main.view.ranges
	for u in spread:
		u["sensors"] = {"los": 650}
	_snap(spread)
	await _select([])
	var expected: Array = _reference(spread, 650, 32)
	ranges.budget = 0
	main.state.select(_ids(spread))
	await process_frame
	await process_frame
	_check(ranges.job != null and _shown().size() < 32, "grosse Wahl laeuft ueber mehrere Bilder")
	var counts := []
	for i in 2000:
		if ranges.job == null:
			break
		counts.append(_shown().size())
		await process_frame
	var ordered := counts.duplicate()
	ordered.sort()
	_check(counts == ordered and counts.any(func(n): return n > 0 and n < 32),
		"Ringe erscheinen nach und nach (%d Bilder)" % counts.size())
	_check(ranges.picked == expected and _shown().size() == 32, "unterbrochene Wahl: gleiches Ergebnis")

	# Ohne neues Spielbild keine neue Wahl; mit neuem Spielbild eine, ohne Flackern.
	ranges.age = 10.0
	ranges.update(0.0)
	_check(ranges.job == null, "ohne neues Spielbild keine neue Wahl")
	_snap(spread)
	ranges.age = 10.0
	ranges.update(0.0)
	_check(ranges.job != null and _shown().size() == 32, "neues Spielbild: neue Wahl, alte Ringe bleiben so lange")

	# Verlust waehrend der Wahl: sie laeuft weiter, der Ring der Einheit verschwindet sofort.
	var running: RefCounted = ranges.job
	var lost: int = ranges.picked[0][0]
	main.state.remove_unit(lost)
	ranges.update(0.0)
	_check(ranges.job == running and _shown().size() == 31, "Verlust: Wahl laeuft weiter (%d)" % _shown().size())
	for i in 2000:
		if ranges.job != running:
			break
		await process_frame
	_check(not ranges.picked.any(func(e): return e[0] == lost), "Verlorene Einheit nicht in der fertigen Wahl")

	# Neue Auswahl waehrend einer Wahl: beginnt neu, alte Ringe sofort weg.
	_check(ranges.job != null or ranges.stale, "nach dem Verlust folgt eine weitere Wahl")
	await _settle()
	_snap(spread.filter(func(u): return u["id"] != lost) + [_unit(3000, "scout", 4100, 4100)])
	ranges.age = 10.0
	ranges.update(0.0)
	running = ranges.job
	main.state.select([3000])
	ranges.update(0.0)
	_check(running != null and ranges.job != running and _shown().all(func(r): return r.x == 4100),
		"neue Auswahl: alte Ringe sofort weg (%s)" % [_shown()])
	await _settle()
	_check(_shown() == [Vector4(4100, 4100, 500, SIGHT)], "neue Auswahl gewaehlt (%s)" % [_shown()])
	ranges.budget = RangeRings.BUDGET
	for u in spread:
		u.erase("sensors")

func _ids(units: Array) -> Array:
	return units.map(func(u): return u["id"])

func _time(name: String, count: int) -> void:
	var started := Time.get_ticks_usec()
	for i in 20:
		main.view.ranges._pick(32)
	print("RANGES zeit: Wahl aus %d (%s) %.2f ms" % [count, name, (Time.get_ticks_usec() - started) / 20000.0])
	started = Time.get_ticks_usec()
	for i in 200:
		main.view.ranges.update(0.0)
	print("RANGES zeit: je Bild ohne neue Wahl (%s) %.3f ms" % [name, (Time.get_ticks_usec() - started) / 200000.0])

# Gezogene Bauzeile: je Platz ein Vorschaukreis, hoechstens 32.
func _rows() -> void:
	var placement: RefCounted = main.controls.placement
	placement.start("tower")
	var spots := range(40).map(func(i): return {"position": Vector3(500 + 100 * i, 0, 4000), "valid": true})
	main.view.ghost.show_row(placement, spots.slice(0, 3))
	main.view.ghost.show_placement(null)
	var list: PackedVector4Array = main.view.ranges._preview()
	_check(list.size() == 3 and list[2] == Vector4(700, 4000, 2100, RADAR + 3), "Bauzeile: je Platz ein Ring (%s)" % [list])
	main.view.ghost.show_row(placement, spots)
	_check(main.view.ranges._preview().size() == 32, "lange Bauzeile: 32 Ringe")
	main.view.ranges.invalidate()
	main.view.ranges.update(0.0)
	_check(main.view.ranges.job == null and main.view.ranges.stale and main.view.ranges.rings.size() == 32
		and main.view.ranges._pick(0).is_empty(), "kein Platz neben der Vorschau: keine Wahl")
	main.view.ghost.show_row(placement, [])
	_check(main.view.ranges._preview().is_empty(), "Bauzeile beendet: keine Vorschau")
	placement.cancel()

# Jede Einheit liegt mit ihrem Kreis hoechstens SLACK ueber einem gezeigten Kreis.
func _covered(units: Array, list: Array, radius: float) -> bool:
	return units.all(func(u): return list.any(func(r):
		return Vector2(u["pos"][0], u["pos"][2]).distance_to(Vector2(r.x, r.y)) + radius - r.z \
			<= RangeRings.SLACK * radius + 0.5))

# ---- Bild

func _shot() -> Image:
	await _frames(3)
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()

static func _rgb(c: Color) -> Vector3:
	return Vector3(c.r, c.g, c.b)

static func _away(a: Image, b: Image, at: Vector2i) -> float:
	return _rgb(a.get_pixelv(at)).distance_to(_rgb(b.get_pixelv(at)))

# Linienfarbe nahe an (x, z in Elmos): "w" weiss, "g" gruen, "r" rot, "-" keine.
func _tone(image: Image, at: Vector2) -> String:
	var center := Vector2i(at / 2.0)
	for dy in [0, -1, 1, -2, 2]:
		for dx in [0, -1, 1, -2, 2]:
			var c := image.get_pixelv((center + Vector2i(dx, dy)).clamp(Vector2i.ZERO, IMAGE - Vector2i.ONE))
			if minf(c.r, minf(c.g, c.b)) > 0.6:
				return "w"
			if c.g > 0.45 and c.g > c.r * 1.6 and c.g > c.b * 1.3:
				return "g"
			if c.r > 0.5 and c.r > c.g * 1.8 and c.r > c.b * 1.8:
				return "r"
	return "-"

# Anteil der Punkte rund um den Kreis, an denen die Farbe der Art liegt.
func _around(image: Image, ring: Vector4, tone: String) -> float:
	var hit := 0
	for i in 180:
		var at := Vector2(ring.x, ring.y) + Vector2.from_angle(i * TAU / 180.0) * ring.z
		hit += int(_tone(image, at) == tone)
	return hit / 180.0

func _diff(a: Image, b: Image) -> int:
	var left := a.get_data()
	var right := b.get_data()
	var most := 0
	for i in left.size():
		most = maxi(most, absi(left[i] - right[i]))
	return most

func _solid(color: Color) -> ImageTexture:
	var image := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return ImageTexture.create_from_image(image)

# Breite der Linie in Bildpunkten: gruene Punkte in der Bildzeile durch den oestlichsten Kreispunkt.
func _width(image: Image, ring: Vector4, scale: float, origin: Vector2) -> int:
	var at := Vector2i((Vector2(ring.x + ring.z, ring.y) - origin) / scale)
	var width := 0
	for x in range(at.x - 10, at.x + 11):
		var c := image.get_pixel(x, at.y)
		width += int(c.g > 0.5 and c.g > c.r * 1.4)
	return width

func _render() -> void:
	viewport = SubViewport.new()
	viewport.size = IMAGE
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = MAP.y
	camera.far = 4000.0
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	environment.ambient_light_energy = 0.3
	camera.environment = environment
	viewport.add_child(camera)
	camera.position = Vector3(MAP.x / 2.0, 1000, MAP.y / 2.0)
	camera.rotation_degrees = Vector3(-90, 0, 0)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-70, 30, 0)
	viewport.add_child(light)

	var terrain := ShaderMaterial.new()
	terrain.shader = load("res://view/terrain.gdshader")
	terrain.set_shader_parameter("color_tex", _solid(Color(0.72, 0.42, 0.28)))
	terrain.set_shader_parameter("normal_tex", _solid(Color(0.5, 1.0, 0.5)))
	terrain.set_shader_parameter("map_size", MAP)
	terrain.set_shader_parameter("detail", 0.0)
	for key in ["crack_h", "pebble_h", "grain_h"]:
		terrain.set_shader_parameter(key, _solid(Color(0.5, 0.5, 0.5)))
	var ground := ShaderMaterial.new()
	ground.shader = load("res://view/ground.gdshader")
	ground.set_shader_parameter("map_size", MAP)
	var mesh := PlaneMesh.new()
	mesh.size = MAP
	var plane := MeshInstance3D.new()
	plane.mesh = mesh
	plane.position = Vector3(MAP.x / 2.0, 0, MAP.y / 2.0)
	viewport.add_child(plane)
	var stub := Stub.new()
	var ranges := RangeRings.new(stub)

	var sight := Vector4(256, 256, 160, SIGHT)
	var radar := Vector4(700, 256, 150, RADAR)
	var jammer := Vector4(1080, 256, 140, JAMMER)
	for entry in [["Gelaende", terrain], ["Boden", ground]]:
		var name: String = entry[0]
		plane.material_override = entry[1]
		stub.terrain["surface"] = entry[1]
		var base := await _shot()
		ranges._show(PackedVector4Array([sight, radar, jammer]))
		var image := await _shot()
		if OS.get_environment("ZKG_RANGE_SHOTS") != "":
			image.save_png(OS.get_environment("ZKG_RANGE_SHOTS").path_join("raster-%s.png" % name))
		var solid := _around(image, sight, "w")
		var green := _around(image, radar, "g")
		var dashed := _around(image, jammer, "r")
		_check(solid > 0.97, "%s: weisser Sichtring geschlossen (%.2f)" % [name, solid])
		_check(green > 0.97, "%s: gruener Radarring geschlossen (%.2f)" % [name, green])
		_check(dashed > 0.4 and dashed < 0.9, "%s: roter Stoersenderring gestrichelt (%.2f)" % [name, dashed])
		# Dunkler Saum neben der Linie (Ostpunkt, Bildpunkt 208/128), Schein nur innen, sonst unveraendert.
		var line := image.get_pixel(208, 128)
		var hem := _rgb(image.get_pixel(210, 128)).length()
		_check(hem < _rgb(base.get_pixel(210, 128)).length() * 0.8 and minf(line.r, line.b) > 0.6,
			"%s: helle Linie mit dunklem Saum aussen (%s, %.3f)" % [name, line, hem])
		var inner := _away(image, base, Vector2i(200, 128))
		var outer := _away(image, base, Vector2i(216, 128))
		_check(inner > 0.012 and outer < 0.008, "%s: Schein nur innen (%.3f / %.3f)" % [name, inner, outer])
		_check(_away(image, base, Vector2i(128, 128)) < 0.005, "%s: Mitte unveraendert" % name)

		# Vereinigung: zwei Sichtkreise ohne innere Boegen.
		ranges._show(PackedVector4Array([sight, Vector4(416, 256, 160, SIGHT)]))
		image = await _shot()
		_check(_tone(image, Vector2(416, 256)) == "-" and _tone(image, Vector2(256, 256)) == "-"
			and _away(image, base, Vector2i(207, 128)) < 0.012, "%s: innere Boegen der Vereinigung fehlen" % name)
		_check(_tone(image, Vector2(96, 256)) == "w" and _tone(image, Vector2(576, 256)) == "w",
			"%s: Aussenkontur beider Kreise" % name)
		# Verschiedene Arten werden nicht vereinigt.
		ranges._show(PackedVector4Array([sight, Vector4(416, 256, 160, RADAR)]))
		image = await _shot()
		_check(_tone(image, Vector2(416, 256)) == "w" and _tone(image, Vector2(256, 256)) == "g",
			"%s: Arten bleiben einzeln" % name)
		# Aeusserste Punkte liegen auf der Huelle und bleiben sichtbar.
		ranges._show(PackedVector4Array([Vector4(640, 256, 200, SIGHT)]))
		image = await _shot()
		_check([Vector2(440, 256), Vector2(840, 256), Vector2(640, 56), Vector2(640, 456)].all(func(p):
			return _tone(image, p) == "w"), "%s: aeusserste Punkte sichtbar" % name)
		# 32 Kreise: der erste und der letzte erscheinen.
		var full := PackedVector4Array()
		for i in 32:
			full.append(Vector4(40 + 38 * i, 100 + 300 * (i % 2), 30, i % 3))
		ranges._show(full)
		image = await _shot()
		_check(_around(image, full[0], "w") > 0.9 and _around(image, full[31], "g") > 0.9,
			"%s: 32 Ringe, erster und letzter sichtbar" % name)
		ranges._show(PackedVector4Array())
		image = await _shot()
		_check(_diff(image, base) == 0, "%s: ohne Ringe Bild wie vorher" % name)

		# Nah und fern gleich breit; die Vorschau ist kraeftiger als der Ring der Auswahl.
		var widths := {}
		for scale: float in [0.25, 2.0, 6.0]:
			camera.size = IMAGE.y * scale
			var ring := Vector4(640, 256, 300.0 + scale / 2.0, RADAR)  # Linie auf einer Bildpunktmitte
			var middle := Vector2(940, 256) if scale < 2.0 else Vector2(640, 256)
			camera.position = Vector3(middle.x, 1000, middle.y)
			var origin := middle - Vector2(IMAGE) * scale / 2.0
			for kind in [RADAR, RADAR + 3]:
				ring.w = kind
				ranges._show(PackedVector4Array([ring]))
				widths["%s %d" % [scale, kind]] = _width(await _shot(), ring, scale, origin)
		camera.size = MAP.y
		camera.position = Vector3(MAP.x / 2.0, 1000, MAP.y / 2.0)
		ranges._show(PackedVector4Array())
		print("RANGES wert %s: Linienbreiten [Elmos je Bildpunkt, Art] %s" % [name, widths])
		_check([0.25, 2.0, 6.0].all(func(s): return widths["%s 1" % s] >= 1 and widths["%s 1" % s] <= 3),
			"%s: Linie nah und fern 1 bis 3 Bildpunkte" % name)
		_check([0.25, 2.0, 6.0].all(func(s): return widths["%s 4" % s] > widths["%s 1" % s] and widths["%s 4" % s] <= 4),
			"%s: Vorschau kraeftiger" % name)
	# Felskante (rim) bekommt keine Ringe.
	plane.material_override = terrain
	stub.terrain["surface"] = terrain
	terrain.set_shader_parameter("rim", true)
	var edge := await _shot()
	ranges._show(PackedVector4Array([sight]))
	_check(_diff(await _shot(), edge) == 0, "Felskante ohne Ringe")
	stub.free()
	viewport.queue_free()
	await process_frame
	finished = true
	_done()
