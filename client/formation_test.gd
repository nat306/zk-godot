extends "res://play_test.gd"
# --formation-test: Befehlslinien, Bauzeile und Gesten (Kreis, Raenge, Rechteck, Bauabstand, vorn
# einreihen, Grenze 256) gegen die Mock-Szene army (tests/test_client.py): Rechnung
# (input/formation.gd), Sendetakt (state/commands.gd) und echte Mausereignisse. Exit 0 nur, wenn alles gilt.

const Formation := preload("res://input/formation.gd")
const Commands := preload("res://state/commands.gd")
const ARMY := 300  # Einheiten 2000..2299: 220 Bandits, 80 Outlaws; dazu der Bauer CON und die Fabrik PLANT
const PLANT := 2300
const RIGHT := MOUSE_BUTTON_RIGHT
const LEFT := MOUSE_BUTTON_LEFT
const SOLAR := "energysolar"  # 80 x 80: Schritt 80 + Abstand * 16
const SPACING_FILE := "user://build_spacing_test.cfg"

var times := []  # Sendezeitpunkt (ms) je Eintrag in sent
var slow := 0  # so viele folgende Befehle brauchen je 1 ms (Senden unter Last)

func _run() -> void:
	# Same view with and without display: headless the window is 64 x 64 (view 1280 x 1280), and points that are free
	# there lie under the build menu in a real 1280 x 720 window.
	get_window().size = Vector2i(1280, 720)
	# Software rendering takes about a second per frame, longer than the mock bridge stays: 3D only for the pictures.
	if DisplayServer.get_name() != "headless":
		get_viewport().disable_3d = true
	var inner: Callable = commands.send
	commands.send = func(m):
		if m["msg"] == "command":
			if slow > 0:
				slow -= 1
				OS.delay_msec(1)
			times.append(Time.get_ticks_msec())
		return inner.call(m)
	await _until(func(): return state.phase == "running" and state.units.size() == ARMY + 2 \
		and not state.catalog.units.is_empty(), "Szene army da", 90.0)
	if failed:
		return
	await _frames(10)
	controls.first_facing_done = true  # buildings start with facing 0 here; the automatic first facing: build_helpers_run.gd
	DirAccess.remove_absolute(SPACING_FILE)
	controls.placement.spacing_path = SPACING_FILE
	var stored := ConfigFile.new()  # die Bauzeilen unten rechnen mit Abstand 4 (Katalog: Solar 0)
	stored.set_value("spacing", SOLAR, 4)
	stored.save(SPACING_FILE)
	_math()
	_default_spacing()
	_pacing()
	await _large_group()
	await _orders()
	await _gestures()
	await _clicks_and_cancel()
	await _single()
	await _build_row()
	await _rectangle()
	await _spacing()
	await _area()
	await _catalog_area()
	await _ranks()
	await _front()
	await _over_limit()
	await _beyond_limit()
	await _front_self()
	await _alt_line_groups()
	await _click_mods()
	await _button_front()
	await _minimap()
	_assignment()
	await _path_mode()
	await _group_speed()
	await _target_lines()
	await _guard_override()
	await _line_settings()
	await _minimap_line()
	_line_cost()
	await _loss()
	DirAccess.remove_absolute(SPACING_FILE)
	if not failed:
		print("TEST OK: %d Pruefungen, %d Befehle" % [checks, sent.size()])
		get_tree().quit(0)

# ---- Rechnung ohne Bedienung

func _math() -> void:
	var straight := [Vector3(0, 0, 0), Vector3(100, 0, 0)]
	_check(Formation.nodes(straight, 5).map(func(p): return p.x) == [0.0, 25.0, 50.0, 75.0, 100.0],
		"gleicher Abstand, Anfang und Ende belegt")
	_check(Formation.nodes(straight, 1) == [Vector3(50, 0, 0)], "ein Punkt in der Mitte")
	var corner := [Vector3(0, 0, 0), Vector3(30, 0, 0), Vector3(60, 0, 0), Vector3(60, 0, 60)]
	var bent: Array = Formation.nodes(corner, 5)
	_check(is_equal_approx(Formation.length(corner), 120.0) and bent[1] == Vector3(30, 0, 0) \
		and bent[2] == Vector3(60, 0, 0) and bent[3] == Vector3(60, 0, 30) and bent[4] == Vector3(60, 0, 60),
		"Punkte folgen der geknickten Linie: %s" % [bent])
	var way: Array = Formation.path([Vector3(0, 0, 0), Vector3(220, 0, 0)])
	_check(way.size() == 5 and way[0].x == 0.0 and way[4].x == 220.0 and way[1].x >= Formation.PATH_SPACING,
		"Wegpunkte einer Einheit: %s" % [way])
	_check(Formation.path([Vector3.ZERO, Vector3(100000, 0, 0)]).size() == Formation.MAX_PATH, "Wegpunkte begrenzt")
	for count in [2, 51, 256, 300, 600]:
		var units := []
		var seeds := RandomNumberGenerator.new()
		seeds.seed = count
		for i in count:
			units.append({"id": i, "def": "a" if i % 3 else "b",
				"from": Vector3(seeds.randf_range(0, 900), 0, seeds.randf_range(0, 900))})
		var line := [Vector3(0, 0, 1500), Vector3(3000, 0, 1500)]
		var begin := Time.get_ticks_usec()
		var plan: Array = Formation.plan(units, line)
		var ms := (Time.get_ticks_usec() - begin) / 1000.0
		_check(_one_each(plan, range(count), Formation.nodes(line, count)),
			"%d Einheiten: je genau ein eigenes Ziel, alle Punkte belegt (%.0f ms)" % [count, ms])
		_check(ms < 2000.0, "%d Einheiten: Zuordnung unter 2 s" % count)
		# Typen verteilen: jede Linienhaelfte erhaelt von jedem Typ etwa seinen Anteil.
		var left := plan.filter(func(p): return units[p[0]]["def"] == "b" and p[1].x < 1500).size()
		var all := units.filter(func(u): return u["def"] == "b").size()
		_check(absi(left * 2 - all) <= 2, "%d Einheiten: Typ b auf beide Haelften verteilt (%d von %d)" % [count, left, all])
	# Wege kreuzen nicht: nebeneinander stehende Einheiten behalten ihre Reihenfolge.
	var row := []
	for i in 40:
		row.append({"id": i, "def": "a", "from": Vector3((i * 17 % 40) * 30.0, 0, 0)})
	var kept: Array = Formation.plan(row, [Vector3(0, 0, 500), Vector3(1170, 0, 500)])
	_check(kept.all(func(p): return absf(p[1].x - row[p[0]]["from"].x) < 0.1), "kurze Wege: Reihenfolge bleibt")

# Jede Einheit aus ids genau einmal, jedes Ziel aus spots genau einmal.
func _one_each(pairs: Array, ids: Array, spots: Array) -> bool:
	var units := {}
	var used := {}
	for p in pairs:
		units[p[0]] = true
		used[p[1]] = true
	return pairs.size() == ids.size() and units.size() == ids.size() and used.size() == spots.size() \
		and spots.size() == ids.size() and ids.all(func(id): return units.has(id)) \
		and spots.all(func(s): return used.has(s))

# Ohne gemerkten Wert gilt default_spacing des Gebaeudes (auch 0), sonst 4; Unbrauchbares zaehlt nicht.
func _default_spacing() -> void:
	var fresh: RefCounted = controls.placement.get_script().new(state)
	fresh.spacing_path = SPACING_FILE + ".leer"
	_check(fresh.spacing(SOLAR) == 0 and fresh.spacing("factoryshield") == 4 and fresh.spacing("unbekannt") == 4,
		"Voreinstellung aus dem Katalog der Bridge: Solar 0, Fabrik ohne Wert 4")
	var world := WorldState.new()
	world.catalog.load_catalog({"units": {"a": {"default_spacing": 8.0}, "b": {"default_spacing": -1},
		"c": {"default_spacing": "2"}, "d": {"default_spacing": 2.5}, "e": {}}})
	var other: RefCounted = controls.placement.get_script().new(world)
	other.spacing_path = fresh.spacing_path
	var got := ["a", "b", "c", "d", "e"].map(func(d): return other.spacing(d))
	_check(got == [8, 4, 4, 4, 4], "default_spacing je Typ: %s" % [got])
	other.start("a")
	var row: Array = other.line(Vector3(0, 0, 160), Vector3(400, 0, 160))
	_check(row.size() > 1 and row[1]["position"].x - row[0]["position"].x == 32.0 + 8 * 16, "Schritt nach Vorgabe 8")
	other.change_spacing(-1)
	_check(other.spacing("a") == 7, "Z/X rechnen von der Vorgabe aus")
	DirAccess.remove_absolute(fresh.spacing_path)

# Sendetakt mit erfundener Uhr: je Fenster hoechstens 32 Zeilen und 8000 Byte, Reihenfolge bleibt.
func _pacing() -> void:
	# Eigener Zustand ohne Darstellung; die Uhr der sofort gesendeten Befehle steht (Fenster in der Zukunft).
	var world := WorldState.new()
	world.catalog = state.catalog
	world.phase = "running"
	for id in _army().slice(0, 256) + [CON]:
		world.apply_unit(state.units[id].duplicate())
	var own := Commands.new(world)
	var out := []
	world.select(_army().slice(0, 256))  # ohne send: das Zeitfenster zaehlt hier nur Befehle
	own.send = func(m):
		out.append(m)
		return true
	var start := Time.get_ticks_msec() + 1000000
	own.burst_at = start
	for i in 100:
		own.ground("move", Vector3(100 + i, 0, 100))  # je 256 Einheiten: die Bytegrenze greift
	var sizes := [out.size()]
	var largest := 0
	var now := start + Commands.BURST_MS
	while not own.outbox.is_empty() and sizes.size() < 500:
		var had := out.size()
		own.pump(now)
		own.pump(now + 1)
		var bytes := 0
		for m in out.slice(had):
			bytes += JSON.stringify(m).to_utf8_buffer().size() + 1
		largest = maxi(largest, bytes)
		sizes.append(out.size() - had)
		now += Commands.BURST_MS
	var seqs := out.map(func(m): return m["seq"])
	_check(out.size() == 100 and seqs == range(1, 101), "alle 100 grossen Befehle in seq-Reihenfolge")
	_check(largest > 0 and largest <= Commands.BURST_BYTES and sizes.max() < Commands.BURST_LINES,
		"Bytegrenze je Fenster: groesstes %d Byte, hoechstens %d Zeilen" % [largest, sizes.max()])
	world.select([CON])
	own.reset()
	out.clear()
	own.burst_at = Time.get_ticks_msec() + 1000000
	for i in 80:
		own.ground("move", Vector3(100 + i, 0, 100))
	_check(out.size() == Commands.BURST_LINES and own.outbox.size() == 80 - Commands.BURST_LINES,
		"Zeilengrenze: %d sofort, %d warten" % [out.size(), own.outbox.size()])
	world.phase = "over"
	var waiting: int = own.outbox.size()
	own.pump(own.burst_at + Commands.BURST_MS)
	_check(waiting > 0 and own.outbox.is_empty() and out.size() == Commands.BURST_LINES,
		"nach Spielende wird Wartendes verworfen")
	own.reset()
	_check(own.seq == 0, "neue Verbindung beginnt neu")
	# Jeder Sendeweg zaehlt das Fenster ab dem Ende seines Sendens: sofort, pump mit Befehl, pump mit select.
	world.phase = "running"
	for way in ["sofort", "pump Befehl", "pump select"]:
		own.reset()
		var done := []
		own.send = func(_m):
			OS.delay_msec(20)
			done.append(Time.get_ticks_msec())
			return true
		if way != "sofort":
			own.burst_at = Time.get_ticks_msec() + 1000000  # volles Fenster: erst einreihen
			own.burst_lines = Commands.BURST_LINES
		if way == "pump select":
			world.select([])
		else:
			own.ground("move", Vector3(100, 0, 100))
		if way != "sofort":
			own.burst_at = -Commands.BURST_MS
			own.pump()
		_check(done.size() == 1 and own.burst_at >= done[0], "Sendefenster ab letzter Zeile (%s): %d, gesendet %s" \
			% [way, own.burst_at, done])
		world.select([CON])

# ---- Bedienung

