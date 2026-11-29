extends Node
# --play-test: spielt gegen die Mock-Szene skirmish (tests/test_client.py) ueber echte Maus- und
# Tastaturereignisse: Mehrfachauswahl, Fahren, Angriff, Reparieren, Bauen, Fabrik, Spielende.
# Erwartungen stammen aus protocol/PROTOCOL.md und der Szene. Exit 0 nur, wenn alle gelten.
# --ui-shots=<Ordner> (mit Grafik): speichert dabei Bildschirmfotos.

const WorldState := preload("res://state/world_state.gd")
const UnitView := preload("res://view/unit_view.gd")
const UnitCatalog := preload("res://view/unit_catalog.gd")
const STEP_TIMEOUT := 40.0
const COMMANDER := 101
const CON := 110
const FACTORY := 140
const MEX := 151
const ENEMY := 205
const RADAR := 233
const RAIDS := [312, 313, 318]
const FREE_SPOT := Vector3(1888, 80.5, 2240)

var main: Node
var state: RefCounted
var view: Node3D
var controls: Node
var commands: RefCounted
var panel: Control  # Widget orders: Befehle und Zustaende
var menu: Control   # Widget build_menu: Reiter, Raster, Bauschlange
var tabs: RefCounted  # offener Reiter (api.menu)
var descs_message := {}  # letzter Befehlskatalog der Bridge, unveraendert
var folder := ""
var sent := []     # gesendete Befehle
var selects := []  # gesendete select-Nachrichten
var catalog_message := {}  # letzter Katalog der Bridge, unveraendert
var rejected := []
var accepted := {}
var checks := 0
var failed := false

func setup(owner_node: Node, shots: String) -> void:
	main = owner_node
	state = main.state
	view = main.view
	controls = main.controls
	commands = main.commands
	panel = main.host.widget("orders").panel
	menu = main.host.widget("build_menu").panel
	tabs = main.host.menu
	folder = shots
	var real: Callable = commands.send
	commands.send = func(m):
		(selects if m["msg"] == "select" else sent).append(m)
		return real.call(m)
	main.link.message.connect(func(m):
		if m.get("msg") == "catalog":
			catalog_message = m
		elif m.get("msg") == "command_descs":
			descs_message = m)
	state.command_answered.connect(func(id, ok, code):
		if ok:
			accepted[id] = true
		else:
			rejected.append(code))
	if folder != "":
		DirAccess.make_dir_recursive_absolute(folder)
		get_viewport().disable_3d = true  # Software-Rendering braucht Sekunden je Bild: 3D nur fuer die Fotos
	_run()

func _check(ok: bool, text: String) -> bool:
	checks += 1
	print("TEST %s: %s" % ["ok" if ok else "FAIL", text])
	if not ok and not failed:
		failed = true
		get_tree().quit(1)
	return ok

func _until(condition: Callable, text: String, timeout := STEP_TIMEOUT) -> bool:
	var end := Time.get_ticks_msec() + int(timeout * 1000)
	while not condition.call():
		if Time.get_ticks_msec() > end or failed:
			return _check(false, "Zeit abgelaufen: " + text)
		await get_tree().process_frame
	return _check(true, text)

func _frames(count := 3) -> void:
	for i in count:
		await get_tree().process_frame

# Kamera auf einen Punkt (Blick nach Norden, steil), dann einige Bilder warten.
func _look(at: Vector3, distance := 900.0) -> void:
	controls.follow_start = false
	view.camera.place(view.ground(at), distance, 0.0, 55.0)
	await _frames()

func _screen(id: int) -> Vector2:
	var v: Node3D = view.views[id]
	return view.camera.unproject_position(v.position + Vector3(0, v.radius * 0.5, 0))

func _screen_of(point: Vector3) -> Vector2:
	return view.camera.unproject_position(view.ground(point))

func _motion(at: Vector2, mask := 0, mods := {}) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.global_position = at
	e.button_mask = mask
	e.shift_pressed = mods.get("shift", false)
	e.ctrl_pressed = mods.get("ctrl", false)
	e.alt_pressed = mods.get("alt", false)
	get_viewport().push_input(e, true)

func _button(at: Vector2, index: int, pressed: bool, mods := {}) -> void:
	var e := InputEventMouseButton.new()
	e.position = at
	e.global_position = at
	e.button_index = index
	e.pressed = pressed
	e.shift_pressed = mods.get("shift", false)
	e.ctrl_pressed = mods.get("ctrl", false)
	e.alt_pressed = mods.get("alt", false)
	e.meta_pressed = mods.get("meta", false)
	e.double_click = mods.get("double", false)
	get_viewport().push_input(e, true)

func _click(at: Vector2, index := MOUSE_BUTTON_LEFT, mods := {}) -> void:
	_motion(at)
	_button(at, index, true, mods)
	_button(at, index, false, mods)
	await _frames()

func _drag(from: Vector2, to: Vector2) -> void:
	_motion(from)
	_button(from, MOUSE_BUTTON_LEFT, true)
	_motion(from.lerp(to, 0.5), MOUSE_BUTTON_MASK_LEFT)
	_motion(to, MOUSE_BUTTON_MASK_LEFT)
	await _frames()

func _release(at: Vector2) -> void:
	_button(at, MOUSE_BUTTON_LEFT, false)
	await _frames()

func _key(code: Key, mods := {}) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	e.shift_pressed = mods.get("shift", false)
	e.ctrl_pressed = mods.get("ctrl", false)
	e.alt_pressed = mods.get("alt", false)
	e.meta_pressed = mods.get("meta", false)
	if mods.has("printed"):  # anderes Tastaturlayout: aufgedruckte Taste an der Lage "code"
		e.keycode = mods["printed"]
	get_viewport().push_input(e, true)
	await _frames()

# Taste halten oder loslassen (fuer gehaltene Kameratasten: Input kennt dann den Zustand).
func _press(code: Key, down: bool, alt := false) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = down
	e.alt_pressed = alt
	Input.parse_input_event(e)
	Input.flush_buffered_events()

# Aenderung von Ziel, Abstand und Drehung der Kamera, waehrend die Tasten gehalten werden.
func _while_held(codes: Array) -> Dictionary:
	var rig: Object = view.camera
	var from := [rig.focus_goal, rig.distance_goal, rig.yaw_goal]
	for code in codes:
		_press(code, true, KEY_ALT in codes)
	await _frames(4)
	for code in codes:
		_press(code, false)
	await _frames(1)
	return {"move": rig.focus_goal - from[0], "far": rig.distance_goal - from[1], "turn": rig.yaw_goal - from[2]}

# Lebenszeichen (afk): nur auf echte Eingabe, gedrosselt, nie nachtraeglich. Uhr und Versand mitgehoert.
func _activity() -> void:
	var activity: Node = main.activity
	var real: Callable = activity.send
	var clock: Callable = activity.clock
	var now := [clock.call() + activity.INTERVAL_MS]  # nach jeder frueheren Meldung
	var beats := []
	var errors := []
	var listen := func(m):
		if m.get("msg") == "error":
			errors.append(m)
	main.link.message.connect(listen)
	activity.clock = func(): return now[0]
	activity.send = func(m):
		beats.append(m)
		return real.call(m)
	await _frames(10)
	_check(beats.is_empty(), "ohne Eingabe kein Lebenszeichen")
	_motion(Vector2(640, 300))  # Bewegung ohne Weg, wie sie nur ein Programm erzeugt
	var release := InputEventKey.new()
	release.keycode = KEY_ESCAPE
	get_viewport().push_input(release, true)
	_check(beats.is_empty(), "weder Loslassen noch Bewegung ohne Weg zaehlen")
	await _key(KEY_ESCAPE)
	_check(beats == [{"protocol_version": WorldState.PROTOCOL_VERSION, "msg": "afk"}], "Taste meldet: %s" % [beats])
	await _key(KEY_ESCAPE)
	now[0] += activity.INTERVAL_MS - 1
	await _key(KEY_ESCAPE)
	_check(beats.size() == 1, "hoechstens eine Meldung je Abstand")
	now[0] += 100000
	await _frames(10)
	_check(beats.size() == 1, "Zeit allein meldet nichts, auch nicht Zurueckgehaltenes")
	var move := InputEventMouseMotion.new()
	move.position = Vector2(641, 300)
	move.relative = Vector2(1, 0)
	var wheel := InputEventMouseButton.new()
	wheel.position = Vector2(641, 300)
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	var gesture := InputEventMagnifyGesture.new()
	gesture.position = Vector2(641, 300)
	for event in [move, wheel, gesture]:
		now[0] += activity.INTERVAL_MS
		var before := beats.size()
		get_viewport().push_input(event, true)
		_check(beats.size() == before + 1, "meldet: %s" % event.get_class())
	# Fog verbraucht seine Taste: das Lebenszeichen sieht sie trotzdem.
	for i in 2:
		now[0] += activity.INTERVAL_MS
		var before := beats.size()
		await _key(KEY_L, {"ctrl": true})
		_check(beats.size() == before + 1, "verbrauchte Taste zaehlt")
	# Nicht gesendet (keine Verbindung): die naechste Eingabe versucht es sofort wieder.
	now[0] += activity.INTERVAL_MS
	var tries := []
	activity.send = func(m):
		tries.append(m)
		return false
	await _key(KEY_ESCAPE)
	await _key(KEY_ESCAPE)
	_check(tries.size() == 2, "nach Fehlschlag kein Abstand")
	# Escape without selection and target selection belongs to the menu (ZK crudemenu): close it again after an odd count.
	var menu: Node = main.host.widget("menu")
	_check(menu.page == "menu", "Escape without selection opens the menu: '%s'" % menu.page)
	await _key(KEY_ESCAPE)
	_check(menu.page == "", "Escape closes the menu")
	activity.send = real
	activity.clock = clock
	await _frames(5)
	_check(errors.is_empty(), "Gegenstelle nimmt afk an: %s" % [errors])
	main.link.message.disconnect(listen)

