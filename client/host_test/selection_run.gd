extends SceneTree
# Auswahl und Kontrollgruppen wie Zero-K mit echtem Zustand, Weltbild, Eingabe und Tastenbelegung, ohne Bridge
# (tests/test_selection.py): godot --headless --path client --script res://host_test/selection_run.gd
# Maus- und Tastenereignisse gehen durch das Fenster, gesendete Nachrichten werden aufgefangen. Quellen: Zero-K
# v1.14.10.3 (LuaUI/Widgets, LuaUI/Configs) und Recoil rts/Game.

const Host := preload("res://widgets/host/host.gd")
const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const Commands := preload("res://state/commands.gd")
const Controls := preload("res://input/controls.gd")
const MacCtrl := preload("res://input/mac_ctrl.gd")
const SIZE := Vector2(6144, 4096)
const MIDDLE := Vector2(3000, 2000)  # Blickpunkt der Mauspruefungen
const RAIDER := 1     # Rang 3
const RAIDER_2 := 2
const CON := 3        # mobiler Bauer, Rang 2
const SOLAR := 4      # Gebaeude, Rang 1
const FACTORY := 5    # Rang 2, Bauer und Fabrik
const COMM := 6       # Commander, Rang 3
const FAR_RAIDER := 7 # ausserhalb des Bildes
const FAR_CON := 8
const AIR := 9        # Flugzeug mit Waffe und Radar
const CARRIER := 10   # fliegender Transporter ohne Waffe
const RAPTOR := 11
const NANO := 12      # staticrearm: Bauer, der nie als untaetig zaehlt
const ENEMY := 13
const COMM_2 := 14
const LOW := 15       # Raider mit genau 30 % Leben
# id -> [Typ, Ort, Sicht, Felder]
const UNITS := {
	RAIDER: ["raider", Vector2(2900, 2000), "own", {}], RAIDER_2: ["raider", Vector2(3100, 2000), "own", {}],
	CON: ["con", Vector2(2900, 2150), "own", {"idle": true}], SOLAR: ["solar", Vector2(3100, 2150), "own", {}],
	FACTORY: ["factory", Vector2(2900, 1800), "own", {"idle": true}],
	COMM: ["comm", Vector2(3100, 1800), "own", {"idle": true}],
	FAR_RAIDER: ["raider", Vector2(600, 600), "own", {}], FAR_CON: ["con", Vector2(5400, 3500), "own", {"idle": true}],
	AIR: ["air", Vector2(600, 3500), "own", {}], CARRIER: ["carrier", Vector2(900, 3500), "own", {}],
	RAPTOR: ["raptor", Vector2(1200, 3500), "own", {}], NANO: ["staticrearm", Vector2(1500, 3500), "own", {"idle": true}],
	ENEMY: ["raider", Vector2(3300, 2000), "enemy", {}], COMM_2: ["comm", Vector2(5400, 600), "own", {}],
	LOW: ["raider", Vector2(5000, 2000), "own", {"hp": 0.3}],
}

var checks := 0
var failed := false
var finished := false
var sent: Array = []
var world: WorldState
var view: WorldView
var controls: Controls
var commands: Commands
var host: Node

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	print("AUSWAHL %s: %s" % ["ok" if ok else "FAIL", text])
	failed = failed or not ok

func _frames(count := 3) -> void:
	for i in count:
		await process_frame

func _run() -> void:
	for name in ["keys.cfg", "widgets.cfg"]:
		DirAccess.remove_absolute("user://" + name)
	create_timer(120.0).timeout.connect(func(): quit(1))
	await _test()
	_check(finished, "alle Teile durchgelaufen")
	if not failed:
		print("AUSWAHL OK: %d Pruefungen" % checks)
	quit(1 if failed else 0)

func _unit(id: int, defid: String, at: Vector2, visibility: String, extra := {}) -> void:
	var raw := {"id": id, "defid": defid, "team": 1 if visibility == "enemy" else 0, "pos": [at.x, 0.0, at.y],
		"dir": 0.0, "visibility": visibility}
	raw.merge(extra)
	world.apply_unit(WorldState.parse_unit(raw))

