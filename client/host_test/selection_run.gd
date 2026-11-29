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
var part_done := false  # set by a part that ran to its end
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
	world.handle({"protocol_version": 8, "msg": "catalog", "units": types, "weapons": {}})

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
	for part in ["hotkeys", "leeway", "shift_adds", "auto_group"]:
		var before := checks
		var failed_before := failed
		failed = false
		part_done = false
		await call("_%s_checks" % part)
		if not part_done:
			_check(false, "part %s ran to its end" % part)
		if not failed:
			print("AUSWAHL PART %s OK: %d checks" % [part, checks - before])
		failed = failed or failed_before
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

# gui_selectkeys.lua action strings; expected sets worked out by hand from the filters.
func _hotkeys_checks() -> void:
	await _look()
	# Drop the extra units of the group checks.
	for id in world.units.keys():
		if id >= 1000:
			world.remove_unit(id)
	var Selection := Controls.Selection
	for id in UNITS:
		_unit(id, UNITS[id][0], UNITS[id][1], UNITS[id][2], UNITS[id][3])
	for id in [RAIDER, RAIDER_2, CON, COMM]:
		world.units[id].erase("group")
	var run := func(action: String, before: Array) -> void:
		world.select(before)
		controls._select_key(action)
	var unbound := ["select_all_visible", "select_landw", "selectairw", "select_visible_constructor",
		"select_same_except_builder", "select_half", "select_one", "select_idle", "select_constructor",
		"select_non_constructor", "highhealth_no_rearm_30", "lowhealth_60", "highhealth_no_rearm_60",
		"lowhealth_100", "highhealth_no_rearm_100", "uikey1", "uikey1a", "uikey1b", "uikey2a", "uikey6", "uikey7",
		"clear_selection"]
	for action in unbound:
		_check(host.keys.actions.has(action) and host.keys.specs(action).is_empty(), "%s exists unbound" % action)
	# A binding in the keys window reaches the action.
	_check(host.keys.rebind("select_all_visible", ["F9"]) == "", "bind select_all_visible")
	await _start([])
	await _key(KEY_F9)
	_expect([RAIDER, RAIDER_2, CON, SOLAR, FACTORY, COMM], "select_all_visible by key")
	host.keys.reset("select_all_visible")
	run.call("select_landw", [])
	_expect([RAIDER, RAIDER_2], "select_landw: visible armed land units without builders")
	run.call("select_visible_constructor", [])
	_expect([CON, COMM], "select_visible_constructor: mobile builders")
	run.call("selectairw", [])
	_expect([], "selectairw: no armed aircraft on screen")
	run.call("select_same_except_builder", [RAIDER, CON])
	_expect([RAIDER, RAIDER_2, FAR_RAIDER, LOW], "select_same_except_builder")
	run.call("select_constructor", [RAIDER, CON, SOLAR])
	_expect([RAIDER, SOLAR], "select_constructor removes builders")
	run.call("select_non_constructor", [RAIDER, CON, SOLAR])
	_expect([CON], "select_non_constructor keeps builders")
	run.call("select_idle", [RAIDER, CON, COMM, RAIDER_2])
	_expect([RAIDER, RAIDER_2], "select_idle removes the idle ones")
	for step in [[29, false], [30, false], [31, true]]:
		world.units[RAIDER]["hp"] = step[0] / 100.0
		run.call("highhealth_no_rearm_30", [RAIDER])
		_expect([RAIDER] if step[1] else [], "above 30 %% at %d" % step[0])
	for step in [[59, true], [60, true], [61, false]]:
		world.units[RAIDER]["hp"] = step[0] / 100.0
		run.call("lowhealth_60", [RAIDER])
		_expect([RAIDER] if step[1] else [], "up to 60 %% at %d" % step[0])
		run.call("highhealth_no_rearm_60", [RAIDER])
		_expect([] if step[1] else [RAIDER], "above 60 %% at %d" % step[0])
	for step in [[98, true], [99, true], [100, false]]:
		world.units[RAIDER]["hp"] = step[0] / 100.0
		run.call("lowhealth_100", [RAIDER])
		_expect([RAIDER] if step[1] else [], "damaged at %d" % step[0])
		run.call("highhealth_no_rearm_100", [RAIDER])
		_expect([] if step[1] else [RAIDER], "full at %d" % step[0])
	run.call("uikey1", [])
	_expect([], "uikey1: no transport, Raptor or radar aircraft")
	run.call("uikey1b", [])
	_expect([AIR], "uikey1b: name Swift")
	world.units[RAIDER_2]["group"] = 3
	run.call("uikey6", [RAIDER, SOLAR])
	_expect([RAIDER, FAR_RAIDER, LOW, SOLAR], "uikey6 appends ungrouped units of the selected types")
	world.units[RAIDER_2].erase("group")
	# SelectionKeyHandler.cpp SelectPart/SelectOne: floor of the share, from a place that moves on.
	controls.part_next = 0
	var five := [RAIDER, RAIDER_2, CON, SOLAR, COMM]
	five.sort()
	run.call("select_half", five)
	_expect(five.slice(0, 2), "select_half: floor of five halves")
	var got := Selection.apply("select_half", five, five, 4)
	_check(got == {"select": [five[4], five[0]], "next": 6}, "select_half wraps %s" % [got])
	run.call("select_half", [RAIDER])
	_expect([], "select_half of one unit selects nothing")
	controls.part_next = 0
	run.call("select_one", five)
	_expect([five[1]], "select_one takes the next place")
	run.call("select_one", five)
	_expect([five[2]], "select_one moves on")
	got = Selection.apply("select_one", five, five, 4)
	_check(got == {"select": [five[0]], "next": 0}, "select_one wraps %s" % [got])
	run.call("clear_selection", five)
	_expect([], "clear_selection")
	await _filter_checks()
	part_done = true