# ZK-Standardbelegung (zk_keys.lua) im Spiel und auf den Befehlsknoepfen.
func _zk_keys() -> void:
	var before := sent.size()
	for entry in [[KEY_A, "fight"], [KEY_F, "attack"], [KEY_M, "move"], [KEY_P, "patrol"]]:
		await _key(entry[0])
		_check(controls.order == entry[1], "Taste %s: %s" % [OS.get_keycode_string(entry[0]), entry[1]])
		await _key(KEY_ESCAPE)
	await _key(KEY_A, {"shift": true})
	_check(controls.order == "fight", "Shift+A waehlt den Kampfmarsch (anhaengen)")
	await _key(KEY_ESCAPE)
	for code in [KEY_T, KEY_X, KEY_R]:
		await _key(code)
		_check(controls.order == "" and sent.size() == before,
			"ohne Wirkung: %s (alte Belegung, nicht reparierfaehig)" % OS.get_keycode_string(code))
	var chosen: Array = state.selected.duplicate()
	await _key(KEY_A, {"ctrl": true})
	_check(controls.order == "" and state.selected.size() == state.own_units().size(),
		"Ctrl+A waehlt alle eigenen Einheiten statt des Kampfmarschs: %s" % [state.selected])
	state.select(chosen)
	await _frames()
	var labels := {}
	for order in panel.tiles:
		labels[order] = panel.tiles[order].key
	_check(labels == {"move": "M", "fight": "A", "patrol": "P", "attack": "F", "stop": "S"}, "Beschriftung: %s" % labels)
	_check(panel.tiles["fight"].tooltip_text == "Kampfmarsch (A)", "Hinweistext nennt die Taste")
	var keys: Object = main.host.keys
	var path: String = keys.path
	keys.path = "user://keys_playtest.cfg"
	_check(keys.rebind("fight", ["Y"]) == "", "umbelegen")
	await _frames()
	_check(panel.tiles["fight"].key == "Y", "Beschriftung folgt der Belegung")
	await _key(KEY_A)
	_check(controls.order == "", "alte Taste frei")
	await _key(KEY_Y)
	_check(controls.order == "fight", "neue Taste wirkt")
	await _key(KEY_ESCAPE)
	_check(keys.reset("fight") == "", "zuruecksetzen")
	await _frames()
	_check(panel.tiles["fight"].key == "A" and sent.size() == before and state.selected == RAIDS, "Standard wieder da")
	DirAccess.remove_absolute(keys.path)
	keys.path = path

# Kamera: Pfeile, Bildschirmrand, Bildtasten, Alt+Pfeile, Ctrl+Tab; kein WASD, keine Q/E.
func _camera_keys() -> void:
	var before := sent.size()
	state.select([])  # ohne Auswahl loesen A und S keinen Befehl aus
	await _look(Vector3(2000, 0, 2000), 1000.0)
	for entry in [[KEY_RIGHT, Vector2(1, 0)], [KEY_LEFT, Vector2(-1, 0)], [KEY_UP, Vector2(0, -1)], [KEY_DOWN, Vector2(0, 1)]]:
		var seen: Dictionary = await _while_held([entry[0]])
		var moved := Vector2(seen["move"].x, seen["move"].z)
		_check(moved.length() > 1.0 and moved.normalized().dot(entry[1]) > 0.99 and seen["turn"] == 0.0,
			"Pfeil %s verschiebt: %s" % [OS.get_keycode_string(entry[0]), moved])
	for code in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_Q, KEY_E]:
		var seen: Dictionary = await _while_held([code])
		_check(seen["move"] == Vector3.ZERO and seen["turn"] == 0.0 and seen["far"] == 0.0,
			"%s bewegt die Kamera nicht" % OS.get_keycode_string(code))
	var up: Dictionary = await _while_held([KEY_PAGEUP])
	var down: Dictionary = await _while_held([KEY_PAGEDOWN])
	_check(up["far"] > 1.0 and down["far"] < -1.0 and up["turn"] == 0.0, "Bild auf/ab: Hoehe %.0f %.0f" % [up["far"], down["far"]])
	var left: Dictionary = await _while_held([KEY_ALT, KEY_LEFT])
	var right: Dictionary = await _while_held([KEY_ALT, KEY_RIGHT])
	_check(left["turn"] < 0.0 and right["turn"] > 0.0 and left["move"] == Vector3.ZERO, "Alt+Pfeile drehen ohne zu schieben")
	await _look(Vector3(2000, 0, 2000), 1000.0)
	var size := get_viewport().get_visible_rect().size
	for entry in [[Vector2(1, size.y / 2), Vector2(-1, 0)], [Vector2(size.x - 2, size.y / 2), Vector2(1, 0)],
			[Vector2(size.x / 2, 1), Vector2(0, -1)], [Vector2(size.x / 2, size.y - 2), Vector2(0, 1)]]:
		var from: Vector3 = view.camera.focus_goal
		_motion(entry[0])
		await _frames(4)
		var moved := Vector2(view.camera.focus_goal.x - from.x, view.camera.focus_goal.z - from.z)
		_check(moved.length() > 1.0 and moved.normalized().dot(entry[1]) > 0.99, "Rand %s schiebt: %s" % [entry[0], moved])
		_motion(size / 2)
	await _frames()
	var rest: Vector3 = view.camera.focus_goal
	_motion(Vector2(20, size.y / 2))
	await _frames(4)
	_check(view.camera.focus_goal == rest, "neben dem Rand bleibt die Kamera")
	_motion(Vector2(size.x + 60, size.y / 2))
	await _frames(4)
	_check(view.camera.focus_goal == rest, "Zeiger jenseits des Randes schiebt nicht")
	_motion(Vector2(1, size.y / 2))
	controls.notification(NOTIFICATION_WM_MOUSE_EXIT)
	rest = view.camera.focus_goal
	await _frames(4)
	_check(view.camera.focus_goal == rest, "Zeiger ausserhalb des Fensters schiebt nicht")
	_motion(size / 2)
	var field := LineEdit.new()
	main.hud.add_child(field)
	field.grab_focus()
	var typing: Dictionary = await _while_held([KEY_RIGHT])
	await _key(KEY_A)
	_check(controls.context() == "fokus" and typing["move"] == Vector3.ZERO and controls.order == "",
		"Texteingabe: Tasten greifen nicht")
	field.free()
	await _key(KEY_TAB, {"ctrl": true})
	_check(is_equal_approx(view.camera.distance_goal, maxf(state.map_size.x, state.map_size.y) * 1.1) \
		and sent.size() == before, "Ctrl+Tab zeigt die Karte, kein Befehl")
	state.select(RAIDS)
	await _look(Vector3(1020, 0, 3240))

func _tile(tiles: Dictionary, name: String, index := MOUSE_BUTTON_LEFT, mods := {}) -> void:
	if not _check(tiles.has(name) and tiles[name].is_visible_in_tree(), "Kachel %s sichtbar" % name):
		return
	await _click(tiles[name].get_global_rect().get_center(), index, mods)

func _last() -> Dictionary:
	return sent.back() if not sent.is_empty() else {}

func _shot(name: String) -> void:
	if folder == "" or DisplayServer.get_name() == "headless":
		return
	get_viewport().disable_3d = false
	await _frames(2)
	await RenderingServer.frame_post_draw
	var path := folder.path_join(name + ".png")
	get_viewport().get_texture().get_image().save_png(path)
	get_viewport().disable_3d = true
	print("SHOT ", path)

func _near(id: int, point: Vector3, distance := 40.0) -> bool:
	if not state.units.has(id):
		return false
	var p: Vector3 = state.units[id]["pos"]
	return Vector2(p.x - point.x, p.z - point.z).length() <= distance

func _site(def: String, at: Vector3) -> int:
	return state.unit_at_site(def, at)

