extends SceneTree
# Minimap-Widget mit echtem Zustand, Weltbild, Eingabe und Befehlen, ohne Bridge (tests/test_minimap.py):
# godot --headless --path client --script res://host_test/minimap_run.gd -- <Pfad zu assets-extern>
# Mit "--render" (braucht Grafik, ohne --headless) statt dessen die Pixel des Nebels.
# Maus-Ereignisse gehen durch das Fenster, gesendete Befehle werden aufgefangen.

const Host := preload("res://widgets/host/host.gd")
const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const Commands := preload("res://state/commands.gd")
const Controls := preload("res://input/controls.gd")
const ExternalAssets := preload("res://view/external_assets.gd")
const Team := preload("res://widgets/shared/team.gd")
const SIZE := Vector2(6144, 4096)
const ALPHABET := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
# Raster 96 x 64 Zellen zu 64 Elmos in sechs Streifen von Nord nach Sued; je Zelle 1 Sicht, 2 Radar,
# 4 eigener Stoersender. BEFORE ist das volle Raster davor (macht "erkundet"), NOW der gezeigte Stand.
const CELL := 64
const GRID := Vector2i(96, 64)
const BEFORE := [1, 1, 0, 0, 1, 1]
const NOW := [1, 0, 0, 2, 2, 5]

var checks := 0
var failed := false
var finished := false  # ein Skriptfehler bricht ab, ohne dass eine Pruefung scheitert
var sent: Array = []
var world: WorldState
var view: WorldView
var controls: Controls
var widget: Node

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	print("MINIMAP %s: %s" % ["ok" if ok else "FAIL", text])
	failed = failed or not ok

func _frames(count := 3) -> void:
	for i in count:
		await process_frame

func _run() -> void:
	for name in ["keys.cfg", "widgets.cfg"]:
		DirAccess.remove_absolute("user://" + name)
	if "--render" in OS.get_cmdline_user_args():
		await _render()
	else:
		await _test()
	_check(finished, "alle Teile durchgelaufen")
	if not failed:
		print("MINIMAP OK: %d Pruefungen" % checks)
	quit(1 if failed else 0)

# Fensterpunkt eines Kartenpunkts.
func _screen(at: Vector2) -> Vector2:
	return widget.map.get_global_transform_with_canvas() * widget.to_map(at)

func _button(at: Vector2, button: int, down: bool, shift := false) -> void:
	var e := InputEventMouseButton.new()
	e.position = at
	e.global_position = at
	e.button_index = button
	e.button_mask = (1 << (button - 1)) if down else 0
	e.shift_pressed = shift
	e.pressed = down
	root.push_input(e, true)

func _click(at: Vector2, button := MOUSE_BUTTON_LEFT, shift := false) -> void:
	_button(at, button, true, shift)
	_button(at, button, false, shift)

func _move(at: Vector2, mask: int) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.global_position = at
	e.button_mask = mask
	root.push_input(e, true)

func _camera() -> Vector2:
	return Vector2(view.camera.focus_goal.x, view.camera.focus_goal.z)

# Ein Bildschirmpunkt der Minimap sind 6144 / 223 = 27,6 Elmos.
func _near(a: Vector2, b: Vector2, off := 30.0) -> bool:
	return a.distance_to(b) <= off

func _target(command: Dictionary) -> Vector2:
	return Vector2(command["target"][0], command["target"][2])

func _unit(id: int, defid: String, at: Vector2, visibility: String, extra := {}) -> void:
	var unit := {"id": id, "defid": defid, "team": 1 if visibility in ["enemy", "radar"] else 0,
		"pos": Vector3(at.x, 0, at.y), "dir": 0.0, "visibility": visibility}
	unit.merge(extra)
	world.apply_unit(unit)