# Probe units for the select keys: name -> [flags, display name]. Flags: c builder, s building, t transport,
# a aircraft, w armed, r radar. "<name>_far" is a second unit of the type outside the picture. Each condition of
# a key has a probe that fails it alone (some combinations do not exist in the game).
const PROBES := {
	"bomber": ["aw", "Phoenix"], "air_plain": ["a", "Owl"], "air_con": ["caw", "Wasp"],
	"air_static": ["saw", "Pylon"], "air_trans": ["taw", "Valkyrie"], "swift": ["awr", "Swift"],
	"radar_con": ["cawr", "Beholder"], "radar_static": ["sawr", "Mast"], "radar_trans": ["tawr", "Hercules"],
	"radar_land": ["wr", "Scout"], "trans": ["ta", "Charon"], "trans_con": ["cta", "Lifter"],
	"trans_static": ["sta", "Dock"], "trans_land": ["t", "Hauler"], "raptor_air": ["aw", "Raptor Roc"],
	"tank": ["w", "Reaver"], "truck": ["", "Truck"], "land_con": ["cw", "Welder"], "turret": ["sw", "Lotus"],
	"factory": ["cs", "Plant"], "con": ["c", "Mason"], "athena": ["ca", "Athena"], "tbird": ["aw", "Thunderbird"],
	"raptor": ["", "Raptor"],
}
const FAR := ["bomber", "tank", "con", "swift", "athena", "tbird", "raptor", "trans"]