# Mit gedrueckter Taste entlang der Weltpunkte ziehen, ohne loszulassen.
func _pull(points: Array, index: int, mods := {}) -> Vector2:
	var mask := 1 << (index - 1)
	var at := _screen_of(points[0])
	_motion(at, 0, mods)
	_button(at, index, true, mods)
	for i in range(1, points.size()):
		for k in range(1, 9):
			at = _screen_of(points[i - 1].lerp(points[i], k / 8.0))
			_motion(at, mask, mods)
	await _frames()
	return at

func _sweep(points: Array, index := RIGHT, mods := {}) -> void:
	var at: Vector2 = await _pull(points, index, mods)
	_button(at, index, false, mods)
	await _frames()

func _answered_all(from: int) -> void:
	await _until(func(): return commands.outbox.is_empty() \
		and sent.slice(from).all(func(m): return accepted.has(m["id"])), "alle %d Befehle angenommen" % (sent.size() - from))
	_check(rejected.is_empty(), "keine Ablehnung: %s" % [rejected.slice(0, 5)])

# Zweite Taste, waehrend die erste gedrueckt ist (ohne Bewegung ohne Taste).
func _other(at: Vector2, index: int) -> void:
	_button(at, index, true)
	_button(at, index, false)
	await _frames()

func _army() -> Array:
	return range(2000, 2000 + ARMY)

func _targets(list: Array) -> Array:
	return list.map(func(m): return Vector3(m["target"][0], m["target"][1], m["target"][2]))

func _spread_of(list: Array) -> float:  # kleinster Abstand zweier Ziele
	var points := _targets(list)
	var best := INF
	for a in points.size():
		for b in range(a + 1, points.size()):
			best = minf(best, Vector2(points[a].x - points[b].x, points[a].z - points[b].z).length())
	return best

func _large_group() -> void:
	await _look(Vector3(2200, 0, 2450), 2600.0)
	state.select(_army())
	await _frames()
	var line := [Vector3(1100, 0, 2150), Vector3(3300, 0, 2150), Vector3(3300, 0, 2750)]
	var before := sent.size()
	var at: Vector2 = await _pull(line, RIGHT)
	_check(sent.size() == before, "waehrend des Ziehens kein Befehl")
	_check(view.formation.visible and view.formation.points.size() == ARMY, "Vorschau: %d Zielpunkte" % view.formation.points.size())
	await _shot("f1-linie")
	commands.burst_at = -Commands.BURST_MS  # frisches Fenster, unabhaengig vom select davor
	var begin := Time.get_ticks_msec()
	# Das erste Fenster sendet langsam, das zweite sofort: zaehlte das Fenster ab seinem Beginn statt ab der
	# letzten gesendeten Zeile, laegen die letzte Zeile des einen und des naechsten unter BURST_MS auseinander.
	slow = Commands.BURST_LINES
	_button(at, RIGHT, false)
	print("TEST info: Loslassen mit %d Einheiten rechnet und stellt ein in %d ms" % [ARMY, Time.get_ticks_msec() - begin])
	_check(not view.formation.visible, "Vorschau verschwindet")
	_check(sent.size() == before + Commands.BURST_LINES, "sofort nur ein Zeitfenster: %d" % (sent.size() - before))
	_check(state.orders.size() == ARMY, "Ziele sofort vorgemerkt")
	await _answered_all(before)
	var list := sent.slice(before)
	var ids := {}
	for m in list:
		if m["units"].size() == 1:
			ids[m["units"][0]] = true
	_check(list.size() == ARMY and ids.size() == ARMY and list.all(func(m): return m["type"] == "move" and not m.has("queue") \
		and m.get("right") == true), "%d Befehle move mit right, je eine andere Einheit" % list.size())
	var apart := _spread_of(list)
	var wanted := 2800.0 / (ARMY - 1)
	_check(apart > wanted * 0.6, "%d verschiedene Ziele: kleinster Abstand %.1f (Linienabstand %.1f)" % [ARMY, apart, wanted])
	_check(list.all(func(m): return _on_line(m["target"], line, 12.0)), "alle Ziele auf der gezeichneten Linie")
	var gap := INF
	for i in range(before, sent.size() - Commands.BURST_LINES):
		gap = minf(gap, times[i + Commands.BURST_LINES] - times[i])
	_check(gap >= Commands.BURST_MS - 1, "nie mehr als %d Zeilen je %d ms (kleinster Abstand %d ms)" \
		% [Commands.BURST_LINES, Commands.BURST_MS, gap])
	_check(range(before + 1, sent.size()).all(func(i): return sent[i]["seq"] > sent[i - 1]["seq"]), "seq steigt")
	# Ende zu Ende: Jede Einheit faehrt im Mock zu genau ihrem Ziel.
	await _until(func(): return list.all(func(m): return _flat(m["target"], state.units[m["units"][0]]["pos"]) < 1.0),
		"alle %d Einheiten stehen auf ihrem eigenen Ziel" % ARMY)
	await _shot("f2-angekommen")

func _on_line(target: Array, line: Array, slack: float) -> bool:
	var p := Vector2(target[0], target[2])
	for i in range(1, line.size()):
		var a := Vector2(line[i - 1].x, line[i - 1].z)
		var b := Vector2(line[i].x, line[i].z)
		if Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) <= slack:
			return true
	return false

func _orders() -> void:
	var group := _army().slice(0, 60)
	state.select(group)
	await _frames()
	# Shift haengt an.
	var before := sent.size()
	await _sweep([Vector3(1400, 0, 2400), Vector3(2600, 0, 2400)], RIGHT, {"shift": true})
	await _answered_all(before)
	_check(sent.size() == before + 60 and sent.slice(before).all(func(m): return m.get("queue") == true),
		"Shift-Linie: 60 angehaengte Befehle")
	# With an active order the right button cancels unless "right_line" is set.
	await _key(KEY_A)
	before = sent.size()
	await _sweep([Vector3(1400, 0, 2300), Vector3(2600, 0, 2300)], RIGHT)
	_check(sent.size() == before and controls.order == "", "right drag with an order, right_line off: cancel only")
	_setting("right_line", true)
	# Mit gewaehltem Befehl: fight rechts, patrol links.
	for run in [["fight", KEY_A, RIGHT, 2300.0], ["patrol", KEY_P, LEFT, 2550.0], ["move", KEY_M, LEFT, 2800.0]]:
		await _key(run[1])
		_check(controls.order == run[0], "Taste fuer %s" % run[0])
		before = sent.size()
		var at: Vector2 = await _pull([Vector3(1400, 0, run[3]), Vector3(2600, 0, run[3])], run[2])
		_check(view.formation.visible and view.formation.points.size() == 60, "Vorschau %s" % run[0])
		await _shot("f3-" + run[0])
		_button(at, run[2], false)
		await _frames()
		await _answered_all(before)
		_check(sent.size() == before + 60 and sent.slice(before).all(func(m): return m["type"] == run[0] and m["units"].size() == 1 \
			and m.has("right") == (run[2] == RIGHT)) \
			and _spread_of(sent.slice(before)) > 12.0 and controls.order == "" and state.selected == group,
			"%s als Linie, Auswahl bleibt, Zielwahl beendet" % run[0])
	await _key(KEY_A)
	before = sent.size()
	await _sweep([Vector3(1400, 0, 2400), Vector3(2600, 0, 2400)], LEFT, {"shift": true})
	await _answered_all(before)
	_check(controls.order == "fight" and sent.size() == before + 60, "Shift laesst die Zielwahl an")
	_hold(KEY_SHIFT, true)
	_hold(KEY_SHIFT, false)
	_check(controls.order == "", "releasing Shift ends the targeting mode kept after a line")
	await _key(KEY_A)
	before = sent.size()
	var spot := _screen_of(Vector3(2000, 0, 2300))
	await _click(spot, RIGHT)
	_check(sent.size() == before and controls.order == "", "right click with right_line: cancels")
	_setting("right_line", false)

# Ctrl movement goes as rawmove with ctrl (the game keeps the formation); a Shift press is reported once.
func _gestures() -> void:
	var group := _army().slice(0, 3)
	state.select(group)
	await _frames()
	var spot := Vector3(2400, 0, 2300)
	await _look(spot, 1500.0)
	commands.shift_pressed = false
	var before := sent.size()
	await _click(_screen_of(spot), RIGHT, {"ctrl": true})
	var list := _without_speed(before)
	_check(list.size() == 1 and list[0]["type"] == "cmd" and list[0]["cmd"] == 31109 and list[0]["ctrl"] == true \
		and list[0]["units"] == group and not list[0].has("shift_press"),
		"Ctrl right click: one rawmove command with ctrl for the group")
	var marks := group.map(func(id): return state.orders[id][-1]["target"])
	_check(marks[0] != marks[1] and marks[1] != marks[2], "formation markers differ per unit")
	_hold(KEY_SHIFT, true)
	before = sent.size()
	await _click(_screen_of(spot), RIGHT, {"shift": true})
	await _click(_screen_of(spot), RIGHT, {"shift": true})
	_hold(KEY_SHIFT, false)
	list = _without_speed(before)
	_check(list.size() == 2 and list[0]["type"] == "move" and list[0].get("shift_press") == true \
		and not list[1].has("shift_press"), "only the first command after a Shift press reports it")
	# A drawn line goes past CommandNotify: it neither reports nor consumes a Shift press.
	_tap_shift()
	before = sent.size()
	await _sweep([Vector3(2000, 0, 2300), Vector3(2800, 0, 2300)])
	await _answered_all(before)
	list = _without_speed(before)
	_check(list.size() == 3 and list.all(func(m): return m["units"].size() == 1 and not m.has("shift_press")),
		"line orders do not report the Shift press: %s" % [list])
	await _reports_once(spot, "after a line")
	await _path_presses(group[0], spot)
	await _split_press(group, spot)
	await _key(KEY_S)

func _tap_shift() -> void:
	_hold(KEY_SHIFT, true)
	_hold(KEY_SHIFT, false)

# The pending Shift press goes with the next click, and only with it.
func _reports_once(spot: Vector3, context: String) -> void:
	var before := sent.size()
	await _click(_screen_of(spot), RIGHT)
	await _click(_screen_of(spot), RIGHT)
	var list := _without_speed(before)
	_check(list.size() == 2 and list[0].get("shift_press") == true and not list[1].has("shift_press"),
		"%s the next command reports the Shift press once: %s" % [context, list])

# Path mode of one unit: only the first waypoint passes CommandNotify in ZK.
func _path_presses(unit: int, spot: Vector3) -> void:
	var points := [Vector3(2000, 0, 2300), Vector3(2400, 0, 2300), Vector3(2800, 0, 2300)]
	for run in [["move", KEY_M, RIGHT], ["patrol", KEY_P, LEFT]]:
		await _selected([unit])
		if run[0] != "move":
			await _key(run[1])
		# Pressed before the path: the first waypoint reports it, no further one, and it is used up.
		commands.shift_pressed = false
		_tap_shift()
		var before := sent.size()
		await _sweep([points[0], points[1]], run[2])
		await _answered_all(before)
		var list := _without_speed(before)
		_check(list.size() > 3 and list.all(func(m): return m["type"] == run[0]) and list[0].get("shift_press") == true \
			and list.slice(1).all(func(m): return not m.has("shift_press")),
			"%s path after a Shift press: only the first waypoint reports it: %s" % [run[0], list.slice(0, 3)])
		controls.cancel_mode()
		before = sent.size()
		await _click(_screen_of(spot), RIGHT)
		list = _without_speed(before)
		_check(list.size() == 1 and not list[0].has("shift_press"), "%s path used the press up: %s" % [run[0], list])
		# Pressed in the middle of the path: no waypoint reports or consumes it.
		if run[0] != "move":
			await _key(run[1])
		before = sent.size()
		await _pull([points[0], points[1]], run[2])
		var during := sent.size()
		_tap_shift()
		var at := Vector2.ZERO
		for k in range(1, 9):
			at = _screen_of(points[1].lerp(points[2], k / 8.0))
			_motion(at, 1 << (run[2] - 1))
		await _frames()
		_check(sent.size() > during + 2, "%s path goes on after the Shift press" % run[0])
		_button(at, run[2], false)
		await _frames()
		await _answered_all(before)
		list = _without_speed(before)
		_check(list.all(func(m): return not m.has("shift_press")),
			"%s path: a Shift press in the middle stays pending: %s" % [run[0], list.filter(func(m): return m.has("shift_press"))])
		controls.cancel_mode()
		await _reports_once(spot, "after a %s path" % run[0])