func _setup() -> void:
	world = WorldState.new()
	view = WorldView.new()
	controls = Controls.new()
	commands = Commands.new(world)
	commands.send = func(msg):
		sent.append(msg)
		return true
	host = Host.new()
	var hud := CanvasLayer.new()
	controls.keys = host.keys
	for node in [view, controls, host, hud]:
		root.add_child(node)
	view.setup(world)
	controls.setup(world, view, commands)
	controls.add_box(hud)
	host.setup({"state": world, "controls": controls, "commands": commands, "hud": hud, "view": view, "pictures": null})
	host.load_all()
	_check(host.errors.is_empty(), "Widgets geladen: %s" % [host.errors])
	host.stop("build_menu")  # braucht Einheitenbilder, die dieser Lauf nicht hat
	for node in [hud, controls, view]:
		host.tree_exited.connect(node.queue_free)

func _catalog() -> void:
	var mobile := {"mobile": true, "orders": ["move", "stop"]}
	var types := {
		"raider": mobile.merged({"human": "Bandit", "weapons": ["laser"], "rank": 3}),
		"con": mobile.merged({"human": "Convict", "builder": true, "rank": 2}),
		"comm": mobile.merged({"human": "Strike Trainer", "builder": true, "commander": true, "weapons": ["laser"],
			"rank": 3}),
		"air": mobile.merged({"human": "Swift", "aircraft": true, "weapons": ["laser"], "sensors": {"radar": 800},
			"rank": 3}),
		"carrier": mobile.merged({"human": "Charon", "aircraft": true, "transport": true, "rank": 3}),
		"raptor": mobile.merged({"human": "Raptor", "weapons": ["claw"], "rank": 3}),
		"solar": {"human": "Solar Collector", "rank": 1},
		"factory": {"human": "Shieldbot Factory", "builder": true, "factory": true, "rank": 2},
		"staticrearm": {"human": "Airpad", "builder": true, "rank": 1}}
	world.handle({"protocol_version": 6, "msg": "catalog", "units": types, "weapons": {}})

# ---- Eingaben

func _mods(e: InputEventWithModifiers, mods: String) -> void:
	e.ctrl_pressed = "c" in mods
	e.shift_pressed = "s" in mods
	e.alt_pressed = "a" in mods
	e.meta_pressed = "m" in mods

func _mouse(at: Vector2, down: bool, mods := "", double := false, button := MOUSE_BUTTON_LEFT) -> void:
	var e := InputEventMouseButton.new()
	e.position = at
	e.global_position = at
	e.button_index = button
	e.button_mask = (1 << (button - 1)) if down else 0
	e.pressed = down
	e.double_click = double
	_mods(e, mods)
	root.push_input(e, true)

func _motion(at: Vector2, mask := 0) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.global_position = at
	e.button_mask = mask
	root.push_input(e, true)

func _key(code: Key, mods := "") -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = down
		_mods(e, mods)
		root.push_input(e, true)
	await _frames()

func _look(at := MIDDLE, distance := 900.0) -> void:
	controls.follow_start = false
	view.camera.place(view.ground(Vector3(at.x, 0, at.y)), distance, 0.0, 70.0)
	await _frames()

func _at(id: int) -> Vector2:
	var v: Node3D = view.views[id]
	return view.camera.unproject_position(v.position + Vector3(0, v.radius * 0.5, 0))

func _free_ground() -> Vector2:
	return view.camera.unproject_position(view.ground(Vector3(2700, 0, 2000)))

func _selected() -> Array:
	var list := world.selected.duplicate()
	list.sort()
	return list

func _start(ids: Array) -> void:
	world.select(ids)
	await _frames()

func _expect(ids: Array, text: String) -> void:
	var want := ids.duplicate()
	want.sort()
	_check(_selected() == want, "%s: erwartet %s, gewaehlt %s" % [text, want, _selected()])

func _click(target, mods := "", before = null) -> void:
	if before != null:
		await _start(before)
	var at: Vector2 = _at(target) if target is int else target
	_motion(at)
	_mouse(at, true, mods)
	_mouse(at, false, mods)
	await _frames()

func _double(target: int, mods := "", before := []) -> void:
	await _start(before)
	var at := _at(target)
	_mouse(at, true, mods)
	_mouse(at, false, mods)
	_mouse(at, true, mods, true)
	_mouse(at, false, mods)
	await _frames()