# Every filter key against the probes; the expected names are worked out by hand from gui_selectkeys.lua.
func _filter_checks() -> void:
	await _look()
	for id in world.units.keys():
		world.remove_unit(id)
	var types := {}
	for name in PROBES:
		var flags: String = PROBES[name][0]
		types[name] = {"human": PROBES[name][1], "mobile": not "s" in flags, "builder": "c" in flags,
			"transport": "t" in flags, "aircraft": "a" in flags, "weapons": ["gun"] if "w" in flags else [],
			"sensors": {"radar": 800} if "r" in flags else {}}
	world.handle({"protocol_version": 8, "msg": "catalog", "units": types, "weapons": {}})
	var ids := {}
	var fields := {"tank": {"hp": 0.3, "idle": true}, "truck": {"hp": 0.31}, "con": {"hp": 0.2, "idle": true},
		"athena": {"idle": true}, "bomber": {"hp": 0.1}, "tank_far": {"group": 3}, "turret": {"group": 5}}
	var spot := 0
	for name in PROBES:
		ids[name] = 200 + spot
		_unit(ids[name], name, Vector2(2850 + spot % 6 * 60, 1880 + spot / 6 * 60), "own", fields.get(name, {}))
		spot += 1
	var near := ids.values()
	for name in FAR:
		ids[name + "_far"] = 300 + ids.size()
		_unit(ids[name + "_far"], name, Vector2(500 + ids.size() * 20, 600), "own", fields.get(name + "_far", {}))
	await _frames(8)
	var on_screen := view.own_in_rect(Rect2(Vector2.ZERO, root.get_visible_rect().size), false)
	on_screen.sort()
	near.sort()
	_check(on_screen == near, "probes on and off screen %s" % [on_screen])
	var all := " ".join(ids.keys())
	var visible := " ".join(PROBES.keys())
	var health := "tank truck con turret"
	# action -> [selection before, expected selection]
	var cases := {
		"select_all": ["", all],
		"lowhealth_30": ["tank truck con", "tank con"],
		"uikey3": ["", "bomber bomber_far air_plain air_trans swift swift_far radar_trans radar_land trans "
			+ "trans_land trans_far raptor_air tank tank_far truck tbird tbird_far raptor raptor_far"],
		"uikey2": ["", "raptor_air raptor raptor_far"],
		"select_nonidle": ["tank truck con", "tank con"],
		"uikey4": ["", "swift swift_far"],
		"uikey5": ["", "air_trans radar_trans trans trans_far"],
		"select_vissame": ["tank con_far", "tank con"],
		"select_same": ["tank con_far", "tank tank_far con con_far"],
		"select_all_visible": ["", visible],
		"select_landw": ["", "radar_land tank"],
		"selectairw": ["", "bomber air_con swift radar_con raptor_air tbird"],
		"select_visible_constructor": ["", "air_con radar_con trans_con land_con con athena"],
		"select_same_except_builder": ["tank con", "tank tank_far"],
		"select_half": ["tank truck con turret", "tank truck"],
		"select_one": ["tank truck con turret", "truck"],
		"select_idle": ["tank truck con", "truck"],
		"select_constructor": ["tank con turret", "tank turret"],
		"select_non_constructor": ["tank con turret", "con"],
		"highhealth_no_rearm_30": [health, "truck turret"],
		"lowhealth_60": [health, "tank truck con"],
		"highhealth_no_rearm_60": [health, "turret"],
		"lowhealth_100": [health, "tank truck con"],
		"highhealth_no_rearm_100": [health, "turret"],
		"uikey1": ["", "bomber bomber_far tbird tbird_far"],
		"uikey1a": ["", "athena athena_far"],
		"uikey1b": ["", "swift swift_far"],
		"uikey2a": ["", "tbird tbird_far"],
		"uikey6": ["turret tank con", "turret tank con con_far"],
		"uikey7": ["", "athena athena_far"],
		"clear_selection": ["tank con", ""],
	}
	var keys := Controls.Selection.FILTER_KEYS.keys()
	var covered := cases.keys()
	keys.sort()
	covered.sort()
	_check(keys == covered, "a case for every filter key")
	var of := func(names: String): return Array(names.split(" ", false)).map(func(n): return ids[n])
	for action in cases:
		controls.part_next = 0
		world.select(of.call(cases[action][0]))
		controls._select_key(action)
		_expect(of.call(cases[action][1]), "filter " + action)
	for id in ids.values():
		world.remove_unit(id)
	_catalog()
	for id in UNITS:
		_unit(id, UNITS[id][0], UNITS[id][1], UNITS[id][2], UNITS[id][3])
	await _frames(8)