# Ctrl movement of units with and without "rawmove": two messages for one order of the player, both report it.
func _split_press(group: Array, spot: Vector3) -> void:
	await _selected(group)
	await _descs([[31109, "rawmove", "icon_map", [group[0]]]])
	commands.shift_pressed = false
	_tap_shift()
	var before := sent.size()
	await _click(_screen_of(spot), RIGHT, {"ctrl": true})
	var list := _without_speed(before)
	_check(list.size() == 2 and list[0]["type"] == "cmd" and list[0]["units"] == [group[0]] \
		and list[1]["type"] == "move" and list[1]["units"] == group.slice(1) \
		and list.all(func(m): return m.get("shift_press") == true),
		"Ctrl movement in two messages: both report the Shift press: %s" % [list])
	_check(not commands.shift_pressed, "the split order used the press up")
	await _drain(before)
	await _selected(group)
	await _click(_screen_of(spot), RIGHT)  # without Ctrl: ends the group speed
	await _drain(before)

# Commands since "from" without the "Wanted Speed" message that follows a movement click.
func _without_speed(from: int) -> Array:
	return sent.slice(from).filter(func(m): return m.get("cmd") != 38825)

func _clicks_and_cancel() -> void:
	var group := _army().slice(0, 60)
	state.select(group)
	await _frames()
	var spot := Vector3(2400, 0, 2300)
	var before := sent.size()
	_motion(_screen_of(spot))
	_button(_screen_of(spot), RIGHT, true)
	await _frames()
	_check(sent.size() == before and not view.formation.visible, "Druecken allein sendet nicht")
	_button(_screen_of(spot), RIGHT, false)
	await _frames()
	_check(sent.size() == before + 1 and _last()["type"] == "move" and _last()["units"] == group \
		and _flat(_last()["target"], spot) < 15.0 and not _last().has("queue"), "kurzer Rechtsklick wie bisher: ein Befehl")
	# Zug unter 20 Elmos (ueber 6 Pixel) bleibt ein Klick.
	await _look(spot, 500.0)
	before = sent.size()
	var near := spot + Vector3(14, 0, 0)
	_check(_screen_of(near).distance_to(_screen_of(spot)) > controls.DRAG_PX, "Zug ist laenger als die Pixelschwelle")
	await _sweep([spot, near])
	_check(sent.size() == before + 1 and _last()["units"] == group and _flat(_last()["target"], spot) < 3.0,
		"kurzer Zug: ein Befehl am Druckpunkt")
	await _look(Vector3(2200, 0, 2450), 2600.0)
	# Andere Taste und Esc brechen ab.
	for run in [["", RIGHT, LEFT], ["fight", LEFT, RIGHT]]:
		if run[0] != "":
			await _key(KEY_A)
		before = sent.size()
		var at: Vector2 = await _pull([Vector3(1400, 0, 2300), Vector3(2600, 0, 2300)], run[1])
		await _other(at, run[2])
		_check(not view.formation.visible and controls.drag.is_empty(), "andere Taste bricht die Linie ab")
		_button(at, run[1], false)
		await _frames()
		_check(sent.size() == before and state.selected == group and controls.order == run[0] and not controls.boxing,
			"ohne Befehl, Auswahl und Zielwahl bleiben (%s)" % run[0])
	before = sent.size()
	var held: Vector2 = await _pull([Vector3(1400, 0, 2300), Vector3(2600, 0, 2300)], LEFT)
	await _key(KEY_ESCAPE)
	_button(held, LEFT, false)
	await _frames()
	_check(sent.size() == before and controls.order == "fight" and state.selected == group, "Esc bricht nur die Linie ab")
	await _click(held, RIGHT)
	_check(sent.size() == before and controls.order == "", "kurzer Rechtsklick beendet die Zielwahl wie bisher")
	await _key(KEY_A)
	await _click(_screen_of(spot))
	_check(sent.size() == before + 1 and _last()["type"] == "fight" and _last()["units"] == group and controls.order == "",
		"kurzer Linksklick mit Befehl wie bisher")
	# Verlorenes Loslassen und Fensterwechsel.
	before = sent.size()
	held = await _pull([Vector3(1400, 0, 2300), Vector3(2600, 0, 2300)], RIGHT)
	_motion(held + Vector2(5, 5))
	await _frames()
	_check(controls.drag.is_empty() and not view.formation.visible and sent.size() == before, "Bewegung ohne Taste bricht ab")
	await _pull([Vector3(1400, 0, 2300), Vector3(2600, 0, 2300)], RIGHT)
	controls.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await _frames()
	_check(controls.drag.is_empty() and sent.size() == before, "Fensterwechsel bricht ab")

func _single() -> void:
	state.select([CON])
	await _frames()
	var before := sent.size()
	var at: Vector2 = await _pull([Vector3(1300, 0, 2400), Vector3(1300, 0, 2600), Vector3(1700, 0, 2600)], RIGHT)
	var shown: int = view.formation.points.size()
	var during := sent.size() - before
	_check(during >= 8 and during == shown, "one unit: waypoints are sent while dragging (%d, shown %d)" % [during, shown])
	_button(at, RIGHT, false)
	await _frames()
	await _answered_all(before)
	var list := sent.slice(before)
	_check(list.size() - shown in [0, 1] and list.all(func(m): return m["units"] == [CON]) \
		and not list[0].has("queue") and list.slice(1).all(func(m): return m.get("queue") == true),
		"eine Einheit: %d Wegpunkte, erster ersetzt, Rest angehaengt" % list.size())
	_check(state.orders.get(CON, []).size() >= list.size() - 2, "Wegpunkte vorgemerkt")
	await _key(KEY_S)

func _build_row() -> void:
	await _look(Vector3(2400, 0, 1700), 1500.0)
	state.select([CON])
	await _frames()
	controls.start_build("energysolar")  # 80 x 80: Schritt 80 + 64
	var from := Vector3(2000, 0, 1600)
	var to := Vector3(2750, 0, 1650)
	var before := sent.size()
	var at: Vector2 = await _pull([from, to], LEFT, {"shift": true})
	_check(sent.size() == before and view.ghost.row.size() == 6, "Vorschau Bauzeile: %d Plaetze" % view.ghost.row.size())
	await _shot("f4-bauzeile")
	_button(at, LEFT, false, {"shift": true})
	await _frames()
	await _answered_all(before)
	var list := sent.slice(before)
	var places := _targets(list)
	var even := range(1, places.size()).all(func(i): return absf(places[i].x - places[i - 1].x - 144.0) <= 16.0)
	_check(list.size() == 6 and even and list.all(func(m): return m["type"] == "build" and m["units"] == [CON] \
		and fmod(m["target"][0], 16.0) == 0.0 and fmod(m["target"][2], 16.0) == 0.0),
		"Bauzeile: 6 Auftraege im Abstand 144, im Raster: %s" % [places])
	_check(list.all(func(m): return m.get("queue") == true) and controls.placement.active() \
		and view.ghost.row.is_empty(), "Shift-Reihe: alle angehaengt, Bauauftrag bleibt")
	# Noch einmal dieselbe Reihe: alles belegt, nichts wird gesendet; weiter unten neue Plaetze.
	before = sent.size()
	await _sweep([from, to], LEFT, {"shift": true})
	_check(sent.size() == before and controls.placement.active(), "belegte Plaetze werden ausgelassen")
	await _sweep([Vector3(2000, 0, 1900), Vector3(2300, 0, 1900)], LEFT, {"shift": true})
	await _answered_all(before)
	_check(sent.size() == before + 3 and sent.slice(before).all(func(m): return m.get("queue") == true) \
		and controls.placement.active(), "Shift-Bauzeile haengt an und bleibt aktiv")
	before = sent.size()
	at = await _pull([Vector3(2450, 0, 1900), Vector3(2850, 0, 1900)], LEFT, {"shift": true})
	await _other(at, RIGHT)
	_button(at, LEFT, false)
	await _frames()
	_check(sent.size() == before and controls.placement.active() and view.ghost.row.is_empty(), "Rechtsklick bricht nur die Reihe ab")
	await _click(at, RIGHT)
	_check(not controls.placement.active() and sent.size() == before, "zweiter Rechtsklick beendet das Bauen")

# ---- Gesten (Erwartungen: Engine GuiHandler.cpp und die ZK-Widgets cmd_customformations2.lua,
# cmd_commandinsert.lua, gui_persistent_build_spacing.lua, zk_keys.lua)

# Nachricht ohne die laufenden Felder.
func _body(m: Dictionary) -> Dictionary:
	var out := m.duplicate()
	for key in ["protocol_version", "id", "seq"]:
		out.erase(key)
	return out

func _since(from: int) -> Array:
	return sent.slice(from).map(_body)