func _run() -> void:
	await _until(func(): return state.phase == "running" and state.units.size() >= 10 \
		and not state.catalog.units.is_empty() and state.catalog.spots.size() == 4, "Szene und Katalog da", 90.0)
	if failed:
		return
	await _frames(10)
	controls.first_facing_done = true  # buildings start with facing 0 here; the automatic first facing: build_helpers_run.gd
	_check(main.host.errors.is_empty(), "Widgets geladen: %s" % [main.host.errors])
	_check(state.map_size == Vector2(6144, 4096) and state.map_name == "Red Comet", "Karte aus hello")
	_check(state.economy["metal"]["storage"] == 500 and main.host.widget("economy").panel.visible,
		"Ressourcenleiste")
	_check(_draw_order(["Chip", "Toast", controls.box, main.host.layer]),
		"Zeichenreihenfolge: Auswahlrahmen unter den Widgets: %s" % [main.hud.get_children()])
	_check(state.units[RADAR]["defid"] == "" and not state.units[RADAR].has("hp"), "Radarkontakt ohne Typ und Leben")
	_check(state.units[COMMANDER]["hp"] > 0.8 and state.units[MEX].has("build"), "Leben und Bauzustand")
	_check(not panel.visible and not menu.visible and not _selection().visible, "ohne Auswahl keine Menues")
	await _unknown_type()
	await _smoothness()
	await _activity()

	# Mehrfachauswahl
	await _look(Vector3(1020, 0, 3240))
	var box := Rect2(_screen(RAIDS[0]), Vector2.ZERO)
	for id in RAIDS:
		box = box.expand(_screen(id))
	box = box.grow(14.0)
	await _drag(box.position, box.end)
	_check(controls.box.visible, "Rahmen beim Ziehen sichtbar")
	await _shot("1-rahmen")
	await _release(box.end)
	_check(state.selected == RAIDS and not controls.box.visible, "Rahmen waehlt die drei Bandits: %s" % [state.selected])
	await _catalog()
	await _click(_screen(COMMANDER), MOUSE_BUTTON_LEFT, {"shift": true})
	_check(state.selected == [COMMANDER] + RAIDS, "Shift-Klick ergaenzt: %s" % [state.selected])
	_check(panel.tiles.keys() == ["stop", "fight", "move", "patrol", "attack"], "gemeinsame Befehle: %s" % [panel.tiles.keys()])
	_menu_apart("Gruppe")
	await _shot("2-gruppe")
	await _selection_clicks()
	await _selection_updates()
	await _click(_screen(COMMANDER), MOUSE_BUTTON_LEFT, {"shift": true})
	_check(state.selected == RAIDS, "Shift-Klick entfernt")
	await _click(_screen(RAIDS[1]))
	_check(state.selected == [RAIDS[1]], "Klick waehlt eine")
	await _click(_screen(RAIDS[1]), MOUSE_BUTTON_LEFT, {"double": true})
	# Erwartet: alle eigenen Bandits im Bild (die Fabrik baut waehrenddessen weitere).
	var screen := get_viewport().get_visible_rect()
	var typed: Array = state.own_units().filter(func(id): return state.units[id]["defid"] == "shieldraid" \
		and screen.has_point(_screen(id)))
	_check(state.selected == typed and RAIDS.all(func(id): return id in state.selected),
		"Doppelklick waehlt den Typ im Bild: %s" % [state.selected])
	state.select(RAIDS)
	await _frames()
	await _zk_keys()
	await _camera_keys()

	# Fahren, Warteschlange, Halt
	var goal := Vector3(1360, 0, 3020)
	var before := sent.size()
	await _click(_screen_of(goal), MOUSE_BUTTON_RIGHT)
	var move := _last()
	_check(sent.size() == before + 1 and move.get("type") == "move" and move.get("units") == RAIDS \
		and not move.has("queue") and move.get("right") == true and _flat(move.get("target"), goal) < 15.0, "Rechtsklick Boden: move %s" % [move])
	var second := Vector3(1450, 0, 3150)
	await _click(_screen_of(second), MOUSE_BUTTON_RIGHT, {"shift": true})
	_check(_last().get("queue") == true and state.orders.get(RAIDS[0], []).size() == 2 and _last()["seq"] > move["seq"], "Shift haengt an")
	await _shot("3-ziele")
	await _until(func(): return RAIDS.all(func(id): return _near(id, second) and not state.orders.has(id)), "Trupp faehrt beide Ziele ab")
	await _key(KEY_S)
	_check(_last().get("type") == "stop" and not _last().has("target"), "Taste S: Halt")
	await _tile(panel.tiles, "patrol")
	_check(controls.order == "patrol" and panel.tiles["patrol"].active and not panel.tiles["fight"].active,
		"Befehlsknopf schaltet Zielwahl ein und leuchtet")
	await _key(KEY_ESCAPE)
	_check(controls.order == "" and not panel.tiles["patrol"].active and state.selected == RAIDS,
		"Esc bricht nur die Zielwahl ab")

	# Kamera: mittlere Taste und Trackpad, ohne Befehl
	before = sent.size()
	var seen := _screen(RAIDS[0])
	var pan := InputEventPanGesture.new()
	pan.position = Vector2(640, 300)
	pan.delta = Vector2(4, 0)
	get_viewport().push_input(pan, true)
	await _frames(20)
	_check(_screen(RAIDS[0]).distance_to(seen) > 5.0 and sent.size() == before, "Zwei-Finger-Geste verschiebt die Kamera")
	seen = _screen(RAIDS[0])
	_button(Vector2(640, 300), MOUSE_BUTTON_MIDDLE, true)
	var drag := InputEventMouseMotion.new()
	drag.position = Vector2(740, 340)
	drag.relative = Vector2(100, 40)
	drag.button_mask = MOUSE_BUTTON_MASK_MIDDLE
	get_viewport().push_input(drag, true)
	_button(Vector2(740, 340), MOUSE_BUTTON_MIDDLE, false)
	await _frames(20)
	_check(_screen(RAIDS[0]).distance_to(seen) > 20.0 and sent.size() == before, "mittlere Taste zieht die Kamera")

	# Angriff per Rechtsklick und per Knopf (Radar)
	await _look(Vector3(2200, 0, 2000), 1100.0)
	await _shot("4-gegner-radar")
	await _click(_screen(ENEMY), MOUSE_BUTTON_RIGHT)
	var attack := _last()
	_check(attack.get("type") == "attack" and attack.get("target_unit") == ENEMY and not attack.has("target")
		and attack.get("right") == true,
		"Rechtsklick Gegner: attack %s" % [attack])
	var effects: Node3D = view.effects
	await _until(func(): return effects.spawned["muzzle"] > 0 and effects.spawned["impact"] > 0 and not effects.items.is_empty(),
		"Muendungs- und Einschlageffekte")
	await _shot("5-gefecht")
	await _until(func(): return not state.units.has(ENEMY) and effects.spawned["destroyed"] == 1, "Gegner zerstoert, Effekt")
	await _until(func(): return not state.orders.has(RAIDS[0]), "Angriffsziel erledigt")
	await _tile(panel.tiles, "attack")
	await _click(view.camera.unproject_position(view.views[RADAR].position + Vector3(0, 18, 0)))
	_check(_last().get("type") == "attack" and _last().get("target_unit") == RADAR and controls.order == "" and not _last().has("right"),
		"Angriffsknopf auf Radarkontakt: %s" % [_last()])

	# Reparieren
	await _look(Vector3(1010, 0, 800), 700.0)
	await _click(_screen(CON))
	_check(state.selected == [CON] and panel.tiles.keys() == ["stop", "fight", "move", "patrol", "repair"],
		"Bauer gewaehlt: %s" % [panel.tiles.keys()])
	await _click(_screen(MEX), MOUSE_BUTTON_RIGHT)
	_check(_last().get("type") == "repair" and _last().get("target_unit") == MEX and _last().get("right") == true, "Rechtsklick unfertig: repair %s" % [_last()])
	await _until(func(): return not state.units[MEX].has("build"), "Mex fertig gebaut")

	# Zustaende, Reiter, Bautasten
	await _states()
	await _build_tabs()

	# Baumenue und Platzierung
	await _key(KEY_X)
	await _shot("6b-bauraster")
	await _key(KEY_Q)
	_check(controls.placement.def == "staticmex" and tabs.tab == "economy" and menu.build_tiles["staticmex"].active,
		"Rastertaste Q: Platzierung aktiv")
	await _key(KEY_W)
	_check(controls.placement.def == "staticmex", "waehrend der Platzierung ruhen die Rastertasten")
	await _look(FREE_SPOT, 800.0)
	before = sent.size()
	await _click_aim(FREE_SPOT + Vector3(260, 0, 0))
	_check(not controls.placement.valid and sent.size() == before, "Mex neben Metallpunkt ungueltig")
	_motion(_screen_of(FREE_SPOT + Vector3(40, 0, 30)))
	await _frames()
	_check(controls.placement.valid and controls.placement.position == FREE_SPOT, "Mex rastet ein: %s" % controls.placement.position)
	await _shot("7-mex-platzieren")
	await _click(_screen_of(FREE_SPOT + Vector3(40, 0, 30)))
	var build := _last()
	_check(build.get("type") == "build" and build.get("def") == "staticmex" and build.get("facing") == 0 \
		and build.get("units") == [CON] and _flat(build.get("target"), FREE_SPOT) < 0.2 and not controls.placement.active(),
		"build staticmex: %s" % [build])
	_check(tabs.tab == "" and panel.commands.visible and not menu.grid.visible, "nach dem Bauen wieder die Befehle")
	await _until(func(): return _site("staticmex", FREE_SPOT) >= 0 and not state.units[_site("staticmex", FREE_SPOT)].has("build"),
		"Mex gebaut")
	await _look(Vector3(1010, 0, 800), 700.0)
	await _key(KEY_X)
	await _tile(menu.build_tiles, "energysolar")
	before = sent.size()
	await _click_aim(Vector3(1024, 0, 790))
	_check(not controls.placement.valid and sent.size() == before and controls.placement.active(), "belegter Platz sendet nicht")
	await _key(KEY_R)
	_check(controls.order == "repair" and not controls.placement.active() and tabs.tab == "",
		"R repariert (ZK), dreht nicht; Menue zeigt die Befehle")
	await _key(KEY_ESCAPE)
	await _key(KEY_X)
	await _key(KEY_W)
	_check(controls.placement.def == "energysolar", "X, W: Solar")
	for turn in [[KEY_BRACKETRIGHT, 3], [KEY_BRACKETLEFT, 0], [KEY_INSERT, 1], [KEY_DELETE, 0]]:
		await _key(turn[0])
		_check(controls.placement.facing == turn[1], "Bau drehen %s: %d" % [OS.get_keycode_string(turn[0]), turn[1]])
	await _key(KEY_BRACKETLEFT, {"shift": true})
	var place := Vector3(1200, 0, 900)
	_motion(_screen_of(place))
	await _frames()
	var snapped_pos: Vector3 = controls.placement.position
	_check(controls.placement.facing == 1 and controls.placement.valid and fmod(snapped_pos.x, 16.0) == 0.0 \
		and fmod(snapped_pos.z, 16.0) == 0.0 and _flat([snapped_pos.x, 0, snapped_pos.z], place) < 20.0, "Raster und Drehung")
	await _shot("8-solar-platzieren")
	await _click(_screen_of(place), MOUSE_BUTTON_LEFT, {"shift": true})
	_check(_last().get("def") == "energysolar" and _last().get("facing") == 1 and _last().get("queue") == true \
		and controls.placement.active(), "Shift-Bau bleibt aktiv: %s" % [_last()])
	before = sent.size()
	await _click(_screen_of(place), MOUSE_BUTTON_RIGHT)
	_check(not controls.placement.active() and sent.size() == before and tabs.tab == "",
		"Rechtsklick bricht Platzierung ab, wieder die Befehle")
	await _until(func(): return accepted.has(sent.back()["id"]), "Solar angenommen")

	# Fabrik
	await _look(Vector3(1060, 0, 3220), 800.0)
	await _click(_screen(FACTORY))
	_check(state.selected == [FACTORY] and tabs.tab == "units_factory" and menu.grid.visible \
		and not panel.commands.visible and menu.tab_tiles.keys() == ["", "units_factory"] \
		and menu.build_tiles.keys() == ["shieldcon", "shieldraid", "shieldriot"],
		"Fabrik oeffnet ihre Einheiten: %s %s" % [menu.tab_tiles.keys(), menu.build_tiles.keys()])
	_menu_apart("Fabrik")
	var queued: int = menu.build_tiles["shieldraid"].count
	# Bis hierher kann die Fabrik die Raiders schon abgearbeitet haben; die Anzahl 6 unten prueft eine gefuellte Schlange.
	_check(_queued("shieldraid") == queued, "Anzahl aus der Warteschlange: %d" % queued)
	await _tile(menu.build_tiles, "shieldriot")
	_check(_last().get("type") == "factory" and _last().get("count") == 1 and not _last().has("remove") \
		and not _last().has("target"), "Klick +1: %s" % [_last()])
	await _tile(menu.build_tiles, "shieldriot", MOUSE_BUTTON_LEFT, {"shift": true})
	_check(_last().get("count") == 5, "Shift +5")
	await _tile(menu.build_tiles, "shieldriot", MOUSE_BUTTON_LEFT, {"ctrl": true})
	_check(_last().get("count") == 20, "Ctrl +20")
	await _tile(menu.build_tiles, "shieldriot", MOUSE_BUTTON_RIGHT, {"ctrl": true})
	_check(_last().get("count") == 20 and _last().get("remove") == true, "Rechtsklick entfernt")
	await _until(func(): return _queued("shieldriot") == 6 and menu.build_tiles["shieldriot"].count == 6, "Warteschlange zeigt 6")
	await _tile(menu.build_tiles, "shieldcon", MOUSE_BUTTON_LEFT, {"alt": true})
	_check(_last().get("behind") == true and not _last().has("front"), "Alt reiht hinter dem laufenden Bau ein: %s" % [_last()])
	# Hoechstens an zweiter Stelle (oder schon im Bau) und vor dem Rest der Schlange, nicht am Ende.
	await _until(func(): return _queue_index("shieldcon") in [0, 1] \
		and _queue_index("shieldcon") < state.units[FACTORY]["queue"].size() - 1, "Warteschlange: Con vor dem Rest")
	await _until(func(): return state.units[FACTORY].get("producing", {}).get("def") == "shieldcon" \
		and menu.build_tiles["shieldcon"].progress > 0.0, "Fortschritt aus producing")
	await _frames()
	_check(not menu.queue_tiles.is_empty() and menu.queue_tiles[0].progress > 0.0 \
		and menu.queue_tiles[0].tooltip_text.begins_with(state.catalog.human("shieldcon") + " x ") \
		and menu.queue_tiles.slice(1).all(func(t): return t.progress < 0.0), "Bauschlange: laufender Bau zuerst")
	var info := _selection()
	var made: Dictionary = state.units[FACTORY]["producing"]
	_check(info.tiles.has(-1) and info.single.get("name") == state.catalog.human(state.units[FACTORY]["defid"]) \
		and info.tiles.has(0) and info.tiles[0].count > 0 and info.tiles[0].progress >= 0.0 and made["def"] == "shieldcon",
		"Auswahlfenster: Werte und Warteschlange der Fabrik")
	await _shot("9-fabrik")
	await _factory_keys()
	await _factory_tabs()
	await _queue_overflow()
	_check(rejected.is_empty(), "keine Ablehnung: %s" % [rejected])
	_check(sent.all(func(m): return accepted.has(m["id"]) or m == sent.back()), "alle Befehle angenommen")

	# Spielende
	await _until(func(): return state.phase == "over", "Spielende", 400.0 if folder != "" else 120.0)
	await _frames(5)
	var ending: Control = main.host.widget("game_end").panel
	_check(state.result == "won" and ending.visible and ending.title == "Sieg", "Sieg angezeigt")
	_check(ending.size == get_viewport().get_visible_rect().size, "Spielende fuellt das Bild: %s" % [ending.size])
	_check(not panel.visible and not menu.visible and tabs.tab == "", "Befehlsmenue geschlossen")
	_check(_selection().visible and _selection().position.x == _selection().UiTheme.EDGE_GAP,
		"ohne Befehlsmenue steht die Auswahl am linken Rand: %s" % [_selection().position])
	before = sent.size()
	await _click(Vector2(700, 200), MOUSE_BUTTON_RIGHT)
	await _key(KEY_S)
	_check(sent.size() == before, "nach Spielende keine Befehle")
	if folder != "":
		await get_tree().create_timer(1.0).timeout
		await _shot("10-spielende")
	# Abbau: ein gestopptes Widget haengt nicht mehr am geteilten Reiter, der es ueberlebt.
	for id in ["orders", "build_menu"]:
		var listeners: int = tabs.tab_changed.get_connections().size()
		main.host.stop(id)
		_check(tabs.tab_changed.get_connections().size() == listeners - 1, "%s trennt tab_changed" % id)
	tabs.show_tab("economy")
	tabs.show_tab("")
	if not failed:
		print("TEST OK: %d Pruefungen, %d Befehle" % [checks, sent.size()])
		get_tree().quit(0)

