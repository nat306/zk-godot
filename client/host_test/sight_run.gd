extends SceneTree
# Sichtraster (state/sight.gd, tests/test_sight.py), Erwartungen aus protocol/PROTOCOL.md (snapshot.sight).
# Ohne Argument: Pruefungen am Zustandsmodell und an api.map, ohne Bridge.
# --live=<n> --port=<p>: startet main.tscn und protokolliert je sight_changed eine Zeile SIGHTLOG (Bild als Base64),
#   endet nach n Trennungen; die Erwartung prueft der Aufrufer.
# --render (mit Grafik): liest die globalen Shader-Parameter ueber einen eigenen Shader zurueck.

const WorldState := preload("res://state/world_state.gd")
const Host := preload("res://widgets/host/host.gd")
const Stub := preload("res://host_test/stub_controls.gd")
const ALPHABET := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
# 3 x 2 Zellen, je Zeichen 8 * westlich + oestlich. Zeile 0: Sicht, Radar | Stoersender; Zeile 1: alle drei, - | Radar.
const FULL := [[1, 2, 4], [7, 0, 2]]

var checks := 0
var failed := false
var finished := false
var changes := 0

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--live="):
			_live.call_deferred(int(a.substr(7)))
			return
	if "--render" in args:
		_render.call_deferred()
	else:
		_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	print("SIGHT %s: %s" % ["ok" if ok else "FAIL", text])
	failed = failed or not ok

func _done() -> void:
	_check(finished, "alle Teile durchgelaufen")
	if not failed:
		print("SIGHT OK: %d Pruefungen" % checks)
	quit(1 if failed else 0)

func _run() -> void:
	_decoding()
	_blending()
	_invalid()
	_games()
	_alliance()
	await _api()
	finished = true
	_done()

# ---- Nachrichten wie von der Leitung (JSON: Zahlen sind float)

func _send(state: WorldState, kind: String, fields: Dictionary) -> void:
	var msg := fields.merged({"protocol_version": 3, "msg": kind})
	state.handle(JSON.parse_string(JSON.stringify(msg)))

func _hello(over := {}) -> Dictionary:
	return {"engine": "e", "game": "g", "map": "m", "map_size": [192, 128], "my_team": 0, "my_ally_team": 0,
		"spectator": false, "teams": [{"id": 0, "ally_team": 0, "color": [0, 0, 1], "name": "a", "ai": false},
			{"id": 1, "ally_team": 1, "color": [1, 0, 0], "name": "b", "ai": true}],
		"sight_grid": {"cell": 64, "size": [3, 2]}}.merged(over, true)

func _text(cells: Array) -> String:
	var out := ""
	for i in range(0, cells.size(), 2):
		out += ALPHABET[8 * cells[i] + (cells[i + 1] if i + 1 < cells.size() else 0)]
	return out

func _full(grid: Array, indexes := []) -> Dictionary:
	var rows := []
	for i in grid.size():
		if indexes.is_empty() or i in indexes:
			rows.append([i, _text(grid[i])])
	return {"rows": rows, "full": indexes.is_empty()}

func _snap(state: WorldState, frame: int, sight = null) -> void:
	var fields := {"frame": frame, "units": []}
	if sight != null:
		fields["sight"] = sight
	_send(state, "snapshot", fields)

# Neue Verbindung wie die Bridge: hello, game, volles Raster.
func _connect(state: WorldState, frame: int, grid := FULL, hello := {}, phase := "running") -> void:
	_send(state, "hello", _hello(hello))
	_send(state, "game", {"frame": frame, "phase": phase, "paused": false, "speed": 1.0})
	_snap(state, frame, _full(grid))

# Zellwerte [r, g, b, a] als 0/1, zeilenweise.
func _pixels(image: Image) -> Array:
	var out := []
	for y in image.get_height():
		var row := []
		for x in image.get_width():
			var c := image.get_pixel(x, y)
			row.append([c.r8, c.g8, c.b8, c.a8].map(func(v): return v / 255 if v in [0, 255] else v))
		out.append(row)
	return out

func _explored(state: WorldState) -> Array:
	return _pixels(state.sight.image).map(func(row): return row.map(func(p): return p[3]))

# ---- Pruefungen