# gui_selection_modkeys.lua leeway_time and leeway_distance.
func _leeway_checks() -> void:
	controls.use_settings(host.settings)
	await _look()
	await _start([])
	var at := _at(CON)
	var to := at + Vector2(40, -90)
	_check(controls.option("leeway_time") == 0.15 and controls.option("leeway_distance") == 150.0, "leeway defaults")
	var released := func(age: int, offset: Vector2) -> int:
		controls.press_unit = CON
		controls.press_at = to - offset
		controls.press_ms = Time.get_ticks_msec() - age
		return controls._leeway_unit(to)
	_check(view.pick_own(to) != CON, "release beside the unit")
	_check(released.call(0, Vector2(0, 149)) == CON and released.call(0, Vector2(0, 150)) == -1, "distance limit")
	_check(released.call(400, Vector2(0, 9)) == -1, "time limit")
	_check(controls.settings.set_value(controls.SETTINGS_ID, "leeway_time", 1.0) == "", "set leeway_time")
	_check(released.call(400, Vector2(0, 9)) == CON, "longer leeway time")
	controls.settings.set_value(controls.SETTINGS_ID, "leeway_distance", 5.0)
	_check(released.call(0, Vector2(0, 9)) == -1, "shorter leeway distance")
	controls.settings.set_value(controls.SETTINGS_ID, "leeway_distance", 150.0)
	controls.settings.set_value(controls.SETTINGS_ID, "leeway_time", 0.0)
	_check(released.call(0, Vector2.ZERO) == -1, "leeway off")
	controls.settings.reset(controls.SETTINGS_ID, "leeway_time")
	part_done = true

# gui_group_recall_fix.lua "shift_adds".
func _shift_adds_checks() -> void:
	await _look()
	for id in world.own_units():
		world.units[id].erase("group")
	world.set_group([SOLAR], 4, false)
	await _start([RAIDER])
	await _press(KEY_4, "s")
	_expect([RAIDER, SOLAR], "off: Shift+4 only appends the group to the selection")
	_check(_group_messages().is_empty() and _members(4) == [SOLAR], "off: group unchanged")
	_check(controls.settings.set_value(controls.SETTINGS_ID, "shift_adds", true) == "", "set shift_adds")
	await _start([RAIDER])
	await _press(KEY_4, "s")
	_check(_group_messages() == [[4, true, [RAIDER]]] and _members(4) == [RAIDER, SOLAR], "on: selection joins")
	_expect([RAIDER, SOLAR], "on: and the group is selected too")
	await _start([])
	await _press(KEY_4, "s")
	_check(_group_messages().is_empty(), "no selection: nothing sent")
	controls.settings.reset(controls.SETTINGS_ID, "shift_adds")
	part_done = true

# unit_auto_group.lua.
func _auto_group_checks() -> void:
	await _look()
	for id in world.own_units():
		world.units[id].erase("group")
	var widget: Node = host.widget("auto_group")
	_check(widget != null, "auto_group runs")
	if widget == null:
		return
	widget.types.clear()
	var make := func(id: int, defid: String, extra := {}) -> void:
		_unit(id, defid, Vector2(2700, 2000), "own", extra)
	await _start([])
	await _press(KEY_5, "a")
	_check(_group_messages().is_empty() and widget.types.is_empty(), "no selection: nothing")
	await _start([RAIDER, SOLAR])
	await _press(KEY_5, "a")
	_check(_group_messages() == [[5, true, [RAIDER, SOLAR]]], "Alt+5 %s" % [_group_messages()])
	_expect([RAIDER, SOLAR], "Alt+5 keeps the selection")
	sent.clear()
	make.call(101, "raider")
	_check(_group_messages() == [[5, true, [101]]], "unit that appears finished joins %s" % [_group_messages()])
	sent.clear()
	make.call(102, "con")
	_check(_group_messages().is_empty(), "type without a group stays")
	make.call(103, "raider", {"build": 0.5})
	make.call(103, "raider", {"build": 0.9})
	_check(_group_messages().is_empty(), "under construction")
	make.call(103, "raider")
	_check(_group_messages().is_empty(), "mobile unit waits until idle")
	make.call(103, "raider", {"idle": true})
	_check(_group_messages() == [[5, true, [103]]], "first idle %s" % [_group_messages()])
	sent.clear()
	world.units[103].erase("group")
	make.call(103, "raider", {"idle": true})
	_check(_group_messages().is_empty(), "joins only once")
	make.call(104, "solar", {"build": 0.5})
	make.call(104, "solar")
	_check(_group_messages() == [[5, true, [104]]], "building joins when finished %s" % [_group_messages()])
	sent.clear()
	make.call(105, "raider", {"build": 0.5})
	make.call(105, "raider", {"group": 2})
	make.call(105, "raider", {"group": 2, "idle": true})
	_check(_group_messages().is_empty(), "a unit with a group keeps it")
	_check(host.settings.set_value("auto_group", "immediate", true) == "", "set immediate")
	make.call(106, "raider", {"build": 0.5})
	make.call(106, "raider")
	_check(_group_messages() == [[5, true, [106]]], "immediate %s" % [_group_messages()])
	host.settings.reset("auto_group", "immediate")
	await _start([RAIDER])
	await _press(KEY_QUOTELEFT, "a")
	_check(_group_messages() == [[-1, false, [RAIDER]]] and widget.types == {"solar": 5}, "Alt+` %s" % [widget.types])
	sent.clear()
	make.call(107, "raider")
	_check(_group_messages().is_empty(), "removed type stays out")
	host.settings.set_value("auto_group", "add_all", true)
	await _start([CON])
	await _press(KEY_6, "a")
	var cons := world.own_units().filter(func(id): return world.units[id]["defid"] == "con")
	_check(_members(6) == cons and cons.size() > 1, "add_all: all of the type join %s" % [_members(6)])
	_expect(cons, "add_all selects them")
	host.settings.reset("auto_group", "add_all")
	await _start([RAIDER, CON])
	await _press(KEY_7, "a")
	await _start([RAIDER, CON])
	_motion(_at(CON))
	await _press(KEY_QUOTELEFT, "c")
	_expect([CON], "Ctrl+`: nearest to the pointer selected alone")
	_check(_group_messages() == [[-1, false, [CON]]] and _members(7) == [RAIDER], "Ctrl+` %s" % [_group_messages()])
	world.spectator = true
	await _start([RAIDER])
	await _press(KEY_8, "a")
	_check(not widget.types.values().has(8), "spectator: no effect")
	world.spectator = false
	_given_checks(widget)
	part_done = true