# Auswahlspiegelung und Befehlskatalog: select an die Bridge, command_descs zurueck, Zustand absolut setzen.
func _catalog() -> void:
	await _until(func(): return not selects.is_empty() and selects.back()["units"] == RAIDS \
		and state.catalog.command("retreat").get("units") == RAIDS, "Auswahl gespiegelt, Befehlskatalog der Auswahl da")
	if failed:
		return
	_check(state.catalog.command("retreat")["value"] == 0 and state.catalog.state_commands().size() >= 1, "Zustand gemeldet")
	var id: String = commands.set_state("retreat", 2)
	_check(id != "" and _last()["type"] == "cmd" and _last()["cmd"] == 34223 and _last()["params"] == [2],
		"Zustandsbefehl cmd: %s" % [_last()])
	await _until(func(): return accepted.has(id) and state.catalog.command("retreat")["value"] == 2,
		"Zustand angenommen und im Katalog")
	_check(commands.set_state("retreat", 4) == "" and commands.cmd(4711) == "", "ungueltiger Wert und Befehl: nichts gesendet")
	await _frames()
	var tile: Control = panel.state_tiles.get("retreat")
	_check(panel.state_tiles.keys() == ["retreat"] and tile.value == 2 and tile.states == 4 and not tile.mixed \
		and tile.icon == "retreat" and tile.key == "" and tile.tooltip_text == "Retreat: Retreat 65%",
		"Zustandsknopf zeigt den Wert: %s" % [panel.state_tiles.keys()])
	_check(tile.position == panel.states.slots[0].position and tile.position.x > panel.states.size.x * 0.6 \
		and tile.position.y < 10.0, "erster Zustand oben rechts: %s" % tile.position)
	# Retreat as in Zero-K: left steps through the thresholds (never off), right is off; the absolute value is sent.
	for step in [[MOUSE_BUTTON_LEFT, 3], [MOUSE_BUTTON_LEFT, 1], [MOUSE_BUTTON_RIGHT, 0], [MOUSE_BUTTON_LEFT, 1],
			[MOUSE_BUTTON_RIGHT, 0]]:
		var before := sent.size()
		await _tile(panel.state_tiles, "retreat", step[0])
		var message := _last()
		_check(sent.size() == before + 1 and message.get("type") == "cmd" and message.get("cmd") == 34223 \
			and message.get("params") == [step[1]] and message.get("units") == RAIDS and not message.has("queue") \
			and not message.has("right"), "Zustandsklick sendet %d: %s" % [step[1], message])
		await _until(func(): return panel.state_tiles["retreat"].value == step[1], "Knopf zeigt %d" % step[1])
	await _instant_commands()