# Gefecht mit Host und Widget, noch ohne Karte.
func _setup() -> Node:
	world = WorldState.new()
	view = WorldView.new()
	controls = Controls.new()
	var commands := Commands.new(world)
	commands.send = func(msg):
		if msg["msg"] == "command":  # die Auswahlspiegelung (select) laeuft ueber denselben Weg
			sent.append(msg)
		return true
	var host := Host.new()
	var hud := CanvasLayer.new()
	controls.keys = host.keys
	for node in [view, controls, host, hud]:
		root.add_child(node)
	view.setup(world)
	controls.setup(world, view, commands)
	host.setup({"state": world, "controls": controls, "commands": commands, "hud": hud, "view": view, "pictures": null})
	host.load_all()
	_check(host.errors.is_empty() and host.widget("minimap") != null, "Widget geladen: %s" % [host.errors])
	widget = host.widget("minimap")
	for node in [hud, controls, view]:
		host.tree_exited.connect(node.queue_free)
	return host

func _test() -> void:
	var host := _setup()
	if widget == null:
		return
	await _frames()
	_check(not widget.panel.visible, "ohne Spiel keine Karte")
	world.set_map(SIZE, "Pruefkarte")
	world.catalog.load_catalog({"units": {
		"bauer": {"mobile": true, "builder": true, "build_options": ["solar"],
			"orders": ["move", "fight", "patrol", "attack", "stop", "repair"]},
		"solar": {"footprint": [64, 64]}}})
	_unit(1, "bauer", Vector2(1000, 1000), "own")
	_unit(2, "bauer", Vector2(2000, 1000), "own", {"hp": 0.5})
	_unit(3, "bauer", Vector2(5000, 3000), "enemy")
	_unit(4, "", Vector2(5500, 1000), "radar")
	_unit(5, "bauer", Vector2(1000, 3000), "ally")
	world.phase = "running"
	world.game_changed.emit()
	await _frames()
	controls.follow_start = true
	await _frames()
	_check(widget.panel.visible, "mit Spiel sichtbar")
	_check(widget.map.size == Vector2(223, 149) and widget.panel.size == Vector2(235, 161) \
		and widget.panel.position == Vector2(8, 8), "Flaeche im Seitenverhaeltnis: %s" % widget.map.size)
	_check(widget.to_map(SIZE / 2.0) == widget.map.size / 2.0 and widget.to_map(SIZE) == widget.map.size, "Umrechnung")
	_check(widget.picture == null, "ohne Assets kein Kartenbild")
	_check(widget.api.state.marks().size() == 5 and widget.api.state.marks()[0].keys().size() == 5, "marks")
	_camera_checks()
	await _frame_checks()
	await _command_checks()
	await _mode_checks()
	await _throttle_checks()
	await _fog_checks(host)
	# Kartenbild aus den fremden Assets; Abbau des Spiels
	var args := OS.get_cmdline_user_args()
	view.assets = ExternalAssets.open(args[0] if not args.is_empty() else "", args.is_empty())
	world.set_map(SIZE, "Red Comet")
	await _frames()
	_check(widget.picture != null and widget.picture.get_width() > 0, "Kartenbild Red Comet")
	await _rights_checks(host)
	world.set_map(Vector2(4096, 8192), "Pruefkarte")
	await _frames()
	_check(widget.map.size == Vector2(90, 180) and widget.picture == null, "Hochformat, Bild der alten Karte weg")
	world.clear()
	await _frames()
	_check(not widget.panel.visible, "Verbindung weg: Karte weg")
	view.assets = null
	host.stop("minimap")
	await _frames()
	_check(host.widget("minimap") == null, "angehalten")
	host.free()
	await _frames()
	finished = true

# ---- Nebel

func _rows(values: Array) -> Array:
	var text := ""
	for x in range(0, GRID.x, 2):
		text += ALPHABET[values[x / 16] * 8 + values[(x + 1) / 16]]
	return range(GRID.y).map(func(row): return [row, text])

func _hello(cell: int, size: Vector2i) -> void:
	world.sight.hello({"sight_grid": {"cell": cell, "size": [size.x, size.y]}, "map": "Pruefkarte"})

