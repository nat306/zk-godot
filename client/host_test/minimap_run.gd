extends SceneTree
# Minimap-Widget mit echtem Zustand, Weltbild, Eingabe und Befehlen, ohne Bridge (tests/test_minimap.py):
# godot --headless --path client --script res://host_test/minimap_run.gd -- <Pfad zu assets-extern>
# Maus-Ereignisse gehen durch das Fenster, gesendete Befehle werden aufgefangen.

const Host := preload("res://widgets/host/host.gd")
const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const Commands := preload("res://state/commands.gd")
const Controls := preload("res://input/controls.gd")
const ExternalAssets := preload("res://view/external_assets.gd")
const SIZE := Vector2(6144, 4096)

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

func _test() -> void:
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
	for node in [host, hud, controls, view]:
		node.free()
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