# Sofortbefehle aus dem Katalog: Knopf am ZK-Platz, Optionen des Klicks; Verborgenes, Zielbefehle ohne Knopf (TARGETED
# in layout.gd hat einen) und gesperrte.
func _instant_commands() -> void:
	main.set_process(false)  # kein Katalog der Bridge zwischen Aenderung und Pruefung
	var original := descs_message.duplicate(true)
	var changed := descs_message.duplicate(true)
	var make := func(id: int, name: String, action: String, type: String, hidden: bool, disabled: bool):
		return {"id": id, "name": name, "action": action, "type": type, "tooltip": name, "hidden": hidden,
			"disabled": disabled, "source": "unit", "units": RAIDS}
	changed["commands"].append_array([make.call(33001, "Stockpile", "stockpile", "icon", false, false),
		make.call(33002, "Geheim", "secret", "icon", true, false), make.call(33003, "Sprung", "jump", "icon_map", false, false),
		make.call(33004, "Gesperrt", "morph", "icon", false, true),
		make.call(33005, "Zielen", "settarget", "icon_unit_or_map", false, false)])
	state.handle(changed)
	await _frames()
	_check(panel.tiles.keys() == ["stop", "fight", "move", "patrol", "attack", "jump", "morph", "stockpile"],
		"sichtbare Sofortbefehle und Sprung: %s" % [panel.tiles.keys()])
	var tile: Control = panel.tiles["stockpile"]
	_check(tile.position == panel.commands.slots[7].position and panel.tiles["morph"].position == panel.commands.slots[6].position \
		and tile.short == "Stoc" and tile.tooltip_text == "Stockpile" and panel.tiles["morph"].disabled and not tile.disabled,
		"Plaetze ab 7, Kurzname, gesperrt grau")
	var before := sent.size()
	await _tile(panel.tiles, "morph")
	_check(sent.size() == before, "gesperrter Befehl sendet nichts")
	await _tile(panel.tiles, "stockpile")
	var plain := _last()
	_check(sent.size() == before + 1 and plain.get("type") == "cmd" and plain.get("cmd") == 33001 \
		and not plain.has("queue") and not plain.has("right") and not plain.has("alt"), "Sofortbefehl: %s" % [plain])
	await _tile(panel.tiles, "stockpile", MOUSE_BUTTON_RIGHT, {"shift": true, "alt": true})
	var full := _last()
	_check(full.get("queue") == true and full.get("right") == true and full.get("alt") == true \
		and not full.has("ctrl"), "Shift, Alt und Rechtsklick gehen mit: %s" % [full])
	state.handle(original)
	await _command_filters(original)
	main.set_process(true)
	# Die Bridge kennt die erfundenen Befehle nicht.
	await _until(func(): return rejected.size() == 2, "zwei Ablehnungen")
	_check(rejected == ["not_capable", "not_capable"] and not panel.tiles.has("stockpile"), "Ablehnung: %s" % [rejected])
	rejected.clear()
	for message in [plain, full]:
		sent.erase(message)

# Was das Menue nicht zeigt (fremde Einheiten, ab Werk Ausgeblendetes, schon Grundbefehle), hoechstens zwoelf
# Zustaende. Erfundener Katalog bei angehaltener Verbindung.
func _command_filters(original: Dictionary) -> void:
	var entry := func(id: int, action: String, units: Array):
		return {"id": id, "name": action, "action": action, "type": "icon", "tooltip": action, "hidden": false,
			"disabled": false, "source": "unit", "units": units}
	var toggle := func(id: int, action: String, disabled := false, units := RAIDS):
		var out: Dictionary = entry.call(id, action, units)
		out.merge({"type": "icon_mode", "states": ["a", "b", "c"], "value": 0, "mixed": false, "disabled": disabled}, true)
		return out
	var extra := [entry.call(34001, "fremd", [999999]), toggle.call(34002, "fremdzustand", false, [999999])]
	# Ab Werk ausgeblendete Befehle (Zero-K integral_menu_culling.lua) und die schon als Grundbefehl vorhandenen.
	var unwanted := ["areaattack", "areaterramex", "canceltarget", "disembark", "excludepad", "guard", "settarget",
		"wait", "move", "rawmove", "fight", "patrol", "attack", "stop", "repair"]
	for i in unwanted.size():
		extra.append(entry.call(34100 + i, unwanted[i], RAIDS))
	var message := original.duplicate(true)
	message["commands"].append_array(extra)
	state.handle(message)
	await _frames()
	_check(panel.tiles.keys() == ["stop", "fight", "move", "patrol", "attack"] \
		and panel.commands.get_child_count() == 5 and panel.state_tiles.keys() == ["retreat"],
		"nichts Fremdes, Ausgeblendetes oder Doppeltes: %s %s %d" % [panel.tiles.keys(), panel.state_tiles.keys(),
		panel.commands.get_child_count()])
	var hidden := ["selection_rank", "autocalltransport", "formation_rank", "unitai", "fireatshields",
		"preventoverkill"]
	for i in hidden.size():
		extra.append(toggle.call(34200 + i, hidden[i]))
	var names := ["retreat"]
	for i in 11:
		names.append("z%02d" % i)
		extra.append(toggle.call(34300 + i, names[-1]))
	message = original.duplicate(true)
	message["commands"].append_array(extra)
	state.handle(message)
	await _frames()
	_check(panel.state_tiles.keys() == names and panel.state_tiles["z10"].position == panel.states.slots[11].position,
		"zwoelf Zustaende, ab Werk ausgeblendete belegen keinen Platz: %s" % [panel.state_tiles.keys()])
	message["commands"].append(toggle.call(34400, "dreizehn"))
	state.handle(message)
	await _frames()
	_check(panel.state_tiles.keys() == names and panel.states.get_child_count() == 12,
		"der dreizehnte Zustand entfaellt: %s" % [panel.state_tiles.keys()])
	state.handle(original)
	await _frames()