func _raster() -> void:
	_hello(CELL, GRID)
	world.sight.apply({"full": true, "rows": _rows(BEFORE)}, 30)
	world.sight.apply({"full": false, "rows": _rows(NOW)}, 60)

# Ein Mausklick auf den Nebelknopf.
func _switch_click(button := MOUSE_BUTTON_LEFT) -> void:
	_click(widget.fog_switch.get_global_transform_with_canvas() * (widget.fog_switch.size / 2.0), button)
	await _frames()

func _fogged() -> bool:
	return widget.ground.material != null

func _fog_checks(host: Host) -> void:
	_check(not _fogged() and not widget.fog_switch.visible, "ohne Raster nichts verdunkelt, kein Knopf")
	_hello(CELL, GRID)
	await _frames()
	_check(not _fogged() and not widget.fog_switch.visible, "Raster angekuendigt, noch keines da: nichts verdunkelt")
	_raster()
	await _frames()
	var material: ShaderMaterial = widget.ground.material
	_check(material != null and widget.fog_switch.visible, "mit Raster Nebel und Knopf")
	if material == null:
		return
	_check(material.get_shader_parameter("sight") == world.sight.texture \
		and material.get_shader_parameter("map_px") == widget.map.size \
		and material.get_shader_parameter("covered") == Vector2.ONE, "Material liest das Raster")
	_check(widget.units.material == null and widget.view.material == null and widget.panel.material == null,
		"nur die Karte wird verdunkelt")
	# Raster, das ueber die Karte hinausragt
	_hello(100, Vector2i(62, 41))
	var blank: Array = range(41).map(func(row): return [row, "A".repeat(31)])
	world.sight.apply({"full": true, "rows": blank}, 90)
	await _frames()
	_check(_fogged() and material.get_shader_parameter("covered").is_equal_approx(
		Vector2(6144.0 / 6200.0, 4096.0 / 4100.0)), "bedeckte Flaeche groesser als die Karte")
	world.set_map(Vector2(4096, 4096), "Pruefkarte")
	await _frames()
	_check(material.get_shader_parameter("map_px") == widget.map.size and material.get_shader_parameter("covered") \
		.is_equal_approx(Vector2(4096.0 / 6200.0, 4096.0 / 4100.0)), "neue Kartengroesse: neu gerechnet")
	world.set_map(SIZE, "Pruefkarte")
	_raster()
	await _frames()
	var on: Control = widget.fog_switch
	var area := Rect2(widget.panel.position + on.position, on.size)
	_check(area.position.x >= widget.panel.position.x + widget.panel.size.x and area.end.x < 300 \
		and area.position.y >= 0, "Knopf neben der Karte, verdeckt sie nicht: %s" % area)
	var path: String = host.settings.path
	var camera := _camera()
	var selected: Array = world.selected.duplicate()
	sent.clear()
	await _switch_click(MOUSE_BUTTON_RIGHT)
	_check(_fogged() and widget.api.setting("nebel") == true, "Rechtsklick auf den Knopf aendert nichts")
	await _switch_click()
	_check(not _fogged() and widget.fog_switch.visible and widget.api.setting("nebel") == false, "Knopf: Nebel aus")
	var file := ConfigFile.new()
	_check(file.load(path) == OK and file.get_value("minimap", "nebel", null) == false, "gespeichert in widgets.cfg")
	_check(_camera() == camera and sent.is_empty() and world.selected == selected and widget.held == 0,
		"Knopf bewegt weder Kamera noch Auswahl, kein Befehl")
	world.sight.apply({"full": false, "rows": _rows(NOW)}, 120)
	_check(not _fogged(), "ausgeschaltet bleibt auch bei neuem Raster aus")
	host.stop("minimap")
	host.start("minimap")
	widget = host.widget("minimap")
	await _frames()
	_check(not _fogged() and widget.fog_switch.visible and widget.api.setting("nebel") == false,
		"Neustart des Widgets: bleibt aus")
	await _switch_click()
	_check(_fogged() and widget.api.setting("nebel") == true, "Knopf: Nebel wieder an")
	_check(host.settings.set_value("minimap", "nebel", false) == "" and not _fogged(),
		"Aenderung im Einstellungsspeicher wirkt sofort (aus)")
	_check(host.settings.set_value("minimap", "nebel", true) == "" and _fogged(), "... und wieder an")
	_check(widget.api.set_setting("nebel", "ja") != "" and widget.api.set_setting("fehlt", true) != "" and _fogged(),
		"ungueltiger Wert oder Schluessel: Fehlertext, nichts geaendert")
	_check(widget.fog_shown(), "Auge an")
	world.sight.enabled = false  # wie Ctrl+L
	await _frames()
	_check(widget.api.setting("nebel") == true and not widget.fog_shown(),
		"global aus: Auge aus, Einstellung bleibt (Pixel: --render)")
	await _switch_click()
	_check(world.sight.enabled and widget.fog_shown() and widget.api.setting("nebel") == true,
		"Klick auf das Auge bei global aus: Nebel wieder an")
	await _switch_click()
	world.sight.enabled = false
	await _switch_click()
	_check(world.sight.enabled and widget.fog_shown() and widget.api.setting("nebel") == true,
		"Klick bei beidem aus: Einstellung und Nebel wieder an")
	await _switch_click()
	_check(world.sight.enabled and not widget.fog_shown() and widget.api.setting("nebel") == false,
		"Ausschalten am Auge laesst den globalen Nebel an")
	await _switch_click()
	world.sight.disconnect_bridge()
	await _frames()
	_check(not _fogged() and not widget.fog_switch.visible, "getrennt: nichts verdunkelt, kein Knopf")
	_hello(CELL, GRID)
	world.sight.apply({"full": true, "rows": _rows(NOW)}, 150)
	_check(_fogged(), "neues volles Raster: wieder Nebel")
	world.sight.hello({"map": "Pruefkarte"})
	await _frames()
	_check(not _fogged() and not widget.fog_switch.visible, "Bridge ohne Raster: nichts verdunkelt")