func _decoding() -> void:
	_check(_text([1, 2, 4]) + _text([7, 0, 2]) == "Kg4Q", "Testkodierung: Handrechnung K g 4 Q")
	var state := WorldState.new()
	state.sight.sight_changed.connect(func(): changes += 1)
	changes = 0
	_send(state, "hello", _hello())
	var s = state.sight
	_check(not s.known and s.size == Vector2i(3, 2) and s.cell == 64 and s.area() == Vector2(192, 128),
		"hello: Raster 3 x 2, Zelle 64, Abdeckung unbekannt")
	_snap(state, 10, {"rows": [[0, "Kg"]], "full": false})
	_check(not s.known and changes == 0 and _explored(state) == [[0, 0, 0], [0, 0, 0]], "Differenz vor dem vollen Raster")
	_snap(state, 11, {"rows": [[0, "Kg"], [1, "4Q"]], "full": true})
	_check(s.known and changes == 1, "volles Raster bekannt, ein Signal")
	_check(s.image.get_format() == Image.FORMAT_RGBA8 and s.image.get_size() == Vector2i(3, 2), "RGBA8 in Rastergroesse")
	_check(_pixels(s.image) == [[[1, 0, 0, 1], [0, 1, 0, 0], [0, 0, 1, 0]], [[1, 1, 1, 1], [0, 0, 0, 0], [0, 1, 0, 0]]],
		"Kanaele Sicht, Radar, Stoersender, erkundet: %s" % [_pixels(s.image)])
	_check(s.texture.get_size() == Vector2(3, 2) and s.prev_texture.get_size() == Vector2(3, 2), "Texturen in Rastergroesse")
	# Nur Zeile 1: Sicht wandert von Zelle 0 nach Zelle 2.
	_snap(state, 12, {"rows": [[1, _text([0, 0, 1])]], "full": false})
	_check(_pixels(s.image) == [[[1, 0, 0, 1], [0, 1, 0, 0], [0, 0, 1, 0]], [[0, 0, 0, 1], [0, 0, 0, 0], [1, 0, 0, 1]]],
		"Differenz: Zeile 0 gilt weiter, erkundet bleibt: %s" % [_pixels(s.image)])
	_snap(state, 13)
	_check(changes == 2 and s.known, "Snapshot ohne sight aendert nichts")
	# Grenzen: gerade Spaltenzahl und groesstes Raster.
	var cells := []
	cells.resize(128)
	cells.fill(7)
	var grid := []
	grid.resize(128)
	grid.fill(cells)
	_connect(state, 20, grid, {"sight_grid": {"cell": 64, "size": [128, 128]}})
	var white: bool = s.image.get_data().count(255) == 128 * 128 * 4
	_check(s.known and s.size == Vector2i(128, 128) and white, "128 x 128 voll belegt")
	_time(state, grid)
	var map := []
	var line := []
	line.resize(96)
	line.fill(3)
	map.resize(64)
	map.fill(line)
	_connect(state, 100, map, {"sight_grid": {"cell": 64, "size": [96, 64]}})
	_time(state, map)
	_connect(state, 200, [[1]], {"sight_grid": {"cell": 96, "size": [1, 1]}})
	_check(s.known and _pixels(s.image) == [[[1, 0, 0, 1]]] and s.area() == Vector2(96, 96), "1 x 1, Zelle 96")

# Rechenzeit einer Meldung mit allen Zeilen (ohne JSON).
func _time(state: WorldState, grid: Array) -> void:
	var message := _full(grid)
	message["full"] = false
	var start := Time.get_ticks_usec()
	for i in 50:
		state.sight.apply(message, 100)
	print("SIGHT Zeit: alle Zeilen %d x %d: %.2f ms je Meldung" %
		[grid[0].size(), grid.size(), (Time.get_ticks_usec() - start) / 50000.0])