# Rahmen um die Bildschirmpunkte der Einheiten, Start auf freiem Boden.
func _box(ids: Array, mods := "", before := []) -> void:
	await _start(before)
	var rect := Rect2(_at(ids[0]), Vector2.ZERO)
	for id in ids:
		rect = rect.expand(_at(id))
	rect = rect.grow(12.0)
	_motion(rect.position)
	_mouse(rect.position, true, mods)
	_motion(rect.end, MOUSE_BUTTON_MASK_LEFT)
	_mouse(rect.end, false, mods)
	await _frames()

# ---- Pruefungen

func _test() -> void:
	_setup()
	await _frames()
	world.set_map(SIZE, "Pruefkarte")
	_catalog()
	for id in UNITS:
		_unit(id, UNITS[id][0], UNITS[id][1], UNITS[id][2], UNITS[id][3])
	world.phase = "running"
	world.game_changed.emit()
	await _frames(8)
	await _look()
	var on_screen := view.own_in_rect(Rect2(Vector2.ZERO, root.get_visible_rect().size), false)
	on_screen.sort()
	_check(on_screen == [RAIDER, RAIDER_2, CON, SOLAR, FACTORY, COMM], "Ausschnitt der Mauspruefungen %s" % [on_screen])
	_check(view.pick_own(_free_ground()) == -1, "freier Boden ist frei")
	_rank_checks()
	await _click_checks()
	await _box_checks()
	await _double_checks()
	await _mac_checks()
	await _key_checks()
	await _builder_checks()
	await _context_checks()
	await _group_checks()
	host.free()
	await _frames()
	finished = true

# Configs/selection_rank.lua:6-18 ohne Feld rank der Bridge.
func _rank_checks() -> void:
	var Selection := Controls.Selection
	var type := func(mobile, builder, factory, commander := false):
		return {"mobile": mobile, "builder": builder, "factory": factory, "commander": commander}
	var got := [Selection.rank(type.call(false, false, false)), Selection.rank(type.call(false, true, false)),
		Selection.rank(type.call(true, true, false)), Selection.rank(type.call(false, true, true)),
		Selection.rank(type.call(true, true, false, true)), Selection.rank(type.call(true, false, false)),
		Selection.rank({}), Selection.rank({"rank": 0, "mobile": true})]
	_check(got == [1, 1, 2, 2, 3, 3, 3, 0], "Raenge ohne und mit Feld %s" % [got])
	_check(world.catalog.info("air")["radar"] and world.catalog.info("air")["armed"]
		and not world.catalog.info("carrier")["armed"] and not world.catalog.info("raider")["radar"],
		"Waffen und Radar aus dem Katalog")

# Widgets/gui_selection_modkeys.lua:127-158.
func _click_checks() -> void:
	await _click(CON, "", [RAIDER, SOLAR])
	_expect([CON], "Klick waehlt nur die Einheit")
	await _click(CON, "s", [RAIDER])
	_expect([RAIDER, CON], "Shift-Klick nimmt dazu, auch anderen Rang")
	await _click(RAIDER, "s", [RAIDER, CON, SOLAR])
	_expect([CON, SOLAR], "Shift-Klick auf Gewaehlte waehlt ab (reine Abwahl ohne Rangfilter)")
	await _click(RAIDER, "c", [CON])
	_expect([RAIDER, RAIDER_2], "Ctrl-Klick: alle des Typs im Bild")
	await _click(RAIDER, "cs", [CON])
	_expect([CON, RAIDER, RAIDER_2], "Ctrl+Shift-Klick: Typ im Bild dazu")
	await _click(RAIDER, "cs", [CON, RAIDER, RAIDER_2, FAR_RAIDER])
	_expect([CON, FAR_RAIDER], "Ctrl+Shift-Klick auf Gewaehlte: Typ im Bild abwaehlen")
	await _click(_free_ground(), "", [CON])
	_expect([], "Klick ins Leere waehlt ab")
	for mods in ["s", "c"]:
		await _click(_free_ground(), mods, [CON])
		_expect([CON], "Klick ins Leere mit %s behaelt" % mods)
	await _click(RAIDER, "a", [CON])
	_expect([RAIDER], "Alt-Klick auf eine Einheit waehlt sie")
	await _click(ENEMY, "", [CON])
	_expect([], "Gegner ist nicht waehlbar")
	# Kurzer Zug ab einer Einheit bleibt ein Klick (gui_selection_modkeys.lua "leeway").
	await _start([])
	var at := _at(CON)
	_mouse(at, true)
	_motion(at + Vector2(40, -90), MOUSE_BUTTON_MASK_LEFT)
	_mouse(at + Vector2(40, -90), false)
	await _frames()
	_expect([CON], "schneller kurzer Zug ab einer Einheit")
	await _start([])
	_mouse(at, true)
	_motion(at + Vector2(40, -90), MOUSE_BUTTON_MASK_LEFT)
	controls.press_ms -= 1000  # langsam gezogen
	_mouse(at + Vector2(40, -90), false)
	await _frames()
	_check(view.pick_own(at + Vector2(40, -90)) != CON, "Zugende liegt neben der Einheit")
	_expect([], "langsamer Zug ab einer Einheit ist ein Rahmen")