# Zustaende eines Bauers: Plaetze, Tasten, gemischte Auswahl.
func _states() -> void:
	await _until(func(): return panel.state_tiles.keys() == ["retreat", "priority"], "Zustaende des Bauers")
	var priority: Control = panel.state_tiles["priority"]
	_check(priority.value == 1 and priority.states == 3 and priority.key == "^Q" and priority.icon == "priority" \
		and priority.tooltip_text == "Priority: Normal Priority (Ctrl+Q)" \
		and priority.position == panel.states.slots[1].position \
		and panel.state_tiles["retreat"].position == panel.states.slots[0].position, "Priority: %s" % priority.tooltip_text)
	for value in [2, 0, 1]:
		var before := sent.size()
		await _key(KEY_Q, {"ctrl": true})
		_check(sent.size() == before + 1 and _last().get("cmd") == 34220 and _last().get("params") == [value] \
			and _last().get("units") == [CON], "Ctrl+Q setzt %d: %s" % [value, _last()])
		await _until(func(): return panel.state_tiles["priority"].value == value, "Priority %d" % value)
	await _state_lag()
	var before := sent.size()
	for entry in [[KEY_K, {}], [KEY_H, {}], [KEY_O, {}], [KEY_R, {"ctrl": true}]]:
		await _key(entry[0], entry[1])
	_check(sent.size() == before and controls.order == "", "Tasten fehlender Zustaende ohne Wirkung")
	for step in [[MOUSE_BUTTON_LEFT, 1], [MOUSE_BUTTON_LEFT, 2], [MOUSE_BUTTON_LEFT, 3], [MOUSE_BUTTON_RIGHT, 0],
			[MOUSE_BUTTON_LEFT, 1], [MOUSE_BUTTON_LEFT, 2], [MOUSE_BUTTON_LEFT, 3]]:
		await _tile(panel.state_tiles, "retreat", step[0])
		_check(_last().get("params") == [step[1]], "builder: click sends %d: %s" % [step[1], _last()])
		await _until(func(): return panel.state_tiles["retreat"].value == step[1], "builder: retreat %d" % step[1])
	state.select([CON, RAIDS[0]])
	await _until(func(): return panel.state_tiles.has("retreat") and panel.state_tiles["retreat"].mixed,
		"gemischte Auswahl")
	_check(panel.state_tiles.keys() == ["retreat", "priority"] and not panel.state_tiles["priority"].mixed \
		and panel.state_tiles["retreat"].value == 3 \
		and panel.state_tiles["retreat"].tooltip_text == "Retreat: Retreat 99% (gemischt)",
		"gemischt: Wert der ersten Einheit: %s" % panel.state_tiles["retreat"].tooltip_text)
	await _shot("6a-gemischt")
	await _tile(panel.state_tiles, "retreat")
	_check(_last().get("params") == [1] and _last().get("units") == [CON, RAIDS[0]], "alle auf denselben Wert: %s" % [_last()])
	await _until(func(): return panel.state_tiles["retreat"].value == 1 and not panel.state_tiles["retreat"].mixed,
		"nicht mehr gemischt")
	state.select([CON])
	await _until(func(): return panel.state_tiles.keys() == ["retreat", "priority"], "wieder der Bauer")

# Der Katalog hinkt nach: jeder Druck rechnet vom zuletzt gesendeten Wert, bis die Bridge ihn meldet, die Auswahl
# wechselt oder die Frist ablaeuft. Anfang und Ende: Priority 1.
func _state_lag() -> void:
	main.set_process(false)
	var original := descs_message.duplicate(true)
	var report := func(value: int, disabled := false):
		var message := original.duplicate(true)
		for entry in message["commands"]:
			if entry["id"] == 34220:
				entry["value"] = value
				entry["disabled"] = disabled
		state.handle(message)
	var press := func(expected: int, text: String):
		await _key(KEY_Q, {"ctrl": true})
		_check(_last().get("cmd") == 34220 and _last().get("params") == [expected], "%s: %s" % [text, _last()])
	# Gesperrt: Klick und Taste senden nichts und merken sich nichts.
	report.call(1, true)
	await _frames()
	var count := sent.size()
	_check(panel.state_tiles["priority"].disabled, "gesperrter Zustand grau")
	await _tile(panel.state_tiles, "priority")
	await _key(KEY_Q, {"ctrl": true})
	_check(sent.size() == count, "gesperrter Zustand sendet nichts")
	report.call(1)
	await press.call(2, "erster Druck")
	await press.call(0, "zweiter Druck vor dem Katalog zaehlt weiter")
	report.call(0)
	report.call(1)
	await press.call(2, "gemeldeter Wert gilt nach der Bestaetigung")
	await get_tree().create_timer(1.2).timeout
	await press.call(2, "gemeldeter Wert gilt nach Ablauf der Frist")
	state.select([CON, RAIDS[0]])
	state.select([CON])
	await press.call(2, "gemeldeter Wert gilt nach Wechsel der Auswahl")
	# Zurueck zum Ausgangswert (links, rechts): der veraltete Katalog mit eben diesem Wert bestaetigt nicht.
	var back := func():
		state.select([CON, RAIDS[0]])
		state.select([CON])
		report.call(1)
		await press.call(2, "hin")
		await _tile(panel.state_tiles, "priority", MOUSE_BUTTON_RIGHT)
		_check(_last().get("params") == [1], "zurueck zum Ausgangswert: %s" % [_last()])
	await back.call()
	report.call(1)
	report.call(2)  # erst der erste Druck ist angekommen
	await press.call(2, "veralteter Ausgangswert bestaetigt nicht")
	await back.call()
	report.call(2)
	report.call(1)
	report.call(0)
	await press.call(1, "nach Zwischenwert und Ausgangswert gilt wieder der gemeldete")
	state.handle(original)
	main.set_process(true)
	var id: String = commands.set_state("priority", 1)
	await _until(func(): return accepted.has(id) and state.catalog.command("priority").get("value") == 1 \
		and panel.state_tiles["priority"].value == 1, "Priority wieder 1")

# Reiter des Bauers: Maus, Tasten, Rastertasten, Escape; nichts davon sendet einen Befehl.
func _build_tabs() -> void:
	var before := sent.size()
	_check(tabs.tab == "" and menu.visible and menu.tabs.visible and not menu.grid.visible and panel.commands.visible \
		and menu.tab_tiles.keys() == ["", "economy", "factory"] and menu.tab_tiles[""].active,
		"Reiter: %s" % [menu.tab_tiles.keys()])
	_check(menu.tab_tiles["economy"].tooltip_text == "Wirtschaft (X)" \
		and menu.tab_tiles["factory"].tooltip_text == "Fabriken (B)", "Hinweise der Reiter")
	_menu_apart("Befehle")
	await _shot("6-befehle")
	await _key(KEY_C)
	_check(tabs.tab == "", "C ohne Verteidigungsreiter ohne Wirkung")
	await _key(KEY_X)
	_check(tabs.tab == "economy" and menu.grid.visible and not panel.commands.visible and panel.states.is_visible_in_tree() \
		and menu.tab_tiles["economy"].active and menu.build_tiles.keys() == ["staticmex", "energysolar"],
		"X: Wirtschaft %s" % [menu.build_tiles.keys()])
	var mex: Control = menu.build_tiles["staticmex"]
	_check(mex.key == "Q" and menu.build_tiles["energysolar"].key == "W" and mex.position == menu.grid.slots[0].position \
		and menu.build_tiles["energysolar"].position == menu.grid.slots[1].position \
		and mex.cost == int(state.catalog.info("staticmex")["metal"]) \
		and mex.tooltip_text.begins_with(state.catalog.human("staticmex") + " (Q)\n"), "Plaetze, Tasten, Kosten")
	_menu_apart("Wirtschaft")
	await _key(KEY_E)
	_check(tabs.tab == "" and not controls.placement.active(), "Rastertaste ohne Knopf: zurueck zu den Befehlen")
	await _key(KEY_B)
	_check(tabs.tab == "factory" and menu.build_tiles.keys() == ["factoryshield"], "B: Fabriken")
	await _key(KEY_Q)
	_check(controls.placement.def == "factoryshield", "Q: Fabrik platzieren")
	await _key(KEY_ESCAPE)
	_check(tabs.tab == "" and not controls.placement.active() and state.selected == [CON], "Esc: Abbruch und Befehle")
	await _key(KEY_X)
	await _key(KEY_ESCAPE)
	_check(tabs.tab == "" and state.selected == [CON], "Esc schliesst nur den Reiter")
	# Laufende Befehlslinie bei offenem Baureiter: Esc verwirft sie, beim Loslassen geht nichts raus.
	await _key(KEY_X)
	var from := _screen_of(Vector3(1060, 0, 760))
	var to := _screen_of(Vector3(1180, 0, 880))
	_motion(from)
	_button(from, MOUSE_BUTTON_RIGHT, true)
	_motion(from.lerp(to, 0.5), MOUSE_BUTTON_MASK_RIGHT)
	_motion(to, MOUSE_BUTTON_MASK_RIGHT)
	await _frames()
	# A single unit: ZK path mode sends the waypoints while dragging, Esc only stops further ones.
	var kept := sent.size()
	_check(tabs.tab == "economy" and not controls.drag.is_empty() and kept > before \
		and sent.slice(before).all(func(m): return m["units"] == [CON]), "Befehlslinie im Baureiter")
	await _key(KEY_ESCAPE)
	_check(tabs.tab == "" and controls.drag.is_empty() and state.selected == [CON], "Esc verwirft Linie und Reiter")
	_button(to, MOUSE_BUTTON_RIGHT, false)
	await _frames()
	_check(sent.size() == kept, "discarded line sends nothing further: %s" % [sent.slice(kept)])
	before = sent.size()
	await _key(KEY_X)
	await _key(KEY_Q, {"printed": KEY_A})  # AZERTY: an der Lage Q steht A
	_check(controls.placement.def == "staticmex" and controls.order == "", "Rastertaste gilt nach der Lage")
	await _tile(menu.tab_tiles, "factory")
	_check(tabs.tab == "factory" and controls.placement.def == "staticmex", "Reiterwechsel haelt die Platzierung")
	await _tile(menu.tab_tiles, "")
	_check(tabs.tab == "" and panel.commands.visible and controls.placement.def == "staticmex", "Befehlsreiter per Maus")
	await _key(KEY_ESCAPE)
	_check(not controls.placement.active() and state.selected == [CON] and sent.size() == before, "Reiter senden nichts")