# unit_auto_group.lua UnitGiven: a known unit of an ally or enemy that turns own.
func _given_checks(widget: Node) -> void:
	widget.types = {"raider": 4}
	var set_unit := func(id: int, owner: String, extra := {}) -> void:
		_unit(id, "raider", Vector2(2700, 2000), owner, extra)
	var joined := func(id: int, text: String) -> void:
		_check(_group_messages() == [[4, true, [id]]], "%s %s" % [text, _group_messages()])
		sent.clear()
	var quiet := func(text: String) -> void:
		_check(_group_messages().is_empty(), "%s %s" % [text, _group_messages()])
		sent.clear()
	for entry in [[110, "ally", {"idle": true}], [111, "enemy", {}], [112, "ally", {"build": 0.5}]]:
		sent.clear()
		set_unit.call(entry[0], entry[1], entry[2])
		quiet.call("%s unit stays out" % entry[1])
		set_unit.call(entry[0], "own", entry[2])
		joined.call(entry[0], "%s unit turned own joins at once %s" % [entry[1], entry[2]])
	world.units[110].erase("group")
	set_unit.call(110, "own", {"idle": true})
	quiet.call("a given unit joins only once")
	set_unit.call(110, "ally")
	set_unit.call(110, "own")
	joined.call(110, "given back joins again")
	set_unit.call(113, "ally")
	set_unit.call(113, "own", {"group": 2})
	quiet.call("a given unit with a group keeps it")
	# Unfinished and without a group yet: joins when finished and idle like a unit of the own factory.
	widget.types.clear()
	set_unit.call(114, "ally", {"build": 0.5})
	set_unit.call(114, "own", {"build": 0.6})
	widget.types = {"raider": 4}
	set_unit.call(114, "own")
	quiet.call("given nanoframe, finished: waits until idle")
	set_unit.call(114, "own", {"idle": true})
	joined.call(114, "given nanoframe joins when idle")
	# Lost while waiting, then returned finished: joins at once.
	set_unit.call(115, "own", {"build": 0.5})
	set_unit.call(115, "own")
	set_unit.call(115, "enemy")
	quiet.call("a captured waiting unit leaves")
	set_unit.call(115, "own")
	joined.call(115, "recaptured joins at once")
	# Units already own when the widget starts are not taken for given ones.
	world.units[115].erase("group")
	host.stop("auto_group")
	_check(host.start("auto_group"), "auto_group restarts")
	host.widget("auto_group").types = {"raider": 4}
	set_unit.call(115, "own", {"idle": true})
	quiet.call("a unit own since before the start stays")