# Rahmen (Engine) mit Rangfilter (gui_selection_hierarchy.lua:315-422).
func _box_checks() -> void:
	var all := [RAIDER, RAIDER_2, CON, SOLAR, FACTORY, COMM]
	await _box(all)
	_expect([RAIDER, RAIDER_2, COMM], "Rahmen: nur der hoechste Rang")
	await _box([CON, SOLAR])
	_expect([CON], "Rahmen ueber Bauer und Gebaeude: der Bauer")
	await _box(all, "a")
	_expect([CON, FACTORY], "Alt-Rahmen: Rang 3 zaehlt nicht")
	await _box(all, "c")
	_expect(all, "Ctrl-Rahmen: ab Rang 1 alle gleich")
	await _box(all, "s")
	_expect(all, "Shift-Rahmen: alle Raenge")
	await _box([CON, SOLAR], "s", [RAIDER])
	_expect([RAIDER, CON, SOLAR], "Shift-Rahmen haengt an")
	await _box([RAIDER, CON], "c", [RAIDER, FAR_RAIDER])
	_expect([FAR_RAIDER, CON], "Ctrl-Rahmen: Gewaehlte im Rahmen abwaehlen, uebrige dazu")
	await _box([RAIDER, CON], "c", [RAIDER, CON, SOLAR])
	_expect([SOLAR], "Ctrl-Rahmen nur ueber Gewaehlte waehlt ab")
	await _start([CON])
	var at := _free_ground()
	for mods in ["", "s"]:
		await _start([CON])
		_mouse(at, true, mods)
		_motion(at + Vector2(30, 30), MOUSE_BUTTON_MASK_LEFT)
		_mouse(at + Vector2(30, 30), false, mods)
		await _frames()
		_expect([] if mods == "" else [CON], "leerer Rahmen '%s'" % mods)

# Engine SelectedUnitsHandler.cpp HandleSingleUnitClickSelection.
func _double_checks() -> void:
	await _double(RAIDER, "", [CON])
	_expect([RAIDER, RAIDER_2], "Doppelklick: Typ im Bild")
	await _double(RAIDER, "c")
	_expect([RAIDER, RAIDER_2, FAR_RAIDER, LOW], "Ctrl-Doppelklick: Typ auf der Karte")
	await _double(RAIDER, "s", [CON])
	_expect([CON, RAIDER, RAIDER_2], "Shift-Doppelklick behaelt die Auswahl")