func _blending() -> void:
	var state := WorldState.new()
	var s = state.sight
	_connect(state, 10)
	_check(s.blend == 1.0 and s.prev_image.get_data() == s.image.get_data(), "erstes Raster ohne Ueberblendung")
	var before: PackedByteArray = s.image.get_data()
	_snap(state, 11, _full([[0, 0, 0], [7, 0, 2]], [0]))
	_check(s.blend == 0.0 and s.prev_image.get_data() == before and s.image.get_data() != before,
		"Aenderung: vorher = alter Stand, Wert 0")
	state.tick(0.125)
	_check(is_equal_approx(s.blend, 0.5), "nach 0,125 s halb: %s" % s.blend)
	_snap(state, 12)
	_check(is_equal_approx(s.blend, 0.5) and s.prev_image.get_data() == before, "ohne sight laeuft die Blende weiter")
	state.tick(1.0)
	_check(s.blend == 1.0, "Wert endet bei 1")
	var middle: PackedByteArray = s.image.get_data()
	_snap(state, 13, _full([[1, 1, 1], [7, 0, 2]], [0]))
	_check(s.blend == 0.0 and s.prev_image.get_data() == middle, "naechste Aenderung beginnt neu")

func _invalid() -> void:
	var state := WorldState.new()
	var s = state.sight
	_connect(state, 10)
	state.tick(1.0)
	changes = 0
	s.sight_changed.connect(func(): changes += 1)
	var data: PackedByteArray = s.image.get_data()
	var good := [0, "AA"]  # gueltig und aendert Zeile 0: eine Ablehnung muss die ganze Meldung treffen
	var cases := {
		"kein Objekt": [], "full fehlt": {"rows": [good]}, "full Zahl": {"rows": [good], "full": 0},
		"rows fehlt": {"full": false}, "rows leer": {"rows": [], "full": false},
		"voll mit fehlender Zeile": {"rows": [good], "full": true},
		"Zeile zu gross": {"rows": [good, [2, "AA"]], "full": false},
		"Zeile negativ": {"rows": [[-1, "AA"]], "full": false},
		"Zeile gebrochen": {"rows": [good, [0.5, "AA"]], "full": false},
		"Zeile Text": {"rows": [good, ["1", "AA"]], "full": false},
		"Zeile doppelt": {"rows": [good, good], "full": false},
		"absteigend": {"rows": [[1, "AA"], good], "full": false},
		"Text zu kurz": {"rows": [good, [1, "A"]], "full": false},
		"Text zu lang": {"rows": [good, [1, "AAA"]], "full": false},
		"fremdes Zeichen": {"rows": [good, [1, "A="]], "full": false},
		"Text Zahl": {"rows": [good, [1, 11]], "full": false},
		"Eintrag zu kurz": {"rows": [good, [1]], "full": false},
		"voll, zweite Zeile ungueltig": {"rows": [good, [1, "A-"]], "full": true},
	}
	for name in cases:
		_snap(state, 11, cases[name])
		_check(s.known and changes == 0 and s.blend == 1.0 and s.image.get_data() == data, "verworfen: " + name)
	for grid in [null, [], {"cell": 64}, {"cell": 0, "size": [3, 2]}, {"cell": "64", "size": [3, 2]},
			{"cell": 64, "size": [0, 2]}, {"cell": 64, "size": [129, 2]}, {"cell": 64, "size": [3, 129]},
			{"cell": 64, "size": [2.5, 2]}, {"cell": 64, "size": [3]}]:
		_connect(state, 20)
		_send(state, "hello", _hello({"sight_grid": grid}))
		_snap(state, 21, _full(FULL))
		_check(not s.known and s.size == Vector2i.ZERO and s.image == null, "kein Raster bei %s" % [grid])
	_connect(state, 30, [[0, 0, 0], [0, 0, 0]])
	_check(_explored(state) == [[0, 0, 0], [0, 0, 0]], "ohne Raster ist erkundet vergessen")

# Zelle (0,0) und (0,1) erkunden, dann neue Verbindung mit leerem Raster: was bleibt?
func _after(first: Dictionary, second: Dictionary, frame := 200, phases := ["running", "running"]) -> Array:
	var state := WorldState.new()
	_connect(state, 100, FULL, first, phases[0])
	state.clear()
	_connect(state, frame, [[0, 0, 0], [0, 0, 0]], second, phases[1])
	return _explored(state)