# ---- Pixel (--render)

var host_node: Node
var shot: Image

func _grab() -> void:
	await _frames()
	await RenderingServer.frame_post_draw
	shot = root.get_texture().get_image()

# Farbe an einem Kartenpunkt: Streifen 0..5, part 0..1 quer hindurch.
func _pixel(band: int, part := 0.5, dy := 0) -> Color:
	var at := Vector2((band + part) * 1024.0, 2048.0)
	var point: Vector2 = root.get_final_transform() * _screen(at)
	return shot.get_pixel(int(point.x), int(point.y) + dy)

func _lum(c: Color) -> float:
	return c.r * 0.299 + c.g * 0.587 + c.b * 0.114

func _chroma(c: Color) -> float:
	return (maxf(c.r, maxf(c.g, c.b)) - minf(c.r, minf(c.g, c.b))) / maxf(_lum(c), 0.001)

func _same(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.012 and absf(a.g - b.g) < 0.012 and absf(a.b - b.b) < 0.012

# Hellster bzw. blauster Pixel in der Naehe der Grenze zwischen band - 1 und band.
func _across(band: int, score: Callable) -> Color:
	var best := _pixel(band, -0.1)
	for i in 41:
		var c := _pixel(band, -0.1 + i * 0.005)
		if score.call(c) > score.call(best):
			best = c
	return best

func _plain(text: String, base: Color) -> void:
	var off := []
	for band in 6:
		if not _same(_pixel(band), base):
			off.append([band, _pixel(band)])
	for band in range(1, 6):
		if not _same(_across(band, _lum), base):
			off.append(["Grenze", band])
	_check(off.is_empty(), "%s: Karte ueberall unveraendert %s" % [text, off])

func _render() -> void:
	host_node = _setup()
	if widget == null:
		return
	world.set_map(SIZE, "Pruefkarte")
	world.phase = "running"
	world.game_changed.emit()
	await _frames()
	var tone := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	tone.fill(Color(0.85, 0.65, 0.40))
	widget.picture = ImageTexture.create_from_image(tone)
	widget.ground.queue_redraw()
	widget.view.visible = false
	await _grab()
	var base := _pixel(0)
	_check(_lum(base) > 0.4 and _chroma(base) > 0.4, "Grundfarbe hell und bunt: %s" % base)
	_plain("ohne Raster", base)
	_raster()
	await _grab()
	var seen := _pixel(0)
	var explored := _pixel(1)
	var unknown := _pixel(2)
	var radar_unknown := _pixel(3)
	var radar_explored := _pixel(4)
	var jammed := _pixel(5)
	print("MINIMAP Farben: %s" % [[seen, explored, unknown, radar_unknown, radar_explored, jammed]])
	# Entwurf: in Sicht unveraendert, erkundet etwa 45 %, unbekannt etwa 65 % dunkler.
	_check(_same(_pixel(0, 0.3), base), "in Sicht unveraendert: %s" % _pixel(0, 0.3))
	_check(absf(_lum(explored) / _lum(base) - 0.55) < 0.05, "erkundet 45 %% dunkler: %.3f" % (_lum(explored) / _lum(base)))
	_check(absf(_lum(unknown) / _lum(base) - 0.35) < 0.05, "unbekannt 65 %% dunkler: %.3f" % (_lum(unknown) / _lum(base)))
	_check(_chroma(explored) < _chroma(base) * 0.6, "erkundet entsaettigt: %.2f / %.2f" % [_chroma(explored), _chroma(base)])
	_check(unknown.b / unknown.r > explored.b / explored.r and unknown.b > unknown.r,
		"unbekannt blaugrau: %s" % unknown)
	_check(radar_unknown.g - radar_unknown.r > unknown.g - unknown.r + 0.03 and radar_unknown.g > unknown.g + 0.03,
		"Radar ueber Unbekanntem gruen: %s / %s" % [radar_unknown, unknown])
	_check(radar_explored.g - radar_explored.r > explored.g - explored.r + 0.03 \
		and _lum(radar_explored) < _lum(base) * 0.75 and _lum(radar_explored) > _lum(radar_unknown) + 0.05,
		"Radar ueber Erkundetem gruen und dunkler als Sicht: %s" % radar_explored)
	# Streifen 5 ist in Sicht: der Stoersender bleibt blass, aber erkennbar.
	_check(jammed.r - jammed.g > base.r - base.g + 0.02, "eigener Stoersender rot: %s / %s" % [jammed, base])
	var line := _across(1, _lum)
	_check(_lum(line) > _lum(base) + 0.1, "helle Linie an der Sichtgrenze: %s" % line)
	var blueness := func(c: Color): return c.b - c.r
	var blue := _across(3, blueness)
	_check(blue.b > blue.r + 0.25 and blue.b > radar_unknown.b + 0.15, "blaue Linie an der Radargrenze: %s" % blue)
	_check(blueness.call(_across(2, blueness)) < 0.15, "ohne Radargrenze keine blaue Linie: %s" % _across(2, blueness))
	# Einheiten liegen ueber dem Nebel
	_unit(7, "", Vector2(2.5 * 1024.0, 2048.0), "own")
	widget.waited = 10.0
	await _grab()
	var dot: Color = Team.color(widget.api.state.marks()[0])
	_check(_same(_pixel(2), dot), "Einheit im Unbekannten in voller Teamfarbe: %s / %s" % [_pixel(2), dot])
	world.remove_unit(7)
	widget.waited = 10.0
	world.sight.enabled = false
	await _grab()
	_plain("Nebel global aus", base)
	world.sight.enabled = true
	await _grab()
	_check(_same(_pixel(2), unknown), "global wieder an: Nebel zurueck")
	# Einstellungen des Nebels (view/fog_control.gd setzt diese Parameter)
	RenderingServer.global_shader_parameter_set(&"zkg_fog_gain", 1.4)
	await _grab()
	_check(_lum(_pixel(2)) > _lum(unknown) + 0.05 and _lum(_pixel(1)) > _lum(explored) + 0.05 and _same(_pixel(0, 0.3), base),
		"Helligkeit 1.4: Nebel heller, Sicht unveraendert: %s %s" % [_pixel(1), _pixel(2)])
	RenderingServer.global_shader_parameter_set(&"zkg_fog_gain", 1.0)
	RenderingServer.global_shader_parameter_set(&"zkg_fog_explored", false)
	await _grab()
	_check(_same(_pixel(1), _pixel(2)) and _same(_pixel(2), unknown), "ohne erkundet wie unbekannt: %s" % _pixel(1))
	RenderingServer.global_shader_parameter_set(&"zkg_fog_explored", true)
	await _switch_click()
	widget.fog_switch.mouse_exited.emit()
	await _grab()
	_plain("Knopf aus", base)
	await _switch_click()
	await _grab()
	_check(_same(_pixel(2), unknown), "Knopf an: Nebel zurueck")
	world.sight.disconnect_bridge()
	await _grab()
	_plain("getrennt", base)
	host_node.free()
	await _frames()
	finished = true

# Ohne das Recht bilder (ADR 0011 W4) gibt es Rahmen und Einheiten, aber kein Kartenbild.
func _rights_checks(host: Host) -> void:
	var manifest: Dictionary = host.found["minimap"]["manifest"]
	var rights: Array = manifest["rechte"]
	host.stop("minimap")
	manifest["rechte"] = rights.filter(func(r): return r != "bilder")
	host.start("minimap")
	widget = host.widget("minimap")
	await _frames()
	_check(widget.api.map != null and widget.api.map.frame().size() == 4 and widget.panel.visible,
		"ohne bilder: Karte und Rahmen bleiben")
	_check(widget.api.map.picture() == null and widget.picture == null, "ohne bilder kein Kartenbild")
	host.stop("minimap")
	manifest["rechte"] = rights
	host.start("minimap")
	widget = host.widget("minimap")
	await _frames()
	_check(widget.picture != null, "mit bilder wieder Kartenbild")

# Sehr viele Einheiten: seltener zeichnen, eine neue Auswahl trotzdem sofort.
func _throttle_checks() -> void:
	_check(widget.pause == 0.1, "wenige Einheiten: zehnmal je Sekunde")
	for i in 5000:
		_unit(1000 + i, "bauer", Vector2(100 + i % 100 * 60, 100 + i / 100 * 78), "own")
	widget.dirty = true
	widget.waited = 1.0
	await _frames()
	var count := world.units.size()
	_check(is_equal_approx(widget.pause, count * 0.00005), "%d Einheiten: Abstand %.3f s" % [count, widget.pause])
	widget.set_process(false)
	widget.dirty = true
	widget.waited = 0.0
	widget._process(0.2)
	_check(widget.dirty, "vor Ablauf keine Zeichnung")
	widget._process(0.06)
	_check(not widget.dirty, "nach Ablauf gezeichnet")
	world.select([1000])
	widget._process(0.0)
	_check(not widget.dirty, "Auswahl sofort")
	for i in 25000:
		_unit(1000 + i, "bauer", Vector2(100 + i % 200 * 30, 100 + i / 200 * 38), "own")
	widget.units.queue_redraw()
	await _frames()
	_check(widget.pause == 1.0, "Obergrenze eine Sekunde: %.3f" % widget.pause)
	for i in 25000:
		world.remove_unit(1000 + i)
	world.select([1])
	widget.units.queue_redraw()
	widget.set_process(true)
	await _frames()
	_check(widget.pause == 0.1, "wieder wenige: zehnmal je Sekunde")

func _camera_checks() -> void:
	var selected := [1]
	world.select(selected)
	sent.clear()
	var at := Vector2(3500, 2300)
	_click(_screen(at))
	_check(_near(_camera(), at) and not controls.follow_start, "Linksklick: Kamera dorthin %s" % _camera())
	_check(world.selected == selected and not controls.pressed and sent.is_empty(),
		"Klick bleibt auf der Minimap: Auswahl, kein Rahmen, kein Befehl")
	view.camera.yaw = 2.0
	at = Vector2(2500, 1700)
	_click(_screen(at))
	_check(_near(_camera(), at), "Kamera gedreht: derselbe Punkt %s" % _camera())
	view.camera.yaw = 0.0
	at = Vector2(4000, 2000)
	_click(_screen(at), MOUSE_BUTTON_MIDDLE)
	_check(_near(_camera(), at) and not controls.panning, "mittlere Taste: Kamera dorthin")
	_button(_screen(Vector2(2000, 1500)), MOUSE_BUTTON_LEFT, true)
	_move(_screen(Vector2(4500, 2500)), MOUSE_BUTTON_MASK_LEFT)
	_check(_near(_camera(), Vector2(4500, 2500)), "Ziehen fuehrt die Kamera")
	_move(Vector2(700, 500), MOUSE_BUTTON_MASK_LEFT)
	_check(_camera().x > 4500 and _camera().x <= SIZE.x and _camera().y <= SIZE.y and widget.held != 0,
		"ausserhalb gezogen: am Kartenrand %s" % _camera())
	_button(Vector2(700, 500), MOUSE_BUTTON_LEFT, false)
	_check(widget.held == 0 and not controls.pressed, "losgelassen")
	_button(_screen(Vector2(2000, 1500)), MOUSE_BUTTON_LEFT, true)
	_move(_screen(Vector2(3000, 2000)), 0)
	_check(widget.held == 0 and _near(_camera(), Vector2(2000, 1500)), "verlorenes Loslassen beendet das Ziehen")
	_button(_screen(Vector2(2000, 1500)), MOUSE_BUTTON_LEFT, false)
	var before := _camera()
	var edge: Vector2 = widget.panel.get_global_transform_with_canvas() * Vector2(3, 3)
	_click(edge)
	_click(edge, MOUSE_BUTTON_RIGHT)
	_check(_camera() == before and sent.is_empty() and world.selected == selected, "Rand: nichts")

func _frame_checks() -> void:
	_click(_screen(Vector2(3000, 2000)))
	view.camera.distance_goal = 1500.0
	for i in 40:
		view.update(0.1)
	await _frames()
	var frame: PackedVector2Array = widget.frame
	_check(frame.size() == 4 and Geometry2D.is_point_in_polygon(_camera(), frame), "Rahmen um den Blickpunkt: %s" % [frame])
	_check(frame[0].y < frame[3].y and frame[0].x < frame[1].x and frame[1].x - frame[0].x > frame[2].x - frame[3].x,
		"Norden oben, fern breiter")
	_click(_screen(Vector2(4000, 2000)))
	for i in 40:
		view.update(0.1)
	await _frames()
	_check(widget.frame != frame and Geometry2D.is_point_in_polygon(_camera(), widget.frame), "Rahmen folgt der Kamera")
	view.camera.pitch_fixed = 2.0  # obere Ecken ueber dem Horizont
	view.update(0.1)
	await _frames()
	_check(widget.frame.size() == 4 and Array(widget.frame).all(func(p): return p.is_finite()), "flacher Blick: endlich")
	view.camera.pitch_fixed = -1.0

func _command_checks() -> void:
	world.select([])
	sent.clear()
	_click(_screen(Vector2(3000, 2000)), MOUSE_BUTTON_RIGHT)
	_check(sent.is_empty(), "ohne Auswahl kein Befehl")
	world.select([1])
	controls.follow_start = true
	var before := _camera()
	_click(_screen(Vector2(3000, 2000)), MOUSE_BUTTON_RIGHT)
	_check(sent.size() == 1 and sent[0]["type"] == "move" and sent[0]["units"] == [1] and not sent[0].has("queue") \
		and _near(_target(sent[0]), Vector2(3000, 2000)), "Rechtsklick: fahren %s" % [sent])
	_check(not controls.follow_start and _camera() == before, "Befehl bewegt die Kamera nicht")
	await _frames(8)
	for case in [[Vector2(5000, 3000), "attack", 3, false], [Vector2(5500, 1000), "attack", 4, true],
			[Vector2(2000, 1000), "repair", 2, false], [Vector2(1000, 3000), "move", -1, true]]:
		sent.clear()
		_click(_screen(case[0]), MOUSE_BUTTON_RIGHT, case[3])
		_check(sent.size() == 1 and sent[0]["type"] == case[1] and sent[0].get("target_unit", -1) == case[2] \
			and sent[0].get("queue", false) == case[3], "Rechtsklick %s: %s" % [case, sent])
		await _frames(8)

func _mode_checks() -> void:
	world.select([1])
	var before := _camera()
	sent.clear()
	controls.start_order("attack")
	await _frames()
	_check(widget.panel.mouse_default_cursor_shape == Control.CURSOR_CROSS, "Zielwahl: Fadenkreuz")
	_click(_screen(Vector2(5000, 3000)))
	_check(sent.size() == 1 and sent[0]["type"] == "attack" and sent[0]["target_unit"] == 3 and controls.order == "" \
		and _camera() == before, "Zielwahl auf Einheit: %s" % [sent])
	await _frames(8)
	_check(widget.panel.mouse_default_cursor_shape == Control.CURSOR_ARROW, "danach Pfeil")
	sent.clear()
	controls.start_order("fight")
	_click(_screen(Vector2(3000, 2000)), MOUSE_BUTTON_LEFT, true)
	_check(sent.size() == 1 and sent[0]["type"] == "fight" and sent[0]["queue"] and controls.order == "fight",
		"Shift haelt die Zielwahl")
	_click(_screen(Vector2(3000, 2000)), MOUSE_BUTTON_RIGHT)
	_check(sent.size() == 1 and controls.order == "", "Rechtsklick bricht die Zielwahl ab, ohne Befehl")
	await _frames(8)
	sent.clear()
	controls.start_order("repair")
	_click(_screen(Vector2(3000, 2000)))
	_click(_screen(Vector2(5000, 3000)))
	_check(sent.is_empty() and controls.order == "repair" and _camera() == before and widget.held == 0,
		"Reparieren: Boden und Gegner senden nichts")
	_click(_screen(Vector2(2000, 1000)))
	_check(sent.size() == 1 and sent[0]["target_unit"] == 2 and controls.order == "", "Reparieren auf eigene")
	await _frames(8)
	sent.clear()
	controls.start_order("move")
	_click(_screen(Vector2(3000, 2000)), MOUSE_BUTTON_MIDDLE)
	_check(sent.is_empty() and controls.order == "move" and _near(_camera(), Vector2(3000, 2000)),
		"mittlere Taste bewegt auch in der Zielwahl nur die Kamera")
	controls.cancel_mode()
	before = _camera()
	controls.start_build("solar")
	_check(controls.placement.active(), "Platzierung laeuft")
	_click(_screen(Vector2.ZERO) + Vector2(0.5, 0.5))
	_check(sent.is_empty() and controls.placement.active() and _camera() == before, "ungueltiger Bauplatz: nichts")
	_click(_screen(Vector2(4000, 2500)))
	_check(sent.size() == 1 and sent[0]["type"] == "build" and sent[0]["def"] == "solar" \
		and _near(_target(sent[0]), Vector2(4000, 2500), 40.0) and not controls.placement.active() \
		and _camera() == before, "Bauen auf der Minimap: %s" % [sent])
	await _frames(8)
	controls.start_build("solar")
	_click(_screen(Vector2(4000, 3500)), MOUSE_BUTTON_RIGHT)
	_check(sent.size() == 1 and not controls.placement.active(), "Rechtsklick bricht die Platzierung ab")