# input/mac_ctrl.gd: Godot meldet unter macOS Ctrl-Klick als rechte Taste.
func _mac_checks() -> void:
	var mac := MacCtrl.new()
	var button := func(index, down, ctrl):
		var e := InputEventMouseButton.new()
		e.button_index = index
		e.pressed = down
		e.ctrl_pressed = ctrl
		e.button_mask = (1 << (index - 1)) if down else 0
		mac.adapt(e)
		return [e.button_index, e.button_mask, e.ctrl_pressed]
	var move := func(mask):
		var e := InputEventMouseMotion.new()
		e.button_mask = mask
		mac.adapt(e)
		return e.button_mask
	var left := MOUSE_BUTTON_LEFT
	var right := MOUSE_BUTTON_RIGHT
	_check(button.call(right, true, true) == [left, MOUSE_BUTTON_MASK_LEFT, true], "Mac: Ctrl-Druck wird links")
	_check(move.call(MOUSE_BUTTON_MASK_RIGHT) == MOUSE_BUTTON_MASK_LEFT, "Mac: Zug dabei links")
	_check(button.call(right, false, false) == [left, 0, false], "Mac: Loslassen links, auch ohne Ctrl")
	_check(move.call(MOUSE_BUTTON_MASK_RIGHT) == MOUSE_BUTTON_MASK_RIGHT, "Mac: danach unveraendert")
	_check(button.call(right, true, false) == [right, MOUSE_BUTTON_MASK_RIGHT, false], "Mac: Rechtsklick bleibt")
	_check(button.call(right, false, true) == [right, 0, true], "Mac: Ctrl erst beim Loslassen aendert nichts")
	_check(button.call(left, true, true) == [left, MOUSE_BUTTON_MASK_LEFT, true], "Mac: linke Taste bleibt")
	# Durch das Fenster: das Signal kommt vor der Verteilung desselben Ereignisses.
	root.window_input.connect(mac.adapt)
	await _look()
	await _start([CON])
	sent.clear()
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = root.get_final_transform() * _at(RAIDER)
		e.global_position = e.position
		e.button_index = MOUSE_BUTTON_RIGHT
		e.button_mask = MOUSE_BUTTON_MASK_RIGHT if down else 0
		e.pressed = down
		e.ctrl_pressed = true
		Input.parse_input_event(e)
		Input.flush_buffered_events()
	await _frames()
	root.window_input.disconnect(mac.adapt)
	_expect([RAIDER, RAIDER_2], "Mac: Ctrl-Klick durch das Fenster waehlt den Typ")
	_check(sent.all(func(m): return m["msg"] != "command"), "Mac: kein Befehl %s" % [sent])

# Configs/zk_keys.lua:173-183 mit Engine UI/SelectionKeyHandler.cpp; erwartete Mengen aus den Filtern von Hand.
func _key_checks() -> void:
	await _look()
	var own := UNITS.keys().filter(func(id): return id != ENEMY)
	var keys := {"select_all": "Ctrl+A", "lowhealth_30": "Ctrl+E", "uikey3": "Ctrl+F", "uikey2": "Ctrl+G",
		"select_nonidle": "Ctrl+I", "uikey4": "Ctrl+S", "uikey5": "Ctrl+T", "select_vissame": "Ctrl+X",
		"select_same": "Ctrl+Z", "selectcomm": "Ctrl+C", "selectidlecon_all": "Ctrl+B", "selectidlecon": "Any+Z",
		"groupclear": "Shift+Q", "group0": "Any+0", "group9": "Any+9"}
	for action in keys:
		_check(host.keys.specs(action) == [keys[action]], "Belegung %s %s" % [action, host.keys.specs(action)])
	await _start([])
	await _key(KEY_A, "c")
	_expect(own, "select_all")
	await _key(KEY_F, "c")
	_expect([RAIDER, RAIDER_2, FAR_RAIDER, AIR, CARRIER, RAPTOR, LOW], "uikey3: keine Bauer und Gebaeude")
	await _key(KEY_G, "c")
	_expect([RAPTOR], "uikey2: Name enthaelt Raptor")
	await _key(KEY_S, "c")
	_expect([AIR], "uikey4: bewaffnet beweglich, Flugzeug mit Radar, kein Transporter")
	await _key(KEY_T, "c")
	_expect([CARRIER], "uikey5: fliegende Transporter")
	await _start([RAIDER, CON])
	await _key(KEY_Z, "c")
	_expect([RAIDER, RAIDER_2, FAR_RAIDER, LOW, CON, FAR_CON], "select_same: Typen der Auswahl auf der Karte")
	await _start([RAIDER, CON])
	await _key(KEY_X, "c")
	_expect([RAIDER, RAIDER_2, CON], "select_vissame: Typen der Auswahl im Bild")
	await _start([RAIDER, LOW])
	await _key(KEY_E, "c")
	_expect([LOW], "lowhealth_30: nur Auswahl bis 30 % Leben")
	await _start([RAIDER, CON, COMM, RAIDER_2])
	await _key(KEY_I, "c")
	_expect([CON, COMM], "select_nonidle (PrevSelection+_Idle): die untaetigen der Auswahl")
	await _start([])
	await _key(KEY_X, "c")
	_expect([], "select_vissame ohne Auswahl")