func _hold(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = down
	get_viewport().push_input(e, true)

func _places(from: int) -> Array:
	return sent.slice(from).map(func(m): return [m["target"][0], m["target"][2]])

# Frischer Bauauftrag ohne vorgemerkte Plaetze.
func _builder() -> void:
	controls.cancel_mode()
	state.select([CON])
	await _frames()
	await _key(KEY_S)
	await _until(func(): return commands.outbox.is_empty(), "Warteschlange leer")
	controls.start_build(SOLAR)

func _build_drag(from: Vector3, to: Vector3, mods: Dictionary) -> int:
	await _builder()
	var before := sent.size()
	await _sweep([from, to], LEFT, mods)
	await _answered_all(before)
	return before

func _rectangle() -> void:
	# Jeder Zug bekommt eigenen Baugrund: der Mock stellt bestellte Gebaeude sofort hin.
	await _look(Vector3(2000, 0, 1150), 2200.0)
	# Start 2000/1216, Ende 2304/1504 im Raster, Schritt 144: je Achse 3 Plaetze.
	var before: int = await _build_drag(Vector3(2000, 0, 1210), Vector3(2300, 0, 1510), {"shift": true, "alt": true})
	var full := [[2000.0, 1216.0], [2144.0, 1216.0], [2288.0, 1216.0], [2288.0, 1360.0], [2144.0, 1360.0],
		[2000.0, 1360.0], [2000.0, 1504.0], [2144.0, 1504.0], [2288.0, 1504.0]]
	_check(_places(before) == full, "Shift+Alt: Rechteck in Schlangenlinie %s" % [_places(before)])
	_check(_since(before).all(func(m): return m["type"] == "build" and m["def"] == SOLAR and m["units"] == [CON] \
		and m["facing"] == 0 and m["queue"] == true and m.size() == 7) and controls.placement.active(),
		"Rechteck: Bauauftraege angehaengt, Modus bleibt")
	before = await _build_drag(Vector3(2640, 0, 1210), Vector3(2940, 0, 1510),
		{"shift": true, "alt": true, "ctrl": true})
	var rim := [[2640.0, 1360.0], [2640.0, 1504.0], [2784.0, 1504.0], [2928.0, 1504.0], [2928.0, 1360.0],
		[2928.0, 1216.0], [2784.0, 1216.0], [2640.0, 1216.0]]
	_check(_places(before) == rim, "Shift+Alt+Ctrl: nur der Rand %s" % [_places(before)])
	# Reihe: ohne Ctrl schraeg, mit Ctrl gerade auf der laengeren Achse.
	before = await _build_drag(Vector3(1360, 0, 1210), Vector3(1810, 0, 1360), {"shift": true})
	_check(_places(before) == [[1360.0, 1216.0], [1504.0, 1264.0], [1648.0, 1312.0], [1792.0, 1360.0]],
		"Shift: schraege Reihe %s" % [_places(before)])
	before = await _build_drag(Vector3(1360, 0, 1500), Vector3(1810, 0, 1650), {"shift": true, "ctrl": true})
	_check(_places(before) == [[1360.0, 1504.0], [1504.0, 1504.0], [1648.0, 1504.0], [1792.0, 1504.0]],
		"Shift+Ctrl: gerade Reihe %s" % [_places(before)])
	# Ohne Shift keine Reihe: ein Gebaeude am Loslasspunkt, Bauauftrag beendet.
	await _builder()
	before = sent.size()
	var at: Vector2 = await _pull([Vector3(1000, 0, 760), Vector3(1300, 0, 1060)], LEFT)
	_check(view.ghost.row.is_empty(), "ohne Shift keine Reihen-Vorschau")
	_button(at, LEFT, false)
	await _frames()
	await _answered_all(before)
	_check(sent.size() == before + 1 and _places(before) == [[1296.0, 1056.0]] and not _last().has("queue") \
		and not controls.placement.active(), "ohne Shift ein Gebaeude am Loslasspunkt: %s" % [_places(before)])
	# Zusatztasten zaehlen laufend: Shift und Alt erst waehrend des Zugs, die Vorschau folgt.
	var from := Vector3(1360, 0, 760)
	var to := Vector3(1660, 0, 1060)
	await _builder()
	before = sent.size()
	at = await _pull([from, to], LEFT)
	_hold(KEY_SHIFT, true)
	await _frames()
	var in_row: int = view.ghost.row.size()
	_hold(KEY_ALT, true)
	await _frames()
	var in_box: int = view.ghost.row.size()
	await _shot("f5-rechteck")
	_hold(KEY_SHIFT, false)
	await _frames()
	_check(in_row == 3 and in_box == 9 and view.ghost.row.is_empty() and sent.size() == before,
		"Vorschau folgt Shift und Alt: %d, %d" % [in_row, in_box])
	_hold(KEY_ALT, false)
	_button(at, LEFT, false)
	await _frames()
	await _answered_all(before)
	_check(sent.size() == before + 1, "Shift vor dem Loslassen weg: ein Gebaeude")
	await _builder()
	before = sent.size()
	at = await _pull([Vector3(2640, 0, 600), Vector3(2940, 0, 900)], LEFT, {"shift": true})
	_button(at, LEFT, false)
	await _frames()
	await _answered_all(before)
	_check(sent.size() == before + 1 and not _last().has("queue"), "Shift beim Loslassen weg: ein Gebaeude, ersetzt")

func _spacing() -> void:
	var placement: RefCounted = controls.placement
	var keys: Object = main.host.keys
	_check(keys.specs("buildspacing_inc") == ["Any+Z"] and keys.specs("buildspacing_dec") == ["Any+X"],
		"Tasten Z und X wie ZK")
	await _builder()
	_check(placement.spacing() == 4, "gemerkter Wert gilt vor dem Katalog")
	var before := sent.size()
	await _key(KEY_Z)
	_check(placement.spacing() == 5, "Z vergroessert")
	var from := Vector3(2000, 0, 850)
	var to := Vector3(2450, 0, 850)
	await _sweep([from, to], LEFT, {"shift": true})
	await _answered_all(before)
	_check(_places(before) == [[2000.0, 848.0], [2160.0, 848.0], [2320.0, 848.0], [2480.0, 848.0]].slice(0,
		sent.size() - before) and sent.size() - before == 4, "Reihe mit Abstand 5, Schritt 160: %s" % [_places(before)])
	await _builder()
	for i in 7:
		await _key(KEY_X, {"shift": true})
	_check(placement.spacing() == 0, "X verkleinert bis 0")
	before = sent.size()
	await _sweep([Vector3(2000, 0, 1040), Vector3(2250, 0, 1040)], LEFT, {"shift": true})
	await _answered_all(before)
	_check(_places(before) == [[2000.0, 1040.0], [2080.0, 1040.0], [2160.0, 1040.0], [2240.0, 1040.0]],
		"Abstand 0: Gebaeude an Gebaeude %s" % [_places(before)])
	var distance: float = view.camera.distance_goal
	var at := _screen_of(from)
	_motion(at)
	for i in 3:
		await _click(at, MOUSE_BUTTON_WHEEL_UP, {"shift": true})
	await _click(at, MOUSE_BUTTON_WHEEL_DOWN, {"shift": true})
	_check(placement.spacing() == 2 and view.camera.distance_goal == distance, "Shift+Rad: Abstand, kein Zoom")
	await _click(at, MOUSE_BUTTON_WHEEL_UP)
	_check(placement.spacing() == 2 and view.camera.distance_goal < distance, "Rad ohne Shift zoomt")
	var again: RefCounted = placement.get_script().new(state)
	again.spacing_path = SPACING_FILE
	_check(again.spacing(SOLAR) == 2 and again.spacing("energywind") == 4, "je Typ gemerkt und gespeichert")
	controls.cancel_mode()
	await _key(KEY_Z)
	_check(placement.spacing(SOLAR) == 2, "Z ohne Bauauftrag ohne Wirkung")
	controls.start_build(SOLAR)
	for i in 2:
		await _key(KEY_Z)
	controls.cancel_mode()

# Ziehen zwischen zwei Kartenpunkten; liefert die Zahl der vorher gesendeten Befehle.
func _drag_world(from: Vector3, to: Vector3, mods := {}) -> int:
	var before := sent.size()
	await _sweep([from, to], LEFT, mods)
	return before

func _circle_is(m: Dictionary, command: int, center: Vector3, radius: float) -> bool:
	var p: Array = m.get("params", [])
	return m.get("cmd") == command and p.size() == 4 and Vector2(p[0] - center.x, p[2] - center.z).length() < 3.0 \
		and absf(p[3] - radius) < 4.0

func _area() -> void:
	await _look(Vector3(2200, 0, 2450), 2600.0)
	var group := _army().slice(0, 60)
	state.select(group)
	await _frames(10)
	var center := Vector3(2000, 0, 2300)
	var edge := Vector3(2300, 0, 2300)
	await _key(KEY_F)
	var before := sent.size()
	var at: Vector2 = await _pull([center, edge], LEFT)
	_check(sent.size() == before and view.formation.visible and view.formation.points.size() == 1 \
		and absf(view.formation.circle.get("radius", 0.0) - 300.0) < 4.0, "Kreis-Vorschau: %s" % view.formation.circle)
	await _shot("f6-kreis")
	_button(at, LEFT, false)
	await _frames()
	await _answered_all(before)
	var m := _body(_last())
	_check(sent.size() == before + 1 and _circle_is(m, 20, center, 300.0) and m.keys() == ["msg", "type", "units",
		"cmd", "params"] and m["type"] == "cmd" and m["units"] == group, "Flaechenangriff: %s" % m)
	_check(controls.order == "" and not view.formation.visible and state.selected == group, "Zielwahl beendet")
	await _key(KEY_F)
	before = await _drag_world(center, edge, {"shift": true, "ctrl": true})
	await _answered_all(before)
	m = _body(_last())
	_check(sent.size() == before + 1 and _circle_is(m, 20, center, 300.0) and m["queue"] == true and m["ctrl"] == true \
		and not m.has("alt") and controls.order == "attack", "Shift+Ctrl: angehaengt, Ctrl mitgesendet, Zielwahl bleibt")
	# Weniger als 25 Pixel Mausweg: gewoehnlicher Angriff auf den Boden.
	at = _screen_of(center)
	before = sent.size()
	_motion(at)
	_button(at, LEFT, true)
	_motion(at + Vector2(20, 0), MOUSE_BUTTON_MASK_LEFT)
	await _frames()
	_check(sent.size() == before and not view.formation.visible, "20 Pixel: noch kein Kreis")
	_button(at + Vector2(20, 0), LEFT, false)
	await _frames()
	await _answered_all(before)
	_check(sent.size() == before + 1 and _last()["type"] == "attack" and _last()["units"] == group \
		and _flat(_last()["target"], center) < 3.0 and controls.order == "", "kurzer Zug: Angriff am Druckpunkt")
	await _key(KEY_F)
	before = sent.size()
	_button(at, LEFT, true)
	_motion(at + Vector2(30, 0), MOUSE_BUTTON_MASK_LEFT)
	_button(at + Vector2(30, 0), LEFT, false)
	await _frames()
	await _answered_all(before)
	_check(sent.size() == before + 1 and _last().get("cmd") == 20, "30 Pixel: Kreis")
	# Rechte Taste bricht ab.
	await _key(KEY_F)
	before = sent.size()
	at = await _pull([center, edge], LEFT)
	await _other(at, RIGHT)
	_button(at, LEFT, false)
	await _frames()
	_check(sent.size() == before and controls.order == "attack" and not view.formation.visible, "Rechtsklick bricht den Kreis ab")
	# Alt: Angriffslinie statt Kreis (ZK requiresAlt), links und rechts, ohne Raenge.
	for button in [LEFT, RIGHT]:
		_setting("right_line", button == RIGHT)  # a right button line needs the setting (ZK RMBLineFormation)
		if controls.order == "":
			await _key(KEY_F)
		before = sent.size()
		await _sweep([Vector3(1400, 0, 2300), Vector3(2600, 0, 2300)], button, {"alt": true})
		await _answered_all(before)
		var list := sent.slice(before)
		_check(list.size() == 60 and list.all(func(c): return c["type"] == "attack" and c["units"].size() == 1 \
			and absf(c["target"][2] - 2300.0) < 3.0 and c.has("right") == (button == RIGHT)) \
			and _spread_of(list) > 12.0 and controls.order == "", "Alt-Zug: 60 Angriffe auf der Linie")
	_setting("right_line", false)
	await _key(KEY_F)
	before = sent.size()
	await _click(at, RIGHT)
	_check(sent.size() == before and controls.order == "", "Rechtsklick ohne Alt beendet die Zielwahl")

# Befehlskatalog der Auswahl, wie ihn die echte Bridge meldet (die Mock-Szene kennt nur attack und rawmove).
func _descs(list: Array) -> void:
	await _frames(20)  # erst die Antwort des Mocks auf die Auswahl
	var commands_list := list.map(func(d):
		var entry := {"id": d[0], "name": d[1], "action": d[1], "type": d[2], "units": d[3]}
		if d.size() > 4:
			entry.merge({"states": d[4], "value": 2})
		return entry)
	state.handle({"protocol_version": WorldState.PROTOCOL_VERSION, "msg": "command_descs", "commands": commands_list})

# Antworten abwarten; der Mock lehnt nachgereichte Befehle ab.
func _drain(from: int) -> void:
	await _until(func(): return commands.outbox.is_empty() and sent.slice(from).all(func(m):
		return accepted.has(m["id"])) or rejected.size() >= sent.size() - from, "beantwortet")
	await _frames(20)
	rejected.clear()

func _catalog_area() -> void:
	state.select([CON])
	await _look(Vector3(2200, 0, 2450), 2600.0)
	await _descs([[90, "reclaim", "icon_unit_feature_or_area", [CON]], [40, "repair", "icon_unit_or_area", [CON]],
		[30100, "areamex", "icon_area", [CON]]])
	var center := Vector3(2000, 0, 2300)
	var edge := Vector3(2000, 0, 2500)
	var first := sent.size()
	await _key(KEY_E)
	_check(controls.order == "reclaim", "E: Zurueckgewinnen")
	var before: int = await _drag_world(center, edge)
	_check(sent.size() == before + 1 and _circle_is(_last(), 90, center, 200.0) and _last()["units"] == [CON] \
		and controls.order == "", "Reclaim-Kreis: %s" % _body(_last()))
	await _key(KEY_E)
	before = sent.size()
	await _click(_screen_of(center))
	_check(sent.size() == before and controls.order == "reclaim", "Klick auf leeren Boden: nichts")
	var target := _screen(2000)
	await _click(target)
	_check(sent.size() == before + 1 and _last()["cmd"] == 90 and _last()["params"] == [view.pick(target)] \
		and view.pick(target) >= 0, "Klick auf Einheit: Ziel als Parameter")
	await _key(KEY_R)
	_check(controls.order == "repair", "R: Reparieren")
	before = await _drag_world(center, edge, {"shift": true})
	_check(sent.size() == before + 1 and _circle_is(_last(), 40, center, 200.0) and _last()["queue"] == true,
		"Reparaturkreis angehaengt")
	before = sent.size()
	await _click(_screen_of(center))
	_check(sent.size() == before, "Reparieren: Klick auf leeren Boden wie bisher ohne Befehl")
	await _key(KEY_ESCAPE)
	controls.start_order("areamex")
	before = sent.size()
	await _click(_screen_of(center))
	_check(sent.size() == before + 1 and _circle_is(_last(), 30100, center, 0.0), "reiner Flaechenbefehl: Radius 0")
	controls.start_order("unbekannt")
	_check(controls.order == "", "unbekannter Befehl: keine Zielwahl")
	await _drain(first)

func _targets_of(list: Array, ids: Array) -> Array:
	var out := list.filter(func(m): return m["units"][0] in ids).map(func(m): return m["target"])
	out.sort_custom(func(a, b): return a[0] < b[0])
	return out

# Alle Ziele auf Hoehe z, in gleichem Abstand von x0 bis x1.
func _evenly(list: Array, count: int, x0: float, x1: float, z: float) -> bool:
	return list.size() == count and range(count).all(func(i):
		return absf(list[i][0] - (x0 + (x1 - x0) * i / (count - 1))) < 4.0 and absf(list[i][2] - z) < 4.0)

func _ranks() -> void:
	var nodes := Formation.rank_nodes([Vector3(0, 0, 0), Vector3(100, 0, 0)], [3, 1, 3, 1])
	_check(nodes == {3: [Vector3(0, 0, 0), Vector3(100, 0, 0)], 1: [Vector3(0, 0, 200), Vector3(100, 0, 200)]},
		"Raenge: 100 Elmos je Rang unter dem hoechsten: %s" % [nodes])
	var south := Formation.rank_nodes([Vector3(0, 0, 0), Vector3(0, 0, 100)], [2, 0])
	_check(south == {2: [Vector3(0, 0, 50)], 0: [Vector3(-200, 0, 50)]}, "Linie nach Sueden rueckt nach Westen: %s" % [south])
	await _look(Vector3(2200, 0, 2450), 2600.0)
	var high := _army().slice(0, 10)
	var mid := _army().slice(10, 20)
	var low := _army().slice(20, 30)
	var group := high + mid + low
	var first := sent.size()
	for entry in [[high, 3], [low, 0]]:
		state.select(entry[0])
		await _descs([[13988, "formation_rank", "icon_mode", entry[0], ["Lowest", "Low", "Medium", "High"]]])
		var before := sent.size()
		commands.set_state("formation_rank", entry[1])
		_check(_since(before) == [{"msg": "command", "type": "cmd", "units": entry[0], "cmd": 13988,
			"params": [entry[1]]}], "Rang %d gesetzt: %s" % [entry[1], _since(before)])
	await _drain(first)
	_check(commands.rank(high[0]) == 3 and commands.rank(mid[0]) == 2 and commands.rank(low[9]) == 0, "Raenge gemerkt")
	state.select(group)
	await _frames()
	_setting("right_line", true)
	for run in [[[1400.0, 2600.0], 100.0, ""], [[2600.0, 1400.0], -100.0, "fight"]]:
		if run[2] == "fight":
			await _key(KEY_A)
		var before := sent.size()
		var line := [Vector3(run[0][0], 0, 2450), Vector3(run[0][1], 0, 2450)]
		var at: Vector2 = await _pull(line, RIGHT)
		_check(view.formation.points.size() == 30 and view.formation.points.filter(func(p):
			return absf(p.z - 2450.0 - run[1] * 3) < 4.0).size() == 10, "Vorschau mit Raengen")
		await _shot("f7-raenge")
		_button(at, RIGHT, false)
		await _frames()
		await _answered_all(before)
		var list := sent.slice(before)
		_check(list.size() == 30 and _evenly(_targets_of(list, high), 10, 1400, 2600, 2450.0) \
			and _evenly(_targets_of(list, mid), 10, 1400, 2600, 2450.0 + run[1]) \
			and _evenly(_targets_of(list, low), 10, 1400, 2600, 2450.0 + run[1] * 3),
			"drei Raenge als drei Linien, Versatz %.0f je Rang" % run[1])
	# Angriffslinie kennt keine Raenge.
	await _key(KEY_F)
	var before := sent.size()
	await _sweep([Vector3(1400, 0, 2450), Vector3(2600, 0, 2450)], LEFT, {"alt": true})
	await _answered_all(before)
	_check(sent.slice(before).all(func(m): return absf(m["target"][2] - 2450.0) < 4.0), "Angriff ohne Raenge")
	# Rechtsklick auf den Knopf schaltet wie das ZK-Widget rueckwaerts.
	state.select(high)
	await _descs([[13988, "formation_rank", "icon_mode", high, ["Lowest", "Low", "Medium", "High"]]])
	first = sent.size()
	commands.cmd(13988, [3], false, {"right": true})
	_check(commands.rank(high[0]) == 1, "Rechtsklick: Rang (3 + 2) %% 4")
	await _drain(first)
	# The button: hidden by default as in Zero-K, shown by the orders setting; both mouse buttons cycle.
	var panel: Control = main.host.widget("orders").panel
	_check(not panel.state_tiles.has("formation_rank"), "rank button hidden by default")
	main.host.settings.set_value("orders", "formation_rank", true)
	await _frames()
	_check(panel.state_tiles.has("formation_rank"), "rank button shown by the setting")
	first = sent.size()
	for entry in [[LEFT, 3], [RIGHT, 2]]:
		var before_click := sent.size()
		await _tile(panel.state_tiles, "formation_rank", entry[0])
		_check(_since(before_click) == [{"msg": "command", "type": "cmd", "units": high, "cmd": 13988,
			"params": [entry[1]]}] and commands.rank(high[0]) == entry[1],
			"rank button: value %d: %s" % [entry[1], _since(before_click)])
	await _drain(first)
	main.host.settings.set_value("orders", "formation_rank", false)
	await _frames()
	_check(not panel.state_tiles.has("formation_rank"), "rank button hidden again")
	commands.ranks.clear()
	_setting("right_line", false)

func _cmd_message(units: Array, command: int, point: Vector3, extra: Dictionary, m: Dictionary) -> bool:
	var body := m.duplicate()
	var p: Array = body.get("params", [])
	body.erase("params")
	var wanted := {"msg": "command", "type": "cmd", "units": units, "cmd": command, "meta": true}
	wanted.merge(extra)
	return body == wanted and p.size() == 3 and Vector2(p[0] - point.x, p[2] - point.z).length() < 3.0

func _front() -> void:
	await _look(Vector3(2200, 0, 2450), 2600.0)
	var group := _army().slice(0, 20)
	state.select(group)
	await _frames(20)
	var spot := Vector3(2400, 0, 2300)
	var at := _screen_of(spot)
	main.set_process(false)  # ohne Snapshots: die Einheiten erreichen ihr Ziel nicht, bevor verglichen ist
	var before := sent.size()
	await _click(at, RIGHT)
	var planned: String = _last()["id"]
	var open := group.filter(func(id): return state.orders.has(id))
	_hold(KEY_SPACE, true)
	await _click(at, RIGHT)
	var kept := open.filter(func(id): return state.orders.has(id))
	_check(not kept.is_empty() and kept.all(func(id):
		return state.orders[id].map(func(o): return o["command"]) == [planned]), "vorhandene Ziele bleiben")
	main.set_process(true)
	await _answered_all(before)
	_check(sent.size() == before + 2 and _cmd_message(group, 31109, spot, {"right": true}, _since(before)[1]),
		"Leertaste+Rechtsklick: rawmove mit meta %s" % [_since(before)])
	before = sent.size()
	await _click(at, RIGHT, {"shift": true})
	await _answered_all(before)
	_check(sent.size() == before + 1 and _cmd_message(group, 31109, spot, {"right": true, "queue": true},
		_since(before)[0]), "mit Shift: queue und meta (ZK sucht den kleinsten Umweg)")
	await _key(KEY_F)
	before = sent.size()
	await _click(at)
	await _answered_all(before)
	_check(sent.size() == before + 1 and _cmd_message(group, 20, spot, {}, _since(before)[0]) \
		and controls.order == "", "Angriffsziel vorn")
	await _key(KEY_F)
	before = await _drag_world(spot, spot + Vector3(200, 0, 0))
	await _answered_all(before)
	_check(sent.size() == before + 1 and _last()["meta"] == true and _circle_is(_last(), 20, spot, 200.0),
		"Flaechenangriff vorn")
	# fight bietet der Mock nicht an: nichts senden, nie ersatzweise ein ersetzender Befehl.
	await _key(KEY_A)
	before = sent.size()
	await _click(at)
	await _sweep([Vector3(1400, 0, 2300), Vector3(2600, 0, 2300)], RIGHT)
	_check(sent.size() == before, "ohne Katalogeintrag nichts gesendet")
	await _key(KEY_ESCAPE)
	state.select(group)
	await _frames()
	before = sent.size()
	await _sweep([Vector3(1400, 0, 2300), Vector3(2600, 0, 2300)], RIGHT, {"shift": true})
	await _answered_all(before)
	var list := _since(before)
	var ids := {}
	for m in list:
		ids[m["units"][0]] = true
	_check(list.size() == 20 and ids.size() == 20 and list.all(func(m): return _cmd_message(m["units"], 31109,
		Vector3(m["params"][0], 0, 2300), {"right": true}, m) and m["units"].size() == 1),
		"Linie vorn: je Einheit cmd mit meta, ohne queue")
	# Eine Einheit: erster Wegpunkt vorn, die weiteren angehaengt.
	state.select([CON])
	await _frames(20)
	before = sent.size()
	await _sweep([Vector3(1300, 0, 2400), Vector3(1700, 0, 2400)], RIGHT)
	await _answered_all(before)
	list = _since(before)
	var begin: Array = list[0].get("params", [0, 0, 0])  # ZK: the first waypoint is where the line has begun
	_check(list.size() >= 4 and begin[0] > 1300.0 and begin[0] < 1400.0 \
		and _cmd_message([CON], 31109, Vector3(begin[0], 0, 2400), {"right": true}, list[0]) \
		and list.slice(1).all(func(m): return m["type"] == "move" and m["queue"] == true and not m.has("meta")),
		"Wegpunkte: erster vorn, %d angehaengt" % (list.size() - 1))
	controls.start_build(SOLAR)
	before = sent.size()
	await _click(_screen_of(Vector3(2800, 0, 1700)))
	await _sweep([Vector3(2800, 0, 1700), Vector3(3100, 0, 1700)], LEFT, {"shift": true})
	_check(sent.size() == before and controls.placement.active(), "Bauen vorn: Protokoll kann es nicht, nichts gesendet")
	controls.cancel_mode()
	controls.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	state.select(group)
	await _frames()
	before = sent.size()
	await _click(at, RIGHT)
	_check(sent.size() == before + 1 and _last()["type"] == "move", "Fensterwechsel vergisst die Leertaste")
	_hold(KEY_SPACE, true)
	_hold(KEY_SPACE, false)
	before = sent.size()
	await _click(at, RIGHT)
	_check(sent.size() == before + 1 and _last()["type"] == "move", "losgelassen: gewoehnlicher Befehl")
	await _answered_all(before)

func _over_limit() -> void:
	await _look(Vector3(2200, 0, 2450), 2600.0)
	var all := _army()
	state.select(all)
	await _frames(20)
	var spot := Vector3(2400, 0, 2300)
	var before := sent.size()
	await _click(_screen_of(spot), RIGHT)
	await _answered_all(before)
	var list := _since(before)
	_check(list.size() == 2 and list[0]["units"] == all.slice(0, 256) and list[1]["units"] == all.slice(256) \
		and list[0]["target"] == list[1]["target"] and list.all(func(m): return m["type"] == "move" \
		and m["right"] == true and not m.has("queue")), "300 Einheiten: zwei Befehle (256 und 44)")
	# Wer schon am Ziel steht, hat kein offenes Ziel mehr; alle uebrigen tragen die id ihres Teilbefehls.
	var wrong := range(all.size()).filter(func(i): return state.orders.get(all[i], []).any(func(o):
		return o["command"] != sent[before + (0 if i < 256 else 1)]["id"]))
	_check(wrong.is_empty() and state.orders.has(all[299]), "Ziele je Teilbefehl vorgemerkt")
	before = sent.size()
	await _key(KEY_S)
	await _answered_all(before)
	_check(_since(before) == [{"msg": "command", "type": "stop", "units": all.slice(0, 256)},
		{"msg": "command", "type": "stop", "units": all.slice(256)}]
		and not all.any(func(id): return state.orders.has(id)), "Stopp fuer alle 300")

# Vorn eingereiht auf eine Einheit: Sie selbst bekommt den Befehl nicht.
func _front_self() -> void:
	var pair := [CON, 2000]
	state.select(pair)
	await _descs([[40, "repair", "icon_unit_or_area", pair]])
	var before := sent.size()
	commands.front("repair", CON)
	var got := _since(before)
	_check(got.size() == 1 and got[0]["units"] == [2000] and got[0]["params"] == [CON] and got[0]["meta"] == true,
		"vorn auf eine eigene Einheit: nicht an sie selbst %s" % [got])
	await _drain(before)

# Die Angriffslinie verteilt alle Gewaehlten gemeinsam (ZK gruppiert nur Bewegungsbefehle nach Typ).
func _alt_line_groups() -> void:
	await _look(Vector3(2200, 0, 2450), 2600.0)
	var group := _army().slice(0, 6) + _army().slice(220, 226)  # sechs Bandits, sechs Outlaws
	state.select(group)
	await _frames(20)
	main.set_process(false)  # Standorte selbst setzen: die Typen stehen abwechselnd nebeneinander
	for i in 6:
		for k in 2:
			var u: Dictionary = state.units[group[i + 6 * k]].duplicate()
			u["pos"] = Vector3(1500 + 100 * i + 600 * k, u["pos"].y, 2450)  # Bandits links, Outlaws rechts
			state.apply_unit(u)
	await _key(KEY_F)
	var before := sent.size()
	await _sweep([Vector3(1500, 0, 2300), Vector3(2600, 0, 2300)], LEFT, {"alt": true})
	main.set_process(true)
	await _answered_all(before)
	var list := sent.slice(before)
	list.sort_custom(func(a, b): return a["target"][0] < b["target"][0])
	var types := list.map(func(m): return state.units[m["units"][0]]["defid"])
	_check(list.size() == 12 and types.slice(0, 6).all(func(t): return t == types[0]) and types[-1] != types[0] \
		and types.slice(6).all(func(t): return t == types[-1]), "Angriffslinie ohne Typgruppen, kurze Wege: %s" % [types])

# Katalogbefehl per Klick: Alt, Ctrl und die Leertaste gehen mit.
func _click_mods() -> void:
	state.select([CON])
	await _look(Vector3(2200, 0, 2450), 2600.0)
	await _descs([[90, "reclaim", "icon_unit_feature_or_area", [CON]], [30100, "areamex", "icon_area", [CON]]])
	var first := sent.size()
	await _key(KEY_E)
	var before := sent.size()
	await _click(_screen(2000), LEFT, {"alt": true, "ctrl": true})
	_check(sent.size() == before + 1 and _last().get("cmd") == 90 and _last().get("alt") == true \
		and _last().get("ctrl") == true, "Klick auf Einheit mit Alt und Ctrl: %s" % [_since(before)])
	controls.start_order("reclaim")  # kurz gezogen (unter der Kreisschwelle): Klick auf die Einheit
	before = sent.size()
	var at := _screen(2000)
	_motion(at, 0, {})
	_button(at, LEFT, true, {"alt": true, "ctrl": true})
	_motion(at + Vector2(8, 0), 1, {"alt": true, "ctrl": true})
	_motion(at, 1, {"alt": true, "ctrl": true})
	_button(at, LEFT, false, {"alt": true, "ctrl": true})
	await _frames()
	_check(sent.size() == before + 1 and _last().get("cmd") == 90 and _last().get("alt") == true \
		and _last().get("ctrl") == true, "kurz gezogen mit Alt und Ctrl: %s" % [_since(before)])
	controls.start_order("areamex")
	before = sent.size()
	await _click(_screen_of(Vector3(2000, 0, 2300)), LEFT, {"ctrl": true})
	_check(sent.size() == before + 1 and _circle_is(_last(), 30100, Vector3(2000, 0, 2300), 0.0) \
		and _last().get("ctrl") == true and not _last().has("alt"), "Klick ohne Kreis mit Ctrl: %s" % [_since(before)])
	await _drain(first)

# Knoepfe des Befehlsmenues (widgets/orders) mit Leertaste oder Meta: vorn einreihen wie in der Welt.
func _button_front() -> void:
	state.select([CON])
	await _look(Vector3(2200, 0, 2450), 2600.0)
	await _descs([[0, "stop", "icon", [CON]], [31109, "rawmove", "icon_map", [CON]], [31000, "selfd", "icon", [CON]],
		[34220, "priority", "icon_mode", [CON], ["Low", "Normal", "High"]]])
	main.set_process(false)  # sonst ersetzt die Antwort des Mocks den Katalog
	var panel: Control = main.host.widget("orders").panel
	var first := sent.size()
	var before := sent.size()
	await _tile(panel.tiles, "selfd")
	await _tile(panel.tiles, "stop")
	_check(sent.size() == before + 2 and _since(before)[0] == {"msg": "command", "type": "cmd", "cmd": 31000,
		"params": [], "units": [CON]} and _last()["type"] == "stop", "ohne Leertaste wie bisher: %s" % [_since(before)])
	_hold(KEY_SPACE, true)
	before = sent.size()
	await _tile(panel.tiles, "selfd")
	await _tile(panel.tiles, "selfd", LEFT, {"shift": true})
	await _tile(panel.tiles, "stop")
	await _key(KEY_S)
	var list := _since(before)
	_check(list.size() == 4 and list.all(func(m): return m["type"] == "cmd" and m.get("meta") == true \
		and m["units"] == [CON] and m["params"].is_empty()) and list.map(func(m): return int(m["cmd"])) == [31000,
		31000, 0, 0] and list[1].get("queue") == true and not list[0].has("queue"),
		"Leertaste: Sofortbefehl, Halt-Knopf und Taste S vorn: %s" % [list])
	before = sent.size()
	await _tile(panel.state_tiles, "priority")
	_check(sent.size() == before + 1 and _last().get("cmd") == 34220 and not _last().has("meta"),
		"Zustandsknopf ohne meta: %s" % [_since(before)])
	# Zielbefehl: Knopf, dann Klick aufs Ziel.
	await _tile(panel.tiles, "move")
	before = sent.size()
	var spot := Vector3(2000, 0, 2300)
	await _click(_screen_of(spot))
	_check(sent.size() == before + 1 and _cmd_message([CON], 31109, spot, {}, _since(before)[0]),
		"Bewegen-Knopf, Ziel mit Leertaste: vorn %s" % [_since(before)])
	_hold(KEY_SPACE, false)
	before = sent.size()
	await _tile(panel.tiles, "selfd", LEFT, {"meta": true})
	await _tile(panel.tiles, "stop", LEFT, {"meta": true})
	_check(sent.size() == before + 2 and _since(before).all(func(m): return m.get("meta") == true \
		and m["type"] == "cmd"), "Meta am Mausklick ebenso: %s" % [_since(before)])
	_hold(KEY_META, true)
	_hold(KEY_META, false)
	before = sent.size()
	await _key(KEY_S)
	_check(sent.size() == before + 1 and _last()["type"] == "stop", "Meta losgelassen: S leert wieder")
	# Meta wie vom Betriebssystem: die Taste selbst, dann jedes weitere Tastenereignis mit gesetztem Flag.
	for run in [[true, false], [true, true], [false, false]]:  # [Meta-Taste gemeldet, Shift]
		if run[0]:
			_hold(KEY_META, true)
		before = sent.size()
		await _key(KEY_S, {"meta": true, "shift": run[1]})
		_check(sent.size() == before + 1 and _last()["type"] == "cmd" and _last()["cmd"] == 0 and _last().get("meta") == true \
			and _last()["units"] == [CON], "Meta+S (Meta-Ereignis %s, Shift %s): Stop vorn %s" % [run[0], run[1], _since(before)])
		_hold(KEY_META, false)
	before = sent.size()
	await _key(KEY_S)
	_check(sent.size() == before + 1 and _last()["type"] == "stop", "danach S ohne Meta: leert wieder")
	_hold(KEY_META, true)
	await _key(KEY_M, {"meta": true})
	_check(controls.order == "move", "Meta+M: Zielwahl Bewegen")
	before = sent.size()
	await _click(_screen_of(spot), LEFT, {"meta": true})
	_hold(KEY_META, false)
	_check(sent.size() == before + 1 and _cmd_message([CON], 31109, spot, {}, _since(before)[0]),
		"Meta+M, Ziel mit Meta: vorn %s" % [_since(before)])
	for run in [[2000, KEY_A, "fight"], [2000, KEY_P, "patrol"], [2000, KEY_F, "attack"], [CON, KEY_R, "repair"],
			[CON, KEY_E, "reclaim"]]:
		controls.cancel_mode()
		state.select([run[0]])
		await _descs([[90, "reclaim", "icon_unit_feature_or_area", [CON]]])
		_hold(KEY_META, true)
		await _key(run[1], {"meta": true})
		_hold(KEY_META, false)
		_check(controls.order == run[2], "Meta+%s: Zielwahl %s (%s)" % [OS.get_keycode_string(run[1]), run[2], controls.order])
	controls.cancel_mode()
	state.select([CON])
	await _descs([[31000, "selfd", "icon", [CON]]])
	_hold(KEY_META, true)
	before = sent.size()
	await _key(KEY_S, {"meta": true})
	_hold(KEY_META, false)
	_check(sent.size() == before, "Meta+S ohne Stop im Katalog: nichts gesendet")
	_hold(KEY_SPACE, true)
	before = sent.size()
	await _key(KEY_S)
	_hold(KEY_SPACE, false)
	_check(sent.size() == before, "Stop fehlt im Katalog: nichts gesendet, kein ersetzender Befehl")
	main.set_process(true)
	# Der Mock kennt selfd und Stop nicht und lehnt sie ab: jede Nachricht ist angenommen oder abgelehnt.
	await _until(func(): return commands.outbox.is_empty() and sent.slice(first).filter(func(m):
		return accepted.has(m["id"])).size() + rejected.size() >= sent.size() - first, "alle beantwortet")
	rejected.clear()

# ---- Minimap (widgets/minimap ueber widgets/host/api_intents.gd)

func _minimap_at(point: Vector3) -> Vector2:
	var widget: Node = main.host.widget("minimap")
	return widget.panel.get_global_rect().position + widget.map.position + widget.to_map(Vector2(point.x, point.z))

func _minimap() -> void:
	var group := _army().slice(0, 20)
	state.select(group)
	await _look(Vector3(2200, 0, 2450), 2600.0)
	var spot := Vector3(5000, 0, 1000)  # keine Einheit in der Naehe
	var at := _minimap_at(spot)
	var before := sent.size()
	await _click(at, RIGHT)
	_check(sent.size() == before + 1 and _last()["type"] == "move", "Minimap-Rechtsklick: Fahren")
	_hold(KEY_SPACE, true)
	before = sent.size()
	await _click(at, RIGHT)
	await _click(at, RIGHT, {"shift": true})
	_hold(KEY_SPACE, false)
	await _answered_all(before)
	var list := sent.slice(before)
	_check(list.size() == 2 and list.all(func(m): return m["type"] == "cmd" and m["cmd"] == 31109 \
		and m["meta"] == true and m["units"] == group) and not list[0].has("queue") and list[1].get("queue") == true,
		"Minimap-Rechtsklick mit Leertaste: vorn einreihen %s" % [_since(before)])
	before = sent.size()
	var e := InputEventMouseButton.new()
	e.position = at
	e.global_position = at
	e.button_index = RIGHT
	e.meta_pressed = true
	e.pressed = true
	get_viewport().push_input(e, true)
	e = e.duplicate()
	e.pressed = false
	get_viewport().push_input(e, true)
	await _frames()
	await _answered_all(before)
	_check(sent.size() == before + 1 and _last().get("meta") == true, "Meta-Taste an der Maus ebenso")
	await _key(KEY_F)
	_hold(KEY_SPACE, true)
	before = sent.size()
	await _click(at)
	_hold(KEY_SPACE, false)
	await _answered_all(before)
	_check(sent.size() == before + 1 and _last().get("cmd") == 20 and _last().get("meta") == true \
		and controls.order == "", "Minimap: Angriffsziel vorn %s" % [_since(before)])
	controls.start_build(SOLAR)
	if not controls.placement.active():
		state.select([CON])
		await _frames(20)
		controls.start_build(SOLAR)
	_hold(KEY_SPACE, true)
	before = sent.size()
	await _click(at)
	_hold(KEY_SPACE, false)
	_check(sent.size() == before and controls.placement.active(), "Minimap: Bauen vorn sendet nichts, Auftrag bleibt")
	controls.cancel_mode()
	await _minimap_catalog(Vector3(5000, 0, 3000))

# Zurueckgewinnen und Metallbereich auf der Minimap: Ziel senden oder den Klick sichtbar frei lassen.
func _minimap_catalog(spot: Vector3) -> void:
	# A point no unit was ordered to: how far the mock units have come depends on the speed of the run, and reclaim
	# on a unit at the point sends a command.
	var at := _minimap_at(spot)
	_check(main.host.widget("minimap").unit_at(at - main.host.widget("minimap").panel.global_position) == -1,
		"minimap: no unit at the free point")
	state.select([CON])
	await _descs([[90, "reclaim", "icon_unit_feature_or_area", [CON]], [30100, "areamex", "icon_area", [CON]]])
	var first := sent.size()
	await _look(Vector3(2200, 0, 2450), 2600.0)
	await _key(KEY_E)
	var before := sent.size()
	var goal: Vector3 = view.camera.focus_goal
	await _click(at)
	_check(sent.size() == before and controls.order == "reclaim" and _flat([goal.x, 0, goal.z], view.camera.focus_goal) > 500.0 \
		and _flat([spot.x, 0, spot.z], view.camera.focus_goal) < 150.0,
		"Minimap: Zurueckgewinnen ohne Ziel bewegt die Kamera, Zielwahl bleibt (%s)" % view.camera.focus_goal)
	var unit := 2299
	before = sent.size()
	await _click(_minimap_at(state.units[unit]["pos"]), LEFT, {"ctrl": true})
	var found: int = _last().get("params", [-1])[0]
	_check(sent.size() == before + 1 and _last()["cmd"] == 90 and state.units.has(found) \
		and _flat([state.units[found]["pos"].x, 0, state.units[found]["pos"].z], state.units[unit]["pos"]) < 150.0 \
		and _last().get("ctrl", false) and controls.order == "",
		"Minimap: Klick auf Einheit gewinnt sie zurueck %s" % [_since(before)])
	controls.start_order("areamex")
	before = sent.size()
	await _click(at)
	_check(sent.size() == before + 1 and _last().get("cmd") == 30100 and _flat([_last()["params"][0], 0, _last()["params"][2]], spot) < 40.0 \
		and _last()["params"][3] == 0.0 and controls.order == "", "Minimap: Metallbereich am Punkt %s" % [_since(before)])
	await _drain(first)

# ---- Line formation: assignment, path mode, group speed, target orders, guard, settings, minimap

func _setting(key: String, value: Variant) -> void:
	main.host.settings.set_value("formation", key, value)
	_check(controls.option(key) == value, "setting %s = %s" % [key, value])

func _selected(group: Array) -> void:
	controls.cancel_mode()
	state.select(group)
	await _frames(20)

# Small groups get the assignment with the smallest total distance; options of plan().
func _assignment() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 7
	var worst := 0.0
	for run in 60:
		var n := 2 + run % 5
		var units := []
		for i in n:
			units.append({"id": i, "def": "a", "from": Vector3(random.randf_range(0, 900), 0, random.randf_range(0, 900))})
		var line := [Vector3(0, 0, 400), Vector3(300, 0, 700), Vector3(900, 0, 100)]
		var spots: Array = Formation.nodes(line, n)
		var total := 0.0
		for pair in Formation.plan(units, line):
			total += _flat([pair[1].x, 0, pair[1].z], units[pair[0]]["from"])
		worst = maxf(worst, total - _best(units, spots, 0, {}))
	_check(worst < 0.01, "up to 6 units: minimal total distance (worst excess %.3f)" % worst)
	var mixed := []
	for i in 12:
		mixed.append({"id": i, "def": "a" if i < 6 else "b", "from": Vector3(i * 20.0, 0, 0), "rank": 1 if i < 6 else 2})
	var line := [Vector3(0, 0, 500), Vector3(1100, 0, 500)]
	var spread: Array = Formation.plan(mixed, line, Vector2.ZERO, {"gap": 200.0})
	var back := spread.filter(func(p): return p[0] < 6)
	_check(back.size() == 6 and back.all(func(p): return is_equal_approx(absf(p[1].z - 500.0), 200.0)),
		"rank gap from the options: %s" % [back])
	for ignore in [1, 6]:
		var flat := mixed.map(func(u): return {"id": u["id"], "def": u["def"], "from": u["from"]})
		var left := Formation.plan(flat, line, Vector2.ZERO, {"ignore": ignore}).filter(
			func(p): return p[0] < 6 and p[1].x < 550.0).size()
		_check((left == 3) if ignore == 1 else (left == 6), "ignored group size %d: %d of type a on the left" % [ignore, left])

func _best(units: Array, spots: Array, i: int, used: Dictionary) -> float:
	if i == units.size():
		return 0.0
	var best := INF
	for j in spots.size():
		if not used.has(j):
			used[j] = true
			best = minf(best, _flat([spots[j].x, 0, spots[j].z], units[i]["from"]) + _best(units, spots, i + 1, used))
			used.erase(j)
	return best

func _path_mode() -> void:
	await _look(Vector3(2200, 0, 2450), 2600.0)
	var group := _army().slice(0, 6)
	for run in [["move", KEY_M, false], ["move", KEY_M, true], ["fight", KEY_A, false]]:
		await _selected(group)
		await _key(run[1])
		if run[2]:
			_hold(KEY_SPACE, true)
		var before := sent.size()
		var at: Vector2 = await _pull([Vector3(1500, 0, 2300), Vector3(2100, 0, 2300)], LEFT, {"alt": true})
		var during := sent.size()
		_check(during - before >= 6 and view.formation.visible and view.formation.points.size() == during - before,
			"Alt path %s: %d waypoints while dragging" % [run[0], during - before])
		_button(at, LEFT, false, {"alt": true})
		_hold(KEY_SPACE, false)
		await _frames()
		await _answered_all(before)
		var list := _since(before)
		var apart := range(1, list.size()).all(func(i): return _step(list[i - 1], list[i]) > 50.0)
		_check(sent.size() - during <= 1 and apart and list.all(func(m): return m["units"] == group) \
			and not list[0].has("queue") and list.slice(1).all(func(m): return m.get("queue") == true \
			and not m.has("meta")) and controls.order == "",
			"Alt path: whole group per waypoint, first replaces, the rest appended, more than 50 apart: %s" % [list.slice(0, 2)])
		_check(list[0].get("meta", false) == run[2], "Alt path with Space: only the first waypoint goes to the front")
	# A catalog command as path of one unit.
	await _selected([2000])
	await _key(KEY_J)
	var before := sent.size()
	await _sweep([Vector3(1500, 0, 2300), Vector3(2100, 0, 2300)], LEFT)
	await _answered_all(before)
	var jumps := _since(before)
	_check(jumps.size() >= 6 and jumps.all(func(m): return m["type"] == "cmd" and m["cmd"] == 38521 \
		and m["params"].size() == 3) and not jumps[0].has("queue") and jumps[1].get("queue") == true,
		"one unit jumps along a path: %d" % jumps.size())

func _step(a: Dictionary, b: Dictionary) -> float:
	var p: Array = a.get("target", a.get("params"))
	var q: Array = b.get("target", b.get("params"))
	return Vector2(p[0] - q[0], p[2] - q[2]).length()

func _speeds(from: int) -> Array:
	return _since(from).filter(func(m): return m.get("cmd") == Commands.CMD_WANTED_SPEED)

func _group_speed() -> void:
	await _look(Vector3(2200, 0, 2450), 2600.0)
	var group := _army().slice(0, 12)
	await _selected(group)
	commands.paced.clear()
	var line := [Vector3(1500, 0, 2300), Vector3(2600, 0, 2300)]
	var before := sent.size()
	await _sweep(line, RIGHT)
	await _answered_all(before)
	_check(sent.size() == before + 12 and _speeds(before).is_empty(), "without Ctrl and never capped: no speed message")
	before = sent.size()
	main.set_process(false)  # no snapshot: the targets cannot be reached and dropped meanwhile
	await _sweep([line[0] + Vector3(0, 0, 400), line[1] + Vector3(0, 0, 400)], RIGHT, {"ctrl": true})
	var held: bool = state.orders.has(group[0])
	main.set_process(true)
	await _answered_all(before)
	var capped := {"msg": "command", "type": "cmd", "cmd": 38825, "params": [], "units": group, "ctrl": true}
	_check(sent.size() == before + 13 and _since(before)[-1] == capped and held,
		"Ctrl: group speed after the formation, targets stay: %s" % [_speeds(before)])
	before = sent.size()
	await _sweep(line, RIGHT)
	await _answered_all(before)
	var cleared := capped.duplicate()
	cleared.erase("ctrl")
	_check(_speeds(before) == [cleared] and commands.paced.is_empty(), "without Ctrl the cap is cleared")
	before = sent.size()
	await _click(_screen_of(Vector3(2000, 0, 2200)), RIGHT, {"ctrl": true})
	await _answered_all(before)
	_check(_speeds(before) == [capped], "a short Ctrl click caps the speed too")
	await _selected(_army())
	before = sent.size()
	await _sweep(line, RIGHT, {"ctrl": true})
	await _answered_all(before)
	var parts := _speeds(before)
	_check(parts.size() == 2 and parts[0].get("more") == true and not parts[1].has("more") \
		and parts[0]["units"] + parts[1]["units"] == _army(), "300 units: one cap over two messages")
	commands.paced.clear()

func _target_lines() -> void:
	await _look(Vector3(2200, 0, 2450), 2600.0)
	var group := _army().slice(0, 6) + _army().slice(220, 223)
	var line := [Vector3(1500, 0, 2300), Vector3(2600, 0, 2300)]
	# [order, key (0: button), Alt needed, command id on the wire]
	for run in [["jump", KEY_J, false, 38521], ["placebeacon", 0, false, 35170], ["manualfire", KEY_D, true, 105],
			["unloadunits", KEY_U, true, 81], ["settargetcircle", KEY_T, true, 34925], ["settarget", 0, true, 34923]]:
		await _selected(group)
		if run[1] == 0:
			controls.start_order(run[0])
		else:
			await _key(run[1])
		_check(controls.order == run[0], "targeting %s: %s" % [run[0], controls.order])
		var before := sent.size()
		var at: Vector2 = await _pull(line, LEFT, {"alt": run[2]})
		_check(sent.size() == before and view.formation.visible and view.formation.points.size() == 9,
			"%s: preview with one target per unit" % run[0])
		_button(at, LEFT, false, {"alt": run[2]})
		await _frames()
		await _answered_all(before)
		var list := _since(before)
		_check(list.size() == 9 and _reached(before, group) and list.all(func(m): return m["type"] == "cmd" \
			and m["cmd"] == run[3] and m["params"].size() == 3 and _on_line(m["params"], line, 12.0)) \
			and controls.order == "", "%s as formation: %s" % [run[0], list.slice(0, 2)])
	# Without Alt these orders are a click or a circle.
	await _selected(group)
	await _key(KEY_D)
	var before := sent.size()
	await _click(_screen_of(Vector3(3400, 0, 2100)), LEFT)  # free ground
	_check(sent.size() == before + 1 and _last()["cmd"] == 105 and _last()["units"] == group \
		and _last()["params"].size() == 3, "manual fire click on the ground: one command for all")
	await _selected(group)
	await _key(KEY_U)
	before = sent.size()
	await _sweep([line[0], line[0] + Vector3(200, 0, 0)], LEFT)
	await _answered_all(before)
	_check(sent.size() == before + 1 and _last()["cmd"] == 80 and _last()["params"].size() == 4,
		"unload without Alt stays an area command: %s" % [_since(before)])
	controls.cancel_mode()

func _guard_override() -> void:
	await _look(Vector3(2200, 0, 2450), 2600.0)
	var group := _army().slice(0, 6)
	var friend := 110
	await _selected(group)
	main.set_process(false)
	await _descs([[25, "guard", "icon_unit", group], [31109, "rawmove", "icon_map", group]])
	var at := _screen(friend)
	var away := at + Vector2(160, 0)
	_check(commands.context_type(view.pick(at)) == "guard", "the unit under the pointer would be guarded")
	var first := sent.size()
	# [mouse positions on the way out and back, setting, guard expected]
	for run in [[1, true, true], [8, true, false], [8, false, true]]:
		_setting("override_guard", run[1])
		var before := sent.size()
		_motion(at)
		_button(at, RIGHT, true)
		for k in range(1, run[0] + 1):
			_motion(at.lerp(away, float(k) / run[0]), 2)
		for k in range(run[0] - 1, -1, -1):
			_motion(at.lerp(away, float(k) / run[0]), 2)
		_button(at, RIGHT, false)
		await _frames()
		await _until(func(): return commands.outbox.is_empty(), "queue empty")
		var list := _since(before)
		var guarded: bool = list.size() == 1 and list[0].get("cmd") == 25 and list[0].get("params") == [friend]
		var formed: bool = list.size() == 6 and list.all(func(m): return m["type"] == "move")
		_check(guarded if run[2] else formed, "drag from a friend, %d steps, override %s: %s" % [run[0], run[1], list.slice(0, 2)])
	_setting("override_guard", true)
	var before := sent.size()
	await _sweep([state.units[friend]["pos"], state.units[friend]["pos"] + Vector3(700, 0, 0)], RIGHT)
	await _until(func(): return commands.outbox.is_empty(), "queue empty")
	_check(sent.size() == before + 6 and _since(before).all(func(m): return m["type"] == "move"),
		"released away from the friend: movement formation")
	before = sent.size()
	await _click(_screen(friend), RIGHT)
	_check(sent.size() == before + 1 and _last().get("cmd") == 25, "click on the friend: guard")
	main.set_process(true)
	# The mock does not offer guard and rejects it: every command is answered one way or the other.
	await _until(func(): return commands.outbox.is_empty() and sent.slice(first).filter(func(m):
		return accepted.has(m["id"])).size() + rejected.size() >= sent.size() - first, "guard commands answered")
	rejected.clear()

# The band is one quad (six vertices: 0 start edge, 2 end edge) per drawn terrain step along a straight
# line. Dashed (ZK): several separate dashes covering about two thirds of the length.
func _check_dashed(mesh: Mesh, what: String) -> void:
	var drawn: PackedVector3Array = RenderingServer.mesh_surface_get_arrays(mesh.get_rid(), 0)[Mesh.ARRAY_VERTEX]
	var flat := func(i: int): return Vector2(drawn[i].x, drawn[i].z)
	var gaps := 0
	var covered := 0.0
	for i in range(0, drawn.size(), 6):
		covered += flat.call(i).distance_to(flat.call(i + 2))
		if i > 0 and flat.call(i).distance_to(flat.call(i - 4)) > 0.01:
			gaps += 1
	var share: float = covered / maxf(flat.call(0).distance_to(flat.call(drawn.size() - 4)), 0.01)
	_check(gaps >= 10 and share > 0.5 and share < 0.8, "%s: %d gaps, %.2f drawn" % [what, gaps, share])

func _line_settings() -> void:
	await _look(Vector3(2200, 0, 2450), 2600.0)
	var group := _army().slice(0, 12)
	var line := [Vector3(1500, 0, 2300), Vector3(2600, 0, 2300)]
	await _selected(group)
	# The line shows from the start of the drag, below the formation length too.
	await _look(line[0], 500.0)
	var at: Vector2 = await _pull([line[0], line[0] + Vector3(15, 0, 0)], RIGHT)
	_check(view.formation.visible and view.formation.points.is_empty(), "short line is visible, no targets yet")
	controls.cancel_drag()
	_button(at, RIGHT, false)
	await _look(Vector3(2200, 0, 2450), 2600.0)
	for mode in ["lines", "dots", "both"]:
		_setting("draw_mode", mode)
		at = await _pull(line, RIGHT)
		_check(view.formation.band.visible == (mode != "dots") \
			and view.formation.points.size() == (0 if mode == "lines" else 12), "draw mode %s" % mode)
		if mode != "dots":
			_check_dashed(view.formation.ribbon, "dragged line is dashed (%s)" % mode)
		controls.cancel_drag()
		_button(at, RIGHT, false)
		await _frames()
	for ghost in view.formation.fading.duplicate():
		ghost.queue_free()
	view.formation.fading.clear()
	var before := sent.size()
	await _sweep(line, RIGHT)
	_check(not view.formation.visible and view.formation.fading.size() == 1, "released line fades out")
	if view.formation.fading.size() == 1:
		_check_dashed(view.formation.fading[0].mesh, "fading line is dashed")
	await _until(func(): return view.formation.fading.is_empty(), "faded line removed", 5.0)
	await _answered_all(before)
	_setting("spread", "never")
	_check(controls._movers("move", false).all(func(u): return u["def"] == ""), "spread never: no type groups")
	_setting("spread", "move")
	_check(controls._movers("move", false).all(func(u): return u["def"] != "") \
		and controls._movers("attack", false).all(func(u): return u["def"] == "" and not u.has("rank")),
		"spread move: types for movement orders only, no ranks for attack")
	_setting("spread", "all")
	_check(controls._movers("attack", false).all(func(u): return u["def"] != ""), "spread all: types for attack too")
	_setting("spread", "move")

func _minimap_line() -> void:
	await _look(Vector3(2200, 0, 2450), 2600.0)
	var group := _army().slice(0, 12)
	var widget: Node = main.host.widget("minimap")
	commands.paced.clear()
	# [order, button, key, Ctrl, speed messages: the cap, then its removal]
	for run in [["move", RIGHT, 0, false, 0], ["move", RIGHT, 0, true, 1], ["fight", LEFT, KEY_A, false, 1]]:
		await _selected(group)
		if run[2] != 0:
			await _key(run[2])
		var line := [Vector3(1500, 0, 1200), Vector3(5500, 0, 1200)]
		var mods := {"ctrl": run[3]}
		var mask: int = 1 << (int(run[1]) - 1)
		var before := sent.size()
		var goal: Vector3 = view.camera.focus_goal
		var at := _minimap_at(line[0])
		_motion(at)
		_button(at, run[1], true, mods)
		for k in range(1, 9):
			at = _minimap_at(line[0].lerp(line[1], k / 8.0))
			_motion(at, mask, mods)
		await _frames()
		_check(sent.size() == before and view.formation.visible and not widget.line.is_empty() \
			and widget.line["targets"].size() == 12, "minimap %s: line and targets shown while dragging" % run[0])
		await _shot("f5-minimap-" + run[0])
		_button(at, run[1], false, mods)
		await _frames()
		await _answered_all(before)
		var list := _since(before)
		var orders := list.filter(func(m): return m["type"] == run[0])
		_check(orders.size() == 12 and _reached_by(orders, group) and orders.all(func(m):
			return _on_line(m["target"], line, 60.0)) and _spread_of(sent.slice(before, before + 12)) > 200.0,
			"minimap %s as formation: %s" % [run[0], list.slice(0, 2)])
		_check(_speeds(before).size() == run[4] and controls.order == "" \
			and _flat([goal.x, 0, goal.z], view.camera.focus_goal) < 1.0, "minimap line: speed, mode ended, camera stays")
		await _frames()
		_check(widget.line.is_empty() and widget.drawing == 0, "minimap line gone after release")
	var before := sent.size()
	var at := _minimap_at(Vector3(1500, 0, 1200))
	_motion(at)
	_button(at, RIGHT, true)
	_motion(_minimap_at(Vector3(5500, 0, 1200)), 2)
	await _other(_minimap_at(Vector3(5500, 0, 1200)), LEFT)
	_button(_minimap_at(Vector3(5500, 0, 1200)), RIGHT, false)
	await _frames()
	_check(sent.size() == before and controls.drag.is_empty(), "minimap: the other button cancels the line")
	commands.paced.clear()

func _reached_by(list: Array, ids: Array) -> bool:
	var got := []
	for m in list:
		got.append_array(m["units"])
	got.sort()
	return got == ids

# Bauzeile mit 256 Plaetzen bei 5394 offenen Zielen: je Bild bezahlbar (ohne Raster ueber 1 s).
func _line_cost() -> void:
	var world: RefCounted = state.get_script().new()
	world.map_size = Vector2(8192, 8192)
	world.catalog.load_catalog({"units": {"solar": {"footprint": [80, 80]}, "big": {"footprint": [640, 640]}}})
	for i in 5394:
		world.orders[i] = [{"type": "build", "def": "solar", "facing": 0,
			"target": Vector3(3000 + i % 64 * 80, 0, 160 + i / 64 * 80)}]
	world.units[1] = {"defid": "big", "visibility": "own", "pos": Vector3(848, 0, 848)}  # 528..1168, ueber Zellgrenzen
	var placement: RefCounted = controls.placement.get_script().new(world)
	placement.spacing_path = SPACING_FILE + ".kosten"
	placement.start("solar")
	var times := []
	var spots := []
	for k in 3:
		var from := Time.get_ticks_msec()
		spots = placement.line(Vector3(160, 0, 160), Vector3(2320, 0, 2320), true)
		times.append(Time.get_ticks_msec() - from)
	_check(spots.size() == 256 and times.min() < 250, "Bauzeile: %d Plaetze in %s ms" % [spots.size(), times])
	var wrong := spots.filter(func(s):
		var d: Vector3 = (s["position"] - Vector3(848, 0, 848)).abs()
		return s["valid"] == (d.x < 360 and d.z < 360))
	_check(wrong.is_empty() and spots.any(func(s): return not s["valid"]),
		"Bauzeile: grosses Gebaeude belegt genau seine Flaeche, Beruehren frei %s" % [wrong.slice(0, 3)])
	placement.aim(Vector3(3000, 0, 160))
	_check(not placement.valid, "Zeiger auf einem geplanten Platz: belegt")
	placement.aim(Vector3(2900, 0, 160))  # naechster Rasterpunkt, frei neben 2960..3040
	_check(placement.valid, "Zeiger daneben (Kante an Kante): frei")

# Alle Wege ueber cmd erreichen auch die Einheiten hinter den 256 gespiegelten; die Fabrik steht zuletzt.
func _beyond_limit() -> void:
	await _look(Vector3(2200, 0, 2450), 2600.0)
	var movers := [CON] + _army()
	var all := movers + [PLANT]
	state.select(all)
	await _frames(30)
	_check(state.selected == all and state.catalog.covered.size() == 256 and state.catalog.covered.has(PLANT) \
		and state.catalog.command("autoassist").get("units") == [PLANT],
		"command_descs: 256 gespiegelt, je Typ mindestens eine Einheit")
	var spot := Vector3(2400, 0, 2300)
	var before := sent.size()
	_hold(KEY_SPACE, true)
	await _click(_screen_of(spot), RIGHT)
	_hold(KEY_SPACE, false)
	await _answered_all(before)
	_check(_reached(before, movers) and sent.slice(before).all(func(m): return m["cmd"] == 31109 and m["meta"]),
		"Leertaste+Rechtsklick: rawmove mit meta fuer alle %d Beweglichen, nicht die Fabrik" % movers.size())
	controls.start_order("attack")
	before = await _drag_world(Vector3(2000, 0, 2300), Vector3(2300, 0, 2300))
	await _answered_all(before)
	_check(_reached(before, _army()) and sent.slice(before).all(func(m): return m["cmd"] == 20),
		"Angriffskreis fuer alle %d mit Waffe" % ARMY)
	before = sent.size()
	commands.cmd(31109, [spot.x, spot.y, spot.z], true)
	await _answered_all(before)
	_check(_reached(before, movers), "cmd fuer alle Beweglichen")
	before = sent.size()
	commands.set_state("retreat", 1)
	await _answered_all(before)
	_check(_reached(before, movers), "set_state fuer alle Beweglichen")
	before = sent.size()
	commands.set_state("autoassist", 1)
	await _answered_all(before)
	_check(_reached(before, [PLANT]), "set_state nur fuer den Typ, der es anbietet: %s" % [_since(before)])
	before = sent.size()
	_hold(KEY_SPACE, true)
	await _sweep([Vector3(1100, 0, 2150), Vector3(3300, 0, 2150)], RIGHT)
	_hold(KEY_SPACE, false)
	await _answered_all(before)
	_check(_reached(before, movers) and sent.slice(before).all(func(m): return m["type"] == "cmd" and m["meta"]),
		"Formationslinie mit Leertaste: jede der %d Einheiten vorn" % movers.size())

# Die Befehle seit from nennen jede Einheit aus ids genau einmal und keine andere.
func _reached(from: int, ids: Array) -> bool:
	var got := []
	for m in sent.slice(from):
		got.append_array(m["units"])
	got.sort()
	var want := ids.duplicate()
	want.sort()
	return got == want

# Faellt waehrend des Ziehens eine Einheit weg, bekommen die uebrigen ihre Ziele; neue Verbindung verwirft.
func _loss() -> void:
	await _look(Vector3(2200, 0, 2450), 2600.0)
	var group := _army().slice(100, 160)
	state.select(group)
	await _frames()
	var before := sent.size()
	var at: Vector2 = await _pull([Vector3(1400, 0, 2350), Vector3(2600, 0, 2350)], RIGHT)
	main.set_process(false)
	state.handle({"protocol_version": WorldState.PROTOCOL_VERSION, "msg": "unit_removed", "id": group[0], "reason": "destroyed"})
	_button(at, RIGHT, false)
	main.set_process(true)
	await _frames()
	await _until(func(): return commands.outbox.is_empty(), "Warteschlange leer")
	var list := sent.slice(before)
	_check(list.size() == 59 and list.all(func(m): return m["units"][0] != group[0]) and _spread_of(list) > 12.0,
		"Verlust beim Ziehen: %d Befehle fuer die uebrigen" % list.size())
	state.select(_army().slice(200, 300))
	await _frames()
	await _sweep([Vector3(1400, 0, 2200), Vector3(2600, 0, 2200)], RIGHT)
	main.set_process(false)
	main._on_disconnected()
	_check(commands.outbox.is_empty() and state.orders.is_empty() and controls.drag.is_empty(),
		"Verbindungsende verwirft wartende Befehle")