func _games() -> void:
	var seen := [[1, 0, 0], [1, 0, 0]]
	var none := [[0, 0, 0], [0, 0, 0]]
	var state := WorldState.new()
	var s = state.sight
	_connect(state, 100)
	changes = 0
	s.sight_changed.connect(func(): changes += 1)
	state.clear()
	_check(not s.known and changes == 1 and s.blend == 1.0, "Trennung: unbekannt, ein Signal")
	var blank := [[[0, 0, 0, 1], [0, 0, 0, 0], [0, 0, 0, 0]], [[0, 0, 0, 1], [0, 0, 0, 0], [0, 0, 0, 0]]]
	_check(_pixels(s.image) == blank and _pixels(s.prev_image) == blank, "Trennung: nur erkundet bleibt")
	state.clear()
	_check(changes == 1, "zweite Trennung ohne Signal")
	_send(state, "hello", _hello())
	_snap(state, 150, {"rows": [[0, _text([1, 1, 1])]], "full": false})
	_check(not s.known and _pixels(s.image) == blank, "neue Verbindung: Differenz vor full verworfen")
	_snap(state, 150, _full([[0, 1, 0], [0, 0, 0]]))
	_check(_pixels(s.image) == [[[0, 0, 0, 1], [1, 0, 0, 1], [0, 0, 0, 0]], [[0, 0, 0, 1], [0, 0, 0, 0], [0, 0, 0, 0]]],
		"Reconnect mit full ersetzt die Abdeckung, erkundet bleibt: %s" % [_pixels(s.image)])
	_check(s.blend == 1.0 and s.prev_image.get_data() == s.image.get_data(), "Reconnect ohne Ueberblendung")
	# hello ohne vorherige Trennung
	_send(state, "hello", _hello())
	_check(not s.known and _explored(state) == [[1, 1, 0], [1, 0, 0]], "erneutes hello: unbekannt, erkundet bleibt")

	_check(_after({}, {}) == seen, "gleiches Spiel behaelt erkundet")
	_check(_after({}, {}, 100) == seen, "gleicher Frame (Pause) behaelt erkundet")
	_check(_after({}, {}, 99) == none, "Frame laeuft zurueck: neues Spiel")
	var renamed := {"spectator": true, "my_team": -1, "teams": [
		{"id": 0, "ally_team": 0, "color": [0, 1, 0], "name": "x", "ai": false},
		{"id": 1, "ally_team": 1, "color": [1, 0, 0], "name": "y", "ai": true}]}
	_check(_after({}, renamed) == seen, "Name, Farbe, Zuschauer: dasselbe Spiel")
	var others := {
		"map": {"map": "n"}, "game": {"game": "h"}, "engine": {"engine": "f"}, "map_size": {"map_size": [190, 128]},
		"Allianz": {"my_ally_team": 1}, "Teams": {"teams": []},
		"Zellgroesse": {"sight_grid": {"cell": 96, "size": [3, 2]}},
	}
	for name in others:
		_check(_after({}, others[name]) == none, "anderes Spiel (%s) verwirft erkundet" % name)
	_check(_after({}, {}, 200, ["running", "over"]) == seen, "Spielende beim Reconnect: dasselbe Spiel")
	_check(_after({}, {}, 200, ["over", "over"]) == seen, "Reconnect nach Spielende ins beendete Spiel")
	_check(_after({}, {}, 200, ["over", "running"]) == none, "laufendes Spiel nach Spielende: neues Spiel")
	_check(_after({}, {}, 200, ["over", "pregame"]) == none, "Vorbereitung nach Spielende: neues Spiel")
	# Der Frame zaehlt bis zum letzten Snapshot, nicht nur bis zur letzten Sichtaenderung.
	var late := WorldState.new()
	_connect(late, 100)
	_snap(late, 500)
	late.clear()
	_connect(late, 300, [[0, 0, 0], [0, 0, 0]])
	_check(_explored(late) == none, "Frame unter dem letzten Snapshot: neues Spiel")
	# Das neue Spiel sammelt wieder normal.
	late.clear()
	_connect(late, 300, FULL)
	late.clear()
	_connect(late, 301, [[0, 0, 0], [0, 0, 0]])
	_check(_explored(late) == seen, "danach gilt erkundet wieder ueber Verbindungen")