# Widgets/gui_chili_core_selector.lua:138-142, 456-590.
func _builder_checks() -> void:
	await _look()
	await _start([RAIDER])
	await _key(KEY_B, "c")
	_expect([CON, COMM, FAR_CON], "alle untaetigen Bauer: ohne Fabrik und staticrearm")
	await _start([RAIDER])
	await _key(KEY_B, "cs")
	_expect([RAIDER], "Ctrl+Shift+B ist nicht belegt")
	await _start([])
	var seen := []
	for i in 4:
		await _key(KEY_Z)
		seen.append_array(world.selected)
	_check(seen == [CON, COMM, FAR_CON, CON], "selectidlecon reihum %s" % [seen])
	await _look()
	_motion(_at(COMM))
	await _start([RAIDER])
	await _key(KEY_Z, "s")
	_expect([RAIDER, COMM], "Shift+Z: der dem Zeiger naechste untaetige dazu")
	await _key(KEY_Z, "s")
	_check(world.selected.size() == 3 and CON in world.selected, "Shift+Z: dann der naechste nicht gewaehlte %s" % [_selected()])
	controls.comm_next = 0
	await _start([])
	await _key(KEY_C, "c")
	_expect([COMM], "selectcomm: erster Commander")
	await _key(KEY_C, "c")
	_expect([COMM_2], "selectcomm: dann der naechste")
	await _start([RAIDER])
	await _key(KEY_C, "cs")
	_expect([RAIDER], "Ctrl+Shift+C ist nicht belegt")

# widgets/host/keys.gd: eine Belegung mit genau den Zusatztasten geht "Any" vor.
func _context_checks() -> void:
	var event := func(code, mods):
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = true
		_mods(e, mods)
		return e
	host.keys.define("probe.any_x", ["Any+X"], "menue", false)
	host.keys.define("probe.shift_x", ["Shift+X"], "global", false)
	var cases := [[KEY_X, "c", "menue", "select_vissame"], [KEY_X, "", "menue", "probe.any_x"],
		[KEY_X, "s", "menue", "probe.any_x"], [KEY_X, "s", "platzierung", "buildspacing_dec"],
		[KEY_X, "s", "global", "probe.shift_x"], [KEY_X, "c", "platzierung", "select_vissame"], [KEY_Z, "c", "platzierung", "select_same"],
		[KEY_Z, "", "platzierung", "buildspacing_inc"], [KEY_Z, "s", "platzierung", "buildspacing_inc"],
		[KEY_Z, "", "global", "selectidlecon"], [KEY_1, "c", "global", "group1"]]
	for entry in cases:
		var got: String = host.keys.resolve(event.call(entry[0], entry[1]), entry[2])
		_check(got == entry[3], "Taste %s '%s' in %s: %s" % [OS.get_keycode_string(entry[0]), entry[1], entry[2], got])

func _group_messages() -> Array:
	return sent.filter(func(m): return m["msg"] == "group").map(func(m):
		return [m["group"], m["add"], m["units"]])

func _press(code: Key, mods := "") -> void:
	commands.burst_at = -Commands.BURST_MS
	sent.clear()
	await _key(code, mods)
	await _frames(8)

func _members(number: int) -> Array:
	var list := Controls.Groups.members(world, number)
	list.sort()
	return list

