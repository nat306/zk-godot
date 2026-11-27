extends "res://play_test.gd"
# --formation-test: Befehlslinien und Bauzeile gegen die Mock-Szene army (tests/test_client.py): Rechnung
# (input/formation.gd), Sendetakt (state/commands.gd) und echte Mausereignisse. Exit 0 nur, wenn alles gilt.

const Formation := preload("res://input/formation.gd")
const Commands := preload("res://state/commands.gd")
const ARMY := 300  # Einheiten 2000..2299: 220 Bandits, 80 Outlaws; dazu der Bauer CON
const RIGHT := MOUSE_BUTTON_RIGHT
const LEFT := MOUSE_BUTTON_LEFT

var times := []  # Sendezeitpunkt (ms) je Eintrag in sent

func _run() -> void:
	var inner: Callable = commands.send
	commands.send = func(m):
		if m["msg"] == "command":
			times.append(Time.get_ticks_msec())
		return inner.call(m)
	await _until(func(): return state.phase == "running" and state.units.size() == ARMY + 1 \
		and not state.catalog.units.is_empty(), "Szene army da", 90.0)
	if failed:
		return
	await _frames(10)
	_math()
	_pacing()
	await _large_group()
	await _orders()
	await _clicks_and_cancel()
	await _single()
	await _build_row()
	await _loss()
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

# ---- Bedienung

# Mit gedrueckter Taste entlang der Weltpunkte ziehen, ohne loszulassen.
func _pull(points: Array, index: int, mods := {}) -> Vector2:
	var mask := 1 << (index - 1)
	var at := _screen_of(points[0])
	_motion(at)
	_button(at, index, true, mods)
	for i in range(1, points.size()):
		for k in range(1, 9):
			at = _screen_of(points[i - 1].lerp(points[i], k / 8.0))
			_motion(at, mask)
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
	await _key(KEY_ESCAPE)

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
	_button(at, RIGHT, false)
	await _frames()
	await _answered_all(before)
	var list := sent.slice(before)
	_check(list.size() == shown and shown >= 8 and list.all(func(m): return m["units"] == [CON]) \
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
	var at: Vector2 = await _pull([from, to], LEFT)
	_check(sent.size() == before and view.ghost.row.size() == 6, "Vorschau Bauzeile: %d Plaetze" % view.ghost.row.size())
	await _shot("f4-bauzeile")
	_button(at, LEFT, false)
	await _frames()
	await _answered_all(before)
	var list := sent.slice(before)
	var places := _targets(list)
	var even := range(1, places.size()).all(func(i): return absf(places[i].x - places[i - 1].x - 144.0) <= 16.0)
	_check(list.size() == 6 and even and list.all(func(m): return m["type"] == "build" and m["units"] == [CON] \
		and fmod(m["target"][0], 16.0) == 0.0 and fmod(m["target"][2], 16.0) == 0.0),
		"Bauzeile: 6 Auftraege im Abstand 144, im Raster: %s" % [places])
	_check(not list[0].has("queue") and list.slice(1).all(func(m): return m.get("queue") == true) \
		and not controls.placement.active() and view.ghost.row.is_empty(), "erster ersetzt, Rest angehaengt, Modus beendet")
	# Noch einmal dieselbe Reihe: alles belegt, nichts wird gesendet; weiter unten mit Shift.
	state.select([CON])
	controls.start_build("energysolar")
	before = sent.size()
	await _sweep([from, to], LEFT)
	_check(sent.size() == before and controls.placement.active(), "belegte Plaetze werden ausgelassen")
	await _sweep([Vector3(2000, 0, 1900), Vector3(2300, 0, 1900)], LEFT, {"shift": true})
	await _answered_all(before)
	_check(sent.size() == before + 3 and sent.slice(before).all(func(m): return m.get("queue") == true) \
		and controls.placement.active(), "Shift-Bauzeile haengt an und bleibt aktiv")
	before = sent.size()
	at = await _pull([Vector3(2000, 0, 2050), Vector3(2400, 0, 2050)], LEFT)
	await _other(at, RIGHT)
	_button(at, LEFT, false)
	await _frames()
	_check(sent.size() == before and controls.placement.active() and view.ghost.row.is_empty(), "Rechtsklick bricht nur die Reihe ab")
	await _click(at, RIGHT)
	_check(not controls.placement.active() and sent.size() == before, "zweiter Rechtsklick beendet das Bauen")

# Faellt waehrend des Ziehens eine Einheit weg, bekommen die uebrigen ihre Ziele; neue Verbindung verwirft.
func _loss() -> void:
	await _look(Vector3(2200, 0, 2450), 2600.0)
	var group := _army().slice(100, 160)
	state.select(group)
	await _frames()
	var before := sent.size()
	var at: Vector2 = await _pull([Vector3(1400, 0, 2350), Vector3(2600, 0, 2350)], RIGHT)
	main.set_process(false)
	state.handle({"protocol_version": 3, "msg": "unit_removed", "id": group[0], "reason": "destroyed"})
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