func _alliance() -> void:
	var state := WorldState.new()
	var s = state.sight
	var watch := {"spectator": true, "my_team": -1}
	_connect(state, 100, FULL, watch)
	_snap(state, 101, _full([[0, 1, 0], [7, 0, 2]], [0]))
	changes = 0
	s.sight_changed.connect(func(): changes += 1)
	_snap(state, 102, _full([[0, 0, 0], [0, 0, 1]]))
	var other := [[[0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0]], [[0, 0, 0, 0], [0, 0, 0, 0], [1, 0, 0, 1]]]
	_check(_pixels(s.image) == other and changes == 1, "zweites full: nur die neue Allianz: %s" % [_pixels(s.image)])
	_check(s.blend == 1.0 and s.prev_image.get_data() == s.image.get_data(), "Wechsel blendet nicht vom alten Stand")
	_snap(state, 103, _full([[0, 0, 0], [1, 0, 0]], [1]))
	_check(_explored(state) == [[0, 0, 0], [1, 0, 1]] and s.blend == 0.0, "danach sammelt und blendet die neue Allianz")
	# hello nennt beim naechsten Mal wieder die erste Allianz: nichts von der zweiten behalten.
	state.clear()
	_connect(state, 200, [[0, 1, 0], [0, 0, 0]], watch)
	_check(_explored(state) == [[0, 1, 0], [0, 0, 0]], "Verbindung nach Wechsel verwirft erkundet: %s" % [_explored(state)])
	state.clear()
	_connect(state, 300, [[0, 0, 0], [0, 0, 0]], watch)
	_check(_explored(state) == [[0, 1, 0], [0, 0, 0]], "die uebernaechste behaelt wieder")
	# Zweimal gewechselt.
	_snap(state, 301, _full(FULL))
	_snap(state, 302, _full([[0, 0, 1], [0, 0, 0]]))
	_check(_explored(state) == [[0, 0, 1], [0, 0, 0]], "jeder Wechsel beginnt neu")

func _api() -> void:
	var state := WorldState.new()
	var controls := Stub.new()
	var view := Node3D.new()
	for node in [controls, view]:
		root.add_child(node)
	var host := Host.new()
	host.settings.path = "user://sight_widgets.cfg"
	host.keys.path = "user://sight_keys.cfg"
	root.add_child(host)
	host.setup({"state": state, "controls": controls, "view": view})
	host.load_all("res://host_test/widgets")
	host.stop("economy")
	_check(host.start("orders"), "Widget mit Recht zustand ohne bilder startet")
	var api = host.widget("orders").api
	_check(api.map != null and api.map.sight_texture() == null and api.map.sight_area() == Vector2.ZERO,
		"vor dem Raster: sight_texture null")
	var seen := [0]
	api.map.sight_changed.connect(func(): seen[0] += 1)
	_connect(state, 10)
	var texture: Texture2D = api.map.sight_texture()
	_check(seen[0] == 1 and texture == state.sight.texture and texture.get_size() == Vector2(3, 2)
		and api.map.sight_area() == Vector2(192, 128), "Signal, Textur und Flaeche ueber api.map")
	_snap(state, 11, _full([[0, 0, 0], [7, 0, 2]], [0]))
	_check(seen[0] == 2 and api.map.sight_texture() == texture, "dieselbe Textur nach einer Aenderung")
	state.clear()
	_check(seen[0] == 3 and api.map.sight_texture() == null, "Trennung: Signal und null")
	_check(state.sight.sight_changed.get_connections().size() == 1, "eine Verbindung je Widget")
	host.stop("orders")
	_check(state.sight.sight_changed.get_connections().is_empty(), "stop loest die Weiterleitung")
	_check(host.start("economy_alt") and host.widget("economy_alt").api.map == null, "ohne Recht zustand kein api.map")
	host.stop("economy_alt")
	for node in [host, controls, view]:
		node.queue_free()
	await process_frame

# ---- Echter Einstieg: main.tscn gegen die Bridge des Aufrufers