# Engine UI/Groups/GroupHandler.cpp GroupCommand mit gui_group_recall_fix.lua.
func _group_checks() -> void:
	await _look()
	await _start([RAIDER, CON, SOLAR])
	await _press(KEY_1, "c")
	_check(_group_messages() == [[1, false, [RAIDER, CON, SOLAR]]], "Ctrl+1 setzt %s" % [_group_messages()])
	_check(_members(1) == [RAIDER, CON, SOLAR], "Gruppe sofort sichtbar")
	await _start([COMM])
	await _press(KEY_1, "cs")
	_check(_group_messages() == [[1, true, [COMM]]] and _members(1) == [RAIDER, CON, SOLAR, COMM],
		"Ctrl+Shift+1 haengt an %s" % [_group_messages()])
	await _start([RAIDER_2])
	await _press(KEY_1)
	_expect([RAIDER, CON, SOLAR, COMM], "1 waehlt die Gruppe samt niedrigerem Rang")
	_check(_group_messages().is_empty(), "Auswaehlen sendet keine Gruppe")
	_check(sent.any(func(m): return m["msg"] == "select" and m["units"].size() == 4), "Auswahl gespiegelt")
	await _look(Vector2(1000, 1000))
	controls.groups.last_ms -= 500
	var before := view.camera.focus_goal
	await _press(KEY_1)
	_check(view.camera.focus_goal == before, "zweiter Druck nach ueber 0,4 s: keine Kamerafahrt")
	await _press(KEY_1)
	_check(view.camera.focus_goal != before, "zweimal schnell: Kamera zur Gruppe")
	_expect([RAIDER, CON, SOLAR, COMM], "Auswahl bleibt")
	await _start([RAIDER_2])
	await _press(KEY_1, "s")
	_expect([RAIDER_2, RAIDER, CON, SOLAR, COMM], "Shift+1 nimmt die Gruppe dazu")
	# Meta faehrt bei gewaehlter Gruppe sofort hin.
	await _look(Vector2(1000, 1000))
	await _start([SOLAR, COMM, RAIDER, CON])
	controls.groups.last_ms -= 500
	before = view.camera.focus_goal
	await _press(KEY_1, "m")
	_check(view.camera.focus_goal != before, "Meta+1 bei gewaehlter Gruppe: Kamera sofort")
	await _start([RAIDER_2])
	await _press(KEY_1, "a")
	_expect([RAIDER_2], "Alt+1 ohne Wirkung")
	_check(_group_messages().is_empty(), "Alt+1 sendet nichts")
	await _start([RAIDER_2])
	await _press(KEY_2)
	_expect([RAIDER_2], "leere Gruppe: Auswahl bleibt")
	await _start([CON, RAIDER_2])
	await _press(KEY_2, "c")
	_check(_members(2) == [RAIDER_2, CON] and _members(1) == [RAIDER, SOLAR, COMM], "eine Einheit, eine Gruppe")
	await _frames()
	var marks := {}
	await _look()
	for mark in controls.marks.marks:
		marks[mark["id"]] = mark["number"]
	_check(marks == {RAIDER: 1, SOLAR: 1, COMM: 1, RAIDER_2: 2, CON: 2}, "Gruppennummern am Bild %s" % [marks])
	await _start([RAIDER, CON, FACTORY])
	await _press(KEY_Q, "s")
	_check(_group_messages() == [[-1, false, [RAIDER, CON, FACTORY]]], "Shift+Q %s" % [_group_messages()])
	_check(_members(1) == [SOLAR, COMM] and _members(2) == [RAIDER_2], "Shift+Q loest nur die Auswahl")
	await _start([])
	await _press(KEY_1, "c")
	_check(_group_messages() == [[1, false, []]] and _members(1).is_empty(), "Ctrl+1 ohne Auswahl leert")
	await _press(KEY_Q, "s")
	_check(_group_messages().is_empty(), "Shift+Q ohne Auswahl sendet nichts")
	await _press(KEY_0, "c")
	_check(_group_messages() == [[0, false, []]], "Gruppe 0 %s" % [_group_messages()])
	# Die Engine meldet den Stand: ein Snapshot-Eintrag ersetzt die vorlaeufige Gruppe.
	_unit(RAIDER_2, "raider", UNITS[RAIDER_2][1], "own", {"group": 7})
	_check(_members(7) == [RAIDER_2] and _members(2).is_empty(), "Gruppenfeld der Bridge gilt")
	for bad in [10, -1, 1.5, "3", true]:
		_check(not WorldState.parse_unit({"id": 1, "defid": "raider", "team": 0, "pos": [0, 0, 0], "dir": 0,
			"visibility": "own", "group": bad}).has("group"), "ungueltige Gruppe %s verworfen" % [bad])
	# Mehr als 256 Einheiten: mehrere Zeilen, ab der zweiten anhaengen.
	var many := range(1000, 1300)
	for id in many:
		_unit(id, "raider", Vector2(200 + id % 50 * 20, 200), "own")
	await _start(Array(many))
	commands.burst_at = -Commands.BURST_MS
	sent.clear()
	await _key(KEY_3, "c")
	for i in 40:
		await create_timer(0.05).timeout
		commands.pump()
	var parts := sent.filter(func(m): return m["msg"] == "group")
	_check(parts.size() == 2 and parts[0]["units"] == Array(many).slice(0, 256) and not parts[0]["add"]
		and parts[1]["units"] == Array(many).slice(256) and parts[1]["add"], "300 Einheiten in zwei Zeilen")
	world.spectator = true
	await _press(KEY_4, "c")
	_check(_group_messages().is_empty() and _members(4).is_empty(), "Zuschauer: keine Gruppen")
	world.spectator = false