# Fabrik: Rastertasten, A bleibt Kampfmarsch, N und Escape wechseln den Reiter, Zustaende bleiben.
func _factory_keys() -> void:
	_check(panel.state_tiles.keys() == ["priority", "autoassist"] and panel.states.is_visible_in_tree() \
		and panel.state_tiles["autoassist"].icon == "assist", "Zustaende der Fabrik: %s" % [panel.state_tiles.keys()])
	await _key(KEY_W)
	_check(_last().get("type") == "factory" and _last().get("def") == "shieldraid" and _last().get("count") == 1 \
		and not _last().has("behind"), "W: +1 Raider: %s" % [_last()])
	await _key(KEY_E, {"shift": true})
	_check(_last().get("def") == "shieldriot" and _last().get("count") == 5, "Shift+E: +5: %s" % [_last()])
	await _key(KEY_Q, {"alt": true})
	_check(_last().get("def") == "shieldcon" and _last().get("count") == 1 and _last().get("behind") == true,
		"Alt+Q: hinter den laufenden Bau: %s" % [_last()])
	await _tile(menu.build_tiles, "shieldcon", MOUSE_BUTTON_RIGHT, {"alt": true})
	_check(_last().get("remove") == true and not _last().has("behind") and not _last().has("front"),
		"Alt+Rechtsklick entfernt nur (ZK): %s" % [_last()])
	var before := sent.size()
	await _key(KEY_Y)  # freier Platz der Fabrik
	_check(sent.size() == before and tabs.tab == "units_factory", "freier Platz ohne Wirkung")
	await _key(KEY_A)
	_check(controls.order == "fight" and tabs.tab == "units_factory", "A bleibt Kampfmarsch")
	await _key(KEY_ESCAPE)
	_check(controls.order == "" and tabs.tab == "units_factory" and state.selected == [FACTORY],
		"Esc im Fabrikreiter bricht nur die Zielwahl ab")
	await _key(KEY_ESCAPE)
	_check(state.selected.is_empty() and tabs.tab == "", "Esc im Fabrikreiter ohne Zielwahl hebt die Auswahl auf (ZK)")
	state.select([FACTORY])
	await _frames()
	_check(tabs.tab == "units_factory", "erneut gewaehlte Fabrik oeffnet ihre Einheiten")
	await _key(KEY_N)
	_check(tabs.tab == "" and panel.commands.visible and state.selected == [FACTORY], "N: Befehle der Fabrik")
	await _frames(10)
	_check(tabs.tab == "", "dieselbe Fabrik oeffnet den Reiter nicht erneut")
	await _key(KEY_N)
	_check(tabs.tab == "units_factory", "N: Einheiten")
	await _key(KEY_N)
	_check(tabs.tab == "", "N nochmals: Befehle")
	await _key(KEY_N)
	var value: int = panel.state_tiles["priority"].value
	await _key(KEY_Q, {"ctrl": true})
	_check(_last().get("type") == "cmd" and _last().get("params") == [(value + 1) % 3], "Ctrl+Q im Einheiten-Reiter")
	await _until(func(): return accepted.has(_last()["id"]), "angenommen")

# Weitere Fabrik bei vorhandenem Fabrikreiter: der Reiter bleibt. Bauer und Fabrik: N meint die mobilen Bauten.
func _factory_tabs() -> void:
	main.set_process(false)  # kein Snapshot und Katalog der Bridge zwischen Aenderung und Pruefung
	var second: Dictionary = state.units[FACTORY].duplicate(true)
	second["id"] = 900002
	state.handle({"protocol_version": 8, "msg": "unit_created", "unit": {"id": 900002, "defid": second["defid"],
		"team": 0, "pos": [1300.0, 0.0, 3300.0], "dir": 0.0, "visibility": "own", "hp": 1.0}})
	await _key(KEY_N)
	_check(tabs.tab == "" and state.selected == [FACTORY], "Fabrik: Befehle gewaehlt")
	state.select([FACTORY, 900002])
	await _frames()
	_check(state.selected == [FACTORY, 900002] and tabs.tab == "", "zweite Fabrik dazu: Reiter bleibt")
	var changed := catalog_message.duplicate(true)
	changed["units"]["shieldcon"]["build_options"].append("cloakraid")
	changed["menu"]["cloakraid"] = {"tab": "units_mobile", "row": 1, "col": 1}
	state.handle(changed)
	state.select([])
	await _frames()
	state.select([CON, FACTORY])
	await _frames()
	_check(tabs.tab == "units_factory" and menu.tab_tiles.has("units_mobile"), "Bauer und Fabrik: %s" % [
		menu.tab_tiles.keys()])
	await _key(KEY_N)
	_check(tabs.tab == "units_mobile", "N: mobile Bauten vor der Fabrik (ZK), ist %s" % tabs.tab)
	await _key(KEY_N)
	_check(tabs.tab == "", "N im Baureiter (Rastertaste ohne Knopf): Befehle")
	state.handle(catalog_message)
	state.handle({"protocol_version": 8, "msg": "unit_removed", "id": 900002, "reason": "left_view"})
	state.select([FACTORY])
	await _key(KEY_N)
	_check(tabs.tab == "units_factory", "N: wieder die Einheiten der Fabrik")
	main.set_process(true)

# Mehr als sechs Typen in der Schlange: fuenf Felder und "..." mit dem Rest.
func _queue_overflow() -> void:
	main.set_process(false)
	var original: Dictionary = state.units[FACTORY].duplicate(true)
	var unit := original.duplicate(true)
	var names := ["a", "b", "c", "d", "e", "f", "g"]
	unit["queue"] = []
	for i in names.size():
		unit["queue"].append({"def": names[i], "count": i + 1})
	unit["producing"] = {"def": "c", "build": 0.5}
	state.apply_unit(unit)
	await _frames()
	var seen: Array = menu.queue_tiles.map(func(t): return [t.short, t.count, t.progress])
	_check(seen == [["c", 3, 0.5], ["a", 1, -1.0], ["b", 2, -1.0], ["d", 4, -1.0], ["e", 5, -1.0], ["...", 0, -1.0]] \
		and menu.queue_tiles[5].tooltip_text == "f x 6\ng x 7", "Schlange mit Ueberlauf: %s" % [seen])
	state.apply_unit(original)
	await _frames()
	main.set_process(true)

# Das Befehlsmenue ueberdeckt weder Minimap noch Auswahl, Ressourcenleiste oder Statusanzeige, seine Teile
# ueberlappen sich nicht und liegen im Bild.
func _menu_apart(where: String) -> void:
	var parts := [panel.commands, panel.states, menu.tabs, menu.grid].filter(func(c): return c.is_visible_in_tree()) \
		.map(func(c): return c.get_global_rect())
	var map: Control = main.host.widget("minimap").panel
	var others := [map.get_global_rect(), Rect2(map.position, Vector2(235, 192)), _selection().get_global_rect(),
		main.host.widget("economy").panel.get_global_rect(), main.hud.get_node("Chip").get_global_rect()]
	var screen := Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)
	var clean := parts.size() >= 2
	for i in parts.size():
		clean = clean and screen.encloses(parts[i]) and not others.any(func(o): return o.intersects(parts[i])) \
			and not parts.slice(i + 1).any(func(o): return o.intersects(parts[i]))
	_check(clean, "Menue frei (%s): %s gegen %s" % [where, parts, others])

# Kinder des HUD (Name oder Knoten) von hinten nach vorn; spaeter im Baum zeichnet darueber (gleiches z_index).
func _draw_order(parts: Array) -> bool:
	var last := -1
	for part in parts:
		var node: Control = main.hud.get_node(part) if part is String else part
		if node.get_parent() != main.hud or node.z_index != 0 or node.get_index() <= last:
			return false
		last = node.get_index()
	return true

func _selection() -> Control:
	return main.host.widget("selection").panel