func _live(disconnects: int) -> void:
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	var left := [disconnects]
	main.state.sight.sight_changed.connect(func():
		var sight = main.state.sight  # nicht von aussen fangen: das Signal hielte sein Objekt selbst am Leben
		print("SIGHTLOG ", JSON.stringify({"known": sight.known, "size": [sight.size.x, sight.size.y],
			"blend": sight.blend, "rgba": Marshalls.raw_to_base64(sight.image.get_data()),
			"prev": Marshalls.raw_to_base64(sight.prev_image.get_data())}))
		if not sight.known:
			left[0] -= 1)
	var end := Time.get_ticks_msec() + 90000
	while left[0] > 0 and Time.get_ticks_msec() < end:
		await process_frame
	_check(left[0] == 0, "alle Verbindungen gesehen")
	main.queue_free()
	await process_frame
	finished = true
	_done()

# ---- Shader-Parameter mit Grafik

const PROBE := """shader_type canvas_item;
render_mode unshaded;
global uniform sampler2D zkg_sight : filter_nearest;
global uniform sampler2D zkg_sight_prev : filter_nearest;
global uniform float zkg_sight_blend;
global uniform float zkg_sight_cell;
global uniform bool zkg_sight_on;
void fragment() {
	int column = int(UV.x * 5.0);
	vec2 at = vec2(0.5 / 3.0, 0.75);  // Zelle Spalte 0, Zeile 1
	vec4 now = texture(zkg_sight, at);
	vec4 old = texture(zkg_sight_prev, at);
	vec3 out_color = now.rgb;
	if (column == 1) out_color = old.rgb;
	if (column == 2) out_color = vec3(now.a, old.a, 0.0);
	if (column == 3) out_color = vec3(zkg_sight_blend, zkg_sight_cell / 255.0, zkg_sight_on ? 1.0 : 0.0);
	if (column == 4) out_color = texture(zkg_sight, vec2(2.5 / 3.0, 0.25)).rgb;
	COLOR = vec4(out_color, 1.0);
}
"""

var _viewport: SubViewport

func _probe() -> Array:
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := _viewport.get_texture().get_image()
	var out := []
	for column in 5:
		var c := image.get_pixel(column * 10 + 5, 5)
		out.append([c.r8, c.g8, c.b8])
	return out

func _near(a: Array, b: Array) -> bool:
	return range(a.size()).all(func(i): return range(3).all(func(k): return absi(a[i][k] - b[i][k]) <= 2))

func _render() -> void:
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(50, 10)
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var rect := ColorRect.new()
	rect.size = Vector2(50, 10)
	var material := ShaderMaterial.new()
	material.shader = Shader.new()
	material.shader.code = PROBE
	rect.material = material
	_viewport.add_child(rect)
	root.add_child(_viewport)
	var state := WorldState.new()
	_connect(state, 10)  # Zelle (0,1) = 7, Zelle (2,0) = 4
	var got: Array = await _probe()
	var want := [[255, 255, 255], [255, 255, 255], [255, 255, 0], [255, 64, 255], [0, 0, 255]]
	_check(_near(got, want), "volles Raster im Shader: %s" % [got])
	_snap(state, 11, _full([[1, 2, 4], [2, 0, 2]], [1]))  # Zelle (0,1) nur noch Radar
	state.tick(0.125)
	got = await _probe()
	want = [[0, 255, 0], [255, 255, 255], [255, 255, 0], [128, 64, 255], [0, 0, 255]]
	_check(_near(got, want), "Aenderung, halbe Blende: %s" % [got])
	state.sight.enabled = false
	got = await _probe()
	_check(_near([got[3]], [[128, 64, 0]]), "enabled aus: zkg_sight_on false: %s" % [got[3]])
	state.sight.enabled = true
	state.clear()
	got = await _probe()
	want = [[0, 0, 0], [0, 0, 0], [255, 255, 0], [255, 64, 0], [0, 0, 0]]
	_check(_near(got, want), "Trennung: Nebel aus, nur erkundet: %s" % [got])
	_connect(state, 20, FULL, {"map": "n", "sight_grid": {"cell": 96, "size": [3, 2]}})
	got = await _probe()
	_check(_near([got[3]], [[255, 96, 255]]) and _near([got[0]], [[255, 255, 255]]),
		"neues Raster mit Zelle 96: %s" % [got])
	state = null
	got = await _probe()
	_check(got[3][2] == 0, "Zustand freigegeben: Nebel aus: %s" % [got[3]])
	_viewport.queue_free()
	await process_frame
	finished = true
	_done()
