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
var panel: Control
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
	panel = main.command_panel
	folder = shots
	var real: Callable = commands.send
	commands.send = func(m):
		(selects if m["msg"] == "select" else sent).append(m)
		return real.call(m)
	main.link.message.connect(func(m):
		if m.get("msg") == "catalog":
			catalog_message = m)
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
	for code in [KEY_T, KEY_X, KEY_R, KEY_A]:
		await _key(code, {"ctrl": true} if code == KEY_A else {})
		_check(controls.order == "" and sent.size() == before,
			"ohne Wirkung: %s (alte Belegung, nicht reparierfaehig, mit Ctrl)" % OS.get_keycode_string(code))
	var labels := {}
	for order in panel.order_tiles:
		labels[order] = panel.order_tiles[order].key
	_check(labels == {"move": "M", "fight": "A", "patrol": "P", "attack": "F", "stop": "S"}, "Beschriftung: %s" % labels)
	_check(panel.order_tiles["fight"].tooltip_text == "Kampfmarsch (A)", "Hinweistext nennt die Taste")
	var keys: Object = main.host.keys
	var path: String = keys.path
	keys.path = "user://keys_playtest.cfg"
	_check(keys.rebind("fight", ["T"]) == "", "umbelegen")
	await _frames()
	_check(panel.order_tiles["fight"].key == "T", "Beschriftung folgt der Belegung")
	await _key(KEY_A)
	_check(controls.order == "", "alte Taste frei")
	await _key(KEY_T)
	_check(controls.order == "fight", "neue Taste wirkt")
	await _key(KEY_ESCAPE)
	_check(keys.reset("fight") == "", "zuruecksetzen")
	await _frames()
	_check(panel.order_tiles["fight"].key == "A" and sent.size() == before and state.selected == RAIDS, "Standard wieder da")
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
	if not _check(tiles.has(name) and panel.visible, "Kachel %s vorhanden" % name):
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
	_check(main.host.errors.is_empty(), "Widgets geladen: %s" % [main.host.errors])
	_check(state.map_size == Vector2(6144, 4096) and state.map_name == "Red Comet", "Karte aus hello")
	_check(state.economy["metal"]["storage"] == 500 and main.host.widget("economy").panel.visible,
		"Ressourcenleiste")
	_check(_draw_order(["Chip", "Toast", controls.box, main.host.layer, panel]),
		"Zeichenreihenfolge: Auswahlrahmen unter den Widgets: %s" % [main.hud.get_children()])
	_check(state.units[RADAR]["defid"] == "" and not state.units[RADAR].has("hp"), "Radarkontakt ohne Typ und Leben")
	_check(state.units[COMMANDER]["hp"] > 0.8 and state.units[MEX].has("build"), "Leben und Bauzustand")
	_check(not panel.visible and not _selection().visible, "ohne Auswahl keine Menues")
	await _unknown_type()
	await _smoothness()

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
	_check(panel.order_tiles.keys() == ["move", "fight", "patrol", "attack", "stop"], "gemeinsame Befehle: %s" % [panel.order_tiles.keys()])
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
	await _tile(panel.order_tiles, "patrol")
	_check(controls.order == "patrol", "Befehlsknopf schaltet Zielwahl ein")
	await _key(KEY_ESCAPE)
	_check(controls.order == "" and state.selected == RAIDS, "Esc bricht nur die Zielwahl ab")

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
	await _tile(panel.order_tiles, "attack")
	await _click(view.camera.unproject_position(view.views[RADAR].position + Vector3(0, 18, 0)))
	_check(_last().get("type") == "attack" and _last().get("target_unit") == RADAR and controls.order == "" and not _last().has("right"),
		"Angriffsknopf auf Radarkontakt: %s" % [_last()])

	# Reparieren
	await _look(Vector3(1010, 0, 800), 700.0)
	await _click(_screen(CON))
	_check(state.selected == [CON] and panel.order_tiles.has("repair") and not panel.order_tiles.has("attack"), "Bauer gewaehlt")
	await _click(_screen(MEX), MOUSE_BUTTON_RIGHT)
	_check(_last().get("type") == "repair" and _last().get("target_unit") == MEX and _last().get("right") == true, "Rechtsklick unfertig: repair %s" % [_last()])
	await _until(func(): return not state.units[MEX].has("build"), "Mex fertig gebaut")

	# Baumenue und Platzierung
	_check(panel.tab_tiles.keys() == ["economy", "factory"] and panel.tab == "economy", "Reiter: %s" % [panel.tab_tiles.keys()])
	_check(panel.build_tiles.keys() == ["staticmex", "energysolar"], "Wirtschaft: %s" % [panel.build_tiles.keys()])
	await _shot("6-baumenue")
	await _tile(panel.build_tiles, "staticmex")
	_check(controls.placement.def == "staticmex", "Platzierung aktiv")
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
	await _until(func(): return _site("staticmex", FREE_SPOT) >= 0 and not state.units[_site("staticmex", FREE_SPOT)].has("build"),
		"Mex gebaut")
	await _look(Vector3(1010, 0, 800), 700.0)
	await _tile(panel.build_tiles, "energysolar")
	before = sent.size()
	await _click_aim(Vector3(1024, 0, 790))
	_check(not controls.placement.valid and sent.size() == before and controls.placement.active(), "belegter Platz sendet nicht")
	await _key(KEY_R)
	_check(controls.order == "repair" and not controls.placement.active(), "R repariert (ZK), dreht nicht")
	await _key(KEY_ESCAPE)
	await _tile(panel.build_tiles, "energysolar")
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
	_check(not controls.placement.active() and sent.size() == before, "Rechtsklick bricht Platzierung ab")
	await _until(func(): return accepted.has(sent.back()["id"]), "Solar angenommen")

	# Fabrik
	await _look(Vector3(1060, 0, 3220), 800.0)
	await _click(_screen(FACTORY))
	_check(state.selected == [FACTORY] and panel.tab == "units_factory" \
		and panel.build_tiles.keys() == ["shieldcon", "shieldraid", "shieldriot"], "Fabrikmenue: %s" % [panel.build_tiles.keys()])
	var queued: int = panel.build_tiles["shieldraid"].count
	# Im Bildlauf dauert alles laenger; bis hierher kann die Fabrik die Raiders schon abgearbeitet haben.
	_check((queued >= 1 or folder != "") and _queued("shieldraid") == queued, "Anzahl aus der Warteschlange: %d" % queued)
	await _tile(panel.build_tiles, "shieldriot")
	_check(_last().get("type") == "factory" and _last().get("count") == 1 and not _last().has("remove") \
		and not _last().has("target"), "Klick +1: %s" % [_last()])
	await _tile(panel.build_tiles, "shieldriot", MOUSE_BUTTON_LEFT, {"shift": true})
	_check(_last().get("count") == 5, "Shift +5")
	await _tile(panel.build_tiles, "shieldriot", MOUSE_BUTTON_LEFT, {"ctrl": true})
	_check(_last().get("count") == 20, "Ctrl +20")
	await _tile(panel.build_tiles, "shieldriot", MOUSE_BUTTON_RIGHT, {"ctrl": true})
	_check(_last().get("count") == 20 and _last().get("remove") == true, "Rechtsklick entfernt")
	await _until(func(): return _queued("shieldriot") == 6 and panel.build_tiles["shieldriot"].count == 6, "Warteschlange zeigt 6")
	await _tile(panel.build_tiles, "shieldcon", MOUSE_BUTTON_LEFT, {"alt": true})
	_check(_last().get("front") == true, "Alt reiht vorn ein")
	await _until(func(): return state.units[FACTORY].get("producing", {}).get("def") == "shieldcon" \
		and panel.build_tiles["shieldcon"].progress > 0.0, "Fortschritt aus producing")
	var info := _selection()
	var made: Dictionary = state.units[FACTORY]["producing"]
	_check(info.tiles.has(-1) and info.single.get("name") == state.catalog.human(state.units[FACTORY]["defid"]) \
		and info.tiles.has(0) and info.tiles[0].count > 0 and info.tiles[0].progress >= 0.0 and made["def"] == "shieldcon",
		"Auswahlfenster: Werte und Warteschlange der Fabrik")
	await _shot("9-fabrik")
	_check(rejected.is_empty(), "keine Ablehnung: %s" % [rejected])
	_check(sent.all(func(m): return accepted.has(m["id"]) or m == sent.back()), "alle Befehle angenommen")

	# Spielende
	await _until(func(): return state.phase == "over", "Spielende", 400.0 if folder != "" else 120.0)
	await _frames(5)
	var ending: Control = main.host.widget("game_end").panel
	_check(state.result == "won" and ending.visible and ending.title == "Sieg", "Sieg angezeigt")
	_check(ending.size == get_viewport().get_visible_rect().size, "Spielende fuellt das Bild: %s" % [ending.size])
	_check(not panel.visible, "Befehlsmenue geschlossen")
	_check(_selection().visible and _selection().position.x == panel.MARGIN,
		"ohne Befehlsmenue steht die Auswahl am linken Rand: %s" % [_selection().position])
	before = sent.size()
	await _click(Vector2(700, 200), MOUSE_BUTTON_RIGHT)
	await _key(KEY_S)
	_check(sent.size() == before, "nach Spielende keine Befehle")
	if folder != "":
		await get_tree().create_timer(1.0).timeout
		await _shot("10-spielende")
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
	_check(panel.size.x == window.UiTheme.MENU_WIDTH \
		and window.position.x == panel.position.x + panel.size.x + panel.MARGIN \
		and window.position.y + window.size.y == get_viewport().get_visible_rect().size.y - panel.MARGIN,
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
	state.handle({"protocol_version": 2, "msg": "unit_created", "unit": {"id": 900001, "defid": "unbekannt_999",
		"team": 0, "pos": [1000.0, 0.0, 3240.0], "dir": 0.0, "visibility": "own", "hp": 0.5}})
	state.select([900001])
	await _frames()
	_check(view.views.has(900001) and panel.visible and _selection().visible \
		and panel.order_tiles.keys() == ["move", "fight", "patrol", "attack", "stop"] and panel.build_tiles.is_empty(),
		"unbekannter Typ als Platzhalter bedienbar")
	state.handle({"protocol_version": 2, "msg": "unit_removed", "id": 900001, "reason": "left_view"})
	await _frames()
	_check(not state.units.has(900001) and not panel.visible, "Platzhalter wieder weg")
	main.set_process(true)

# Bildraten-Anzeige (Taste B) und weiche Bewegung ueber einen ganzen Snapshot-Abstand, auch bei 5 Hz.
func _smoothness() -> void:
	var perf: Control = main.host.widget("debug_perf").panel
	_check(not perf.visible, "Bildraten-Anzeige zunaechst aus")
	await _key(KEY_B)
	await _until(func(): return perf.text.contains("FPS  ·  max"), "FPS und laengstes Bild je Sekunde")
	_check(perf.visible, "Taste B zeigt die Anzeige")
	_perf_apart(perf)
	await _key(KEY_B)
	_check(not perf.visible, "Taste B blendet sie aus")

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

func _queued(def: String) -> int:
	var total := 0
	for e in state.units[FACTORY].get("queue", []):
		if e["def"] == def:
			total += e["count"]
	return total

func _flat(a, b: Vector3) -> float:
	return Vector2(a[0] - b.x, a[2] - b.z).length() if a is Array else INF