# Auswahlfenster (Widget selection) bei gemischter Auswahl: Lage, Anzahl, Leben, Klick und Shift-Klick je Typ.
func _selection_clicks() -> void:
	var window := _selection()
	var raid: String = state.units[RAIDS[0]]["defid"]
	var chief: String = state.units[COMMANDER]["defid"]
	var both: Array = state.selected.duplicate()
	_check(window.visible and window.tiles.keys().size() == 2 and window.tiles[raid].count == RAIDS.size() \
		and window.tiles[chief].count == 1 and window.tiles[raid].health > 0.0, "je Typ eine Kachel mit Anzahl und Leben")
	var gap: float = window.UiTheme.EDGE_GAP
	_check(panel.size.x == window.UiTheme.MENU_WIDTH and menu.size.x == panel.size.x \
		and window.position.x == panel.position.x + panel.size.x + gap \
		and window.position.y + window.size.y == get_viewport().get_visible_rect().size.y - gap,
		"Auswahl rechts neben dem Befehlsmenue: %s %s" % [window.position, panel.size])
	var map: Control = main.host.widget("minimap").panel
	var largest := Rect2(map.position, Vector2(235, 192))  # quadratische oder hohe Karte, siehe _perf_apart
	_check(map.is_visible_in_tree() and not window.get_global_rect().intersects(map.get_global_rect()) \
		and not window.get_global_rect().intersects(largest), "Auswahl frei von der Minimap: %s / %s" % [
		window.get_global_rect(), map.get_global_rect()])
	await _click(window.tiles[raid].get_global_rect().get_center(), MOUSE_BUTTON_RIGHT)
	_check(state.selected == both, "Rechtsklick auf die Kachel aendert nichts")
	await _click(window.tiles[raid].get_global_rect().get_center())
	_check(state.selected == RAIDS, "Kachel waehlt nur diesen Typ: %s" % [state.selected])
	state.select(both)
	await _frames()
	await _click(window.tiles[raid].get_global_rect().get_center(), MOUSE_BUTTON_LEFT, {"shift": true})
	_check(state.selected == [COMMANDER], "Shift-Klick auf die Kachel waehlt den Typ ab: %s" % [state.selected])
	_check(window.tiles.has(-1) and window.single.get("health", -1.0) == state.units[COMMANDER]["hp"],
		"Einzelauswahl zeigt das Leben")
	state.select(both)
	await _frames()

# Auswahlfenster bei unveraenderter Auswahl: neues Leben (Einzelwert, Mittelwert je Typ) und neuer Katalog.
func _selection_updates() -> void:
	main.set_process(false)  # kein Snapshot der Bridge zwischen Aenderung und Pruefung
	var window := _selection()
	var raid: String = state.units[RAIDS[0]]["defid"]
	var both: Array = state.selected.duplicate()
	# Binaer exakte Werte: Mittelwert 0.5, anders als Summe (1.5), erster, mittlerer und letzter Wert.
	var health := [0.25, 0.375, 0.875]
	for i in RAIDS.size():
		_set_health(RAIDS[i], health[i])
	await _frames()
	_check(state.selected == both and window.tiles[raid].health == 0.5,
		"Kachel zeigt das mittlere Leben der Gruppe: %s" % window.tiles[raid].health)
	state.select([RAIDS[0]])
	await _frames()
	_check(window.single.get("health") == 0.25, "Einzelauswahl: Leben %s" % window.single.get("health"))
	_set_health(RAIDS[0], 0.625)
	await _frames()
	_check(state.selected == [RAIDS[0]] and window.single.get("health") == 0.625,
		"Leben folgt bei bestehender Auswahl: %s" % window.single.get("health"))
	var renamed := catalog_message.duplicate(true)
	if _check(renamed.get("units", {}).has(raid), "Katalog der Bridge mitgeschrieben"):
		var old: String = state.catalog.human(raid)
		renamed["units"][raid]["human"] = "Neuname"
		state.handle(renamed)
		await _frames()
		_check(window.single.get("name") == "Neuname" and window.tiles[-1].short == "Neu",
			"neuer Katalog: Name der Einheit %s" % window.single.get("name"))
		state.select(both)
		await _frames()
		_check(window.tiles[raid].tooltip_text == "Neuname", "Hinweis der Kachel: %s" % window.tiles[raid].tooltip_text)
		state.handle(catalog_message)
		await _frames()
		_check(old != "Neuname" and window.tiles[raid].tooltip_text == old,
			"alter Katalog: Hinweis wieder %s" % window.tiles[raid].tooltip_text)
	state.select(both)
	await _frames()
	main.set_process(true)

# Dieselbe Einheit mit anderem Leben, auf dem Weg eines Snapshots (apply_unit meldet unit_changed).
func _set_health(id: int, value: float) -> void:
	var unit: Dictionary = state.units[id].duplicate(true)
	unit["hp"] = value
	state.apply_unit(unit)

# Typ ausserhalb des Katalogs (z. B. Modul-Variante eines Commanders): Platzhalter, Grundbefehle, kein Abbruch.
func _unknown_type() -> void:
	main.set_process(false)  # solange keine Nachrichten der Bridge, sonst raeumt der naechste Snapshot auf
	state.handle({"protocol_version": 8, "msg": "unit_created", "unit": {"id": 900001, "defid": "unbekannt_999",
		"team": 0, "pos": [1000.0, 0.0, 3240.0], "dir": 0.0, "visibility": "own", "hp": 0.5}})
	state.select([900001])
	await _frames()
	_check(view.views.has(900001) and panel.visible and _selection().visible \
		and panel.tiles.keys() == ["stop", "fight", "move", "patrol", "attack"] and not menu.visible,
		"unbekannter Typ als Platzhalter bedienbar")
	state.handle({"protocol_version": 8, "msg": "unit_removed", "id": 900001, "reason": "left_view"})
	await _frames()
	_check(not state.units.has(900001) and not panel.visible, "Platzhalter wieder weg")
	main.set_process(true)

# Bildraten-Anzeige (Ctrl+Shift+B) und weiche Bewegung ueber einen ganzen Snapshot-Abstand, auch bei 5 Hz.
func _smoothness() -> void:
	var perf: Control = main.host.widget("debug_perf").panel
	_check(not perf.visible, "Bildraten-Anzeige zunaechst aus")
	await _key(KEY_B, {"ctrl": true, "shift": true})
	await _until(func(): return perf.text.contains("FPS  ·  max"), "FPS und laengstes Bild je Sekunde")
	_check(perf.visible, "Ctrl+Shift+B zeigt die Anzeige")
	_perf_apart(perf)
	await _key(KEY_B, {"ctrl": true, "shift": true})
	_check(not perf.visible, "Ctrl+Shift+B blendet sie aus")

	var clock := WorldState.new()
	for i in 30:
		clock.note_snapshot(1000 + i * 200)
	_check(absf(clock.snapshot_interval - 0.2) < 0.005, "5 Hz gemessen: %.3f s" % clock.snapshot_interval)
	clock.note_snapshot(clock.snapshot_at + 3000)
	_check(absf(clock.snapshot_interval - 0.2) < 0.005, "Pause aendert den Abstand nicht")

	var unit := {"defid": "shieldraid", "visibility": "own", "team": 0, "dir": 0.0}
	var moved := UnitView.new()
	moved.setup(unit, UnitCatalog.look(unit, view.assets), view.assets, Vector3.ZERO)
	view.add_child(moved)
	moved.move_to(Vector3(100, 0, 0), 1.0, 0.2)
	moved.animate(0.11, 0.0)
	_check(absf(moved.position.x - 50.0) < 0.5 and absf(moved.model.rotation.y - 0.5) < 0.01,
		"halber Abstand: halber Weg und halbe Drehung (%.1f, %.2f)" % [moved.position.x, moved.model.rotation.y])
	moved.animate(0.2, 0.0)
	_check(is_equal_approx(moved.position.x, 100.0) and absf(moved.model.rotation.y - 1.0) < 0.01, "Ziel erreicht")
	moved.queue_free()

# Die Bildraten-Anzeige ueberdeckt weder Minimap noch Ressourcenleiste oder Statusanzeige und bleibt im Bild.
func _perf_apart(perf: Control) -> void:
	var area := perf.get_global_rect()
	_check(Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size).encloses(area), "Anzeige im Bild: %s" % area)
	var map: Control = main.host.widget("minimap").panel
	var others := {"Minimap": map, "Ressourcen": main.host.widget("economy").panel,
		"Statusanzeige": main.hud.get_node("Chip")}
	for name in others:
		var other: Control = others[name]
		_check(other.is_visible_in_tree() and not area.intersects(other.get_global_rect()),
			"Anzeige frei von %s: %s / %s" % [name, area, other.get_global_rect()])
	# groesste Minimap (quadratische oder hohe Karte): Flaeche oben links bis 235 x 192
	_check(not area.intersects(Rect2(map.position, Vector2(235, 192))), "Anzeige frei von der groessten Minimap")

func _click_aim(point: Vector3) -> void:
	await _click(_screen_of(point))

func _queue_index(def: String) -> int:
	var queue: Array = state.units[FACTORY].get("queue", [])
	for i in queue.size():
		if queue[i]["def"] == def:
			return i
	return -1

func _queued(def: String) -> int:
	var total := 0
	for e in state.units[FACTORY].get("queue", []):
		if e["def"] == def:
			total += e["count"]
	return total

func _flat(a, b: Vector3) -> float:
	return Vector2(a[0] - b.x, a[2] - b.z).length() if a is Array else INF
