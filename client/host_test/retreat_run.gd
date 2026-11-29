extends SceneTree
# Retreat zones and order options (widgets retreat and behaviour) with the real state, world view, input and
# commands, without a bridge (tests/test_retreat.py):
# godot --headless --path client --script res://host_test/retreat_run.gd
# Mouse and key events go through the window; sent commands are caught. The window is fixed at 1280x720.

const Host := preload("res://widgets/host/host.gd")
const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const Commands := preload("res://state/commands.gd")
const Controls := preload("res://input/controls.gd")
const SIZE := Vector2(6144, 4096)
const WINDOW := Vector2i(1280, 720)
const HAVEN := 10001
const RETREAT := 34223
const CON := Vector2(2000, 2000)
const GOAL := Vector2(2400, 2100)

var checks := 0
var failed := false
var finished := false  # a script error aborts without a failing check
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
	print("RETREAT %s: %s" % ["ok" if ok else "FAIL", text])
	failed = failed or not ok

func _frames(count := 3) -> void:
	for i in count:
		await process_frame

func _run() -> void:
	for name in ["keys.cfg", "widgets.cfg"]:
		DirAccess.remove_absolute("user://" + name)
	create_timer(120.0).timeout.connect(func(): quit(1))  # do not hang after a script error
	root.size = WINDOW
	await _test()
	_check(finished, "all parts ran")
	if not failed:
		print("RETREAT OK: %d checks" % checks)
	quit(1 if failed else 0)

func _setup() -> void:
	world = WorldState.new()
	view = WorldView.new()
	controls = Controls.new()
	commands = Commands.new(world)
	commands.send = func(msg):
		if msg["msg"] == "command":
			sent.append(msg)
		return true
	host = Host.new()
	var hud := CanvasLayer.new()
	controls.keys = host.keys
	for node in [view, controls, host, hud]:
		root.add_child(node)
	view.setup(world)
	controls.setup(world, view, commands)
	controls.use_settings(host.settings)
	host.setup({"state": world, "controls": controls, "commands": commands, "hud": hud, "view": view, "pictures": null})
	host.load_all()
	_check(host.errors.is_empty() and host.widget("retreat") != null and host.widget("behaviour") != null,
		"widgets loaded: %s" % [host.errors])
	host.stop("build_menu")  # needs unit pictures, which this run does not have
	for node in [hud, controls, view]:
		host.tree_exited.connect(node.queue_free)

func _hello(spectator := false, extra := {}) -> void:
	var msg := {"protocol_version": 8, "msg": "hello", "map": "Test Map", "map_size": [SIZE.x, SIZE.y],
		"my_team": -1 if spectator else 0, "my_ally_team": 0, "spectator": spectator, "teams": [
		{"id": 0, "ally_team": 0, "name": "anna"}, {"id": 1, "ally_team": 0, "name": "bert"},
		{"id": 2, "ally_team": 1, "name": "carl"}]}
	msg.merge(extra)
	world.handle(msg)

# hello, catalog and one own constructor (id 1) and a unit that cannot fight (id 2).
func _session(spectator := false, extra := {}) -> void:
	world.clear()
	_hello(spectator, extra)
	world.catalog.load_catalog({"units": {
		"con": {"mobile": true, "builder": true, "build_options": [], "orders": ["move", "fight", "patrol", "stop"]},
		"scout": {"mobile": true, "builder": false, "build_options": [], "orders": ["move", "stop"]}}})
	_game()
	for unit in [[1, "con", CON], [2, "scout", CON + Vector2(150, 0)]]:
		world.apply_unit({"id": unit[0], "defid": unit[1], "team": 0, "visibility": "own", "dir": 0.0,
			"pos": Vector3(unit[2].x, 0, unit[2].y)})
	view.camera.frame_map(SIZE)
	await _frames(20)

func _game(zones = null, radius := 160.0) -> void:
	var msg := {"protocol_version": 8, "msg": "game", "frame": 100, "phase": "running", "paused": false, "speed": 1.0}
	if zones != null:
		msg["havens"] = {"radius": radius, "zones": zones}
	world.handle(msg)

# command_descs for the selection, as the bridge sends them.
func _descs(ids: Array, retreat := true) -> void:
	var list := [{"id": HAVEN, "name": "Retreat Zone", "action": "sethaven", "type": "icon_map", "tooltip": "",
		"hidden": false, "disabled": false, "source": "widget", "units": ids}]
	if retreat:
		list.append({"id": RETREAT, "name": "Retreat", "action": "retreat", "type": "icon_mode", "tooltip": "",
			"hidden": false, "disabled": false, "source": "unit", "units": ids, "value": 1, "mixed": false,
			"states": ["Retreat Off", "Retreat 30%", "Retreat 65%", "Retreat 99%"]})
	world.handle({"protocol_version": 8, "msg": "command_descs", "frame": 100, "units": ids, "commands": list})

func _select(ids: Array, retreat := true) -> void:
	controls.cancel_mode()
	world.select(ids)
	_descs(ids, retreat)
	await _frames()

func _button(at: Vector2, button: int, down: bool, shift := false) -> void:
	var e := InputEventMouseButton.new()
	e.position = at
	e.global_position = at
	e.button_index = button
	e.button_mask = (1 << (button - 1)) if down else 0
	e.pressed = down
	e.shift_pressed = shift
	root.push_input(e, true)

func _motion(at: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.global_position = at
	root.push_input(e, true)

# One click without waiting, so two of them fall within the double click time.
func _press(at: Vector2, button := MOUSE_BUTTON_LEFT, shift := false) -> void:
	commands.burst_at = -Commands.BURST_MS
	_motion(at)
	_button(at, button, true, shift)
	_button(at, button, false, shift)

func _click(at: Vector2, button := MOUSE_BUTTON_LEFT, shift := false) -> void:
	sent.clear()
	_press(at, button, shift)
	await _frames(5)

func _shift(down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = KEY_SHIFT
	e.physical_keycode = KEY_SHIFT
	e.pressed = down
	e.shift_pressed = down
	root.push_input(e, true)
	await _frames()

func _screen(at: Vector2) -> Vector2:
	return view.camera.unproject_position(view.ground(Vector3(at.x, 0, at.y)))

func _retreat() -> Node:
	return host.widget("retreat")

func _panel(id: String) -> Control:
	return host.widget(id).panel

func _on(tile: Control) -> Vector2:
	return tile.get_global_rect().get_center()

func _near(command: Dictionary, at: Vector2) -> bool:
	var p: Array = command.get("params", [])
	return p.size() == 3 and Vector2(p[0], p[2]).distance_to(at) < 6.0

# Whether a movement order dt ms after one at GOAL and (dx, dz) away counts as the second click.
func _second(dx: float, dz: float, dt: int) -> bool:
	commands.reset()
	var first := Vector3(GOAL.x, 0, GOAL.y)
	commands._second_click(first, 10000)
	return commands._second_click(first + Vector3(dx, 0, dz), 10000 + dt)

# The limits of the double click: time (T included) and distance (squared elmos, below 50).
func _double_limits() -> void:
	await _session()
	_check(world.double_click_ms == -1, "hello without double_click_ms: not reported")
	for case in [[199, true], [200, true], [201, false]]:
		_check(_second(0, 0, case[0]) == case[1], "default time: %d ms is %s" % case)
	for case in [[7.0, 0.0, true], [0.0, -7.0, true], [5.0, 5.0, false], [1.0, 7.0, false], [6.0, 4.0, false]]:
		_check(_second(case[0], case[1], 100) == case[2], "distance (%s, %s) is %s" % case)
	await _session(false, {"double_click_ms": 350})
	for case in [[349, true], [350, true], [351, false]]:
		_check(_second(0, 0, case[0]) == case[1], "reported 350: %d ms is %s" % case)
	await _session(false, {"double_click_ms": 120.0})
	_check(_second(0, 0, 120) and not _second(0, 0, 121), "reported 120 shortens the time")
	await _session(false, {"double_click_ms": 0})
	_check(not _second(0, 0, 1), "reported 0 is taken")
	for bad in [-5, 1.5, "900", null]:
		await _session(false, {"double_click_ms": 900})
		_hello(false, {"double_click_ms": bad})
		_check(world.double_click_ms == -1 and _second(0, 0, 200) and not _second(0, 0, 201),
			"invalid value %s: the default" % [bad])
	commands.reset()

# Only one card at the top is open; its tiles take the click whichever card was open before.
func _cards() -> void:
	await _session()
	await _select([1])
	var retreat: Control = _panel("retreat")
	var order: Control = _panel("behaviour")
	await _click(_on(retreat.chip), MOUSE_BUTTON_RIGHT)
	_check(retreat.card != null, "retreat options open")
	_clear_of_widgets(retreat.card)
	await _click(_on(order.chip))
	_check(order.card != null and retreat.card == null, "order options close the retreat options")
	_clear_of_widgets(order.card)
	var before: bool = host.settings.value("formation", "double_click_fight")
	await _click(_on(order.tiles["double_click_fight"]))
	_check(host.settings.value("formation", "double_click_fight") != before, "switch takes the click")
	await _click(_on(retreat.chip), MOUSE_BUTTON_RIGHT)
	_check(retreat.card != null and order.card == null and not order.chip.active,
		"retreat options close the order options")
	var names: bool = host.settings.value("retreat", "names")
	await _click(_on(retreat.tiles["names"]))
	_check(host.settings.value("retreat", "names") != names, "retreat option takes the click")
	await _click(_on(retreat.chip), MOUSE_BUTTON_RIGHT)
	await _click(_on(order.chip))
	_check(order.card != null and retreat.card == null, "open again after the other was closed")
	await _click(_on(order.chip))
	_check(order.card == null and retreat.card == null, "a second click closes the card")
	host.settings.reset("formation", "double_click_fight")
	host.settings.reset("retreat", "names")

func _clear_of_widgets(card: Control) -> void:
	var rect := card.get_global_rect()
	_check(Rect2(Vector2.ZERO, Vector2(WINDOW)).encloses(rect), "card inside the window: %s" % [rect])
	for id in ["camera", "pause", "menu", "retreat", "behaviour"]:
		var panel: Control = _panel(id)
		if panel.get("chip") != null and panel.chip.is_visible_in_tree():
			_check(not panel.chip.get_global_rect().intersects(rect), "card clear of the %s tile" % id)
	_check(not _panel("economy").get_global_rect().intersects(rect), "card clear of the economy bar")

func _minimap_point(at: Vector2) -> Vector2:
	var mini: Node = host.widget("minimap")
	return mini.panel.get_global_transform() * (mini.map.position + mini.to_map(at))

# Retreat zone and double right click over the minimap.
func _minimap() -> void:
	await _session()
	await _select([1])
	await _click(_on(_panel("retreat").chip))
	await _click(_minimap_point(GOAL))
	var p: Array = sent[0].get("params", []) if sent.size() == 1 else []
	_check(p.size() == 3 and sent[0]["cmd"] == HAVEN and Vector2(p[0], p[2]).distance_to(GOAL) < 60.0,
		"minimap click places the zone: %s" % [sent])
	controls.cancel_mode()
	for on in [true, false]:
		host.settings.set_value("formation", "double_click_fight", on)
		await create_timer(0.4).timeout
		sent.clear()
		_press(_minimap_point(GOAL), MOUSE_BUTTON_RIGHT)
		_press(_minimap_point(GOAL), MOUSE_BUTTON_RIGHT)
		await create_timer(0.3).timeout
		var types := sent.map(func(c): return c["type"])
		_check(types == ["move", "fight" if on else "move"], "minimap double click, switch %s: %s" % [on, types])
	host.settings.set_value("formation", "double_click_fight", true)
	await create_timer(0.4).timeout
	sent.clear()
	_press(_minimap_point(GOAL), MOUSE_BUTTON_RIGHT)
	_press(_minimap_point(GOAL + Vector2(300, 0)), MOUSE_BUTTON_RIGHT)
	await create_timer(0.3).timeout
	_check(sent.map(func(c): return c["type"]) == ["move", "move"], "minimap, two places: two moves: %s" % [sent])
	host.settings.reset("formation", "double_click_fight")

# Two right clicks on the ground: the types of the commands sent.
func _double(first: Vector2, second: Vector2, pause := 0.0, shift := false) -> Array:
	await create_timer(0.4).timeout  # forget the click before
	sent.clear()
	_press(_screen(first), MOUSE_BUTTON_RIGHT, shift)
	if pause > 0.0:
		await create_timer(pause).timeout
	_press(_screen(second), MOUSE_BUTTON_RIGHT, shift)
	await create_timer(0.3).timeout  # the outbox sends within its time slots
	return sent.map(func(c): return c["type"])

func _test() -> void:
	_setup()
	if host.widget("retreat") == null or host.widget("behaviour") == null:
		return
	await _frames()
	var chip: Control = _panel("retreat").chip
	var options: Control = _panel("behaviour").chip
	_check(not chip.visible and not options.visible, "no match: no tiles")

	await _session()
	_check(chip.visible and options.visible and chip.disabled, "player, nothing selected: tiles shown, placing greyed")
	await _click(_on(chip))
	_check(controls.order == "" and sent.is_empty(), "greyed tile: no mode, nothing sent")
	# The tiles clear each other and the other widgets at 1280x720, with economy shown.
	world.handle({"protocol_version": 8, "msg": "snapshot", "frame": 101, "units": [], "economy": {
		"metal": {"current": 100, "storage": 500, "income": 10, "expense": 5, "pull": 5},
		"energy": {"current": 100, "storage": 500, "income": 10, "expense": 5, "pull": 5}}})
	for unit in [[1, "con", CON], [2, "scout", CON + Vector2(150, 0)]]:
		world.apply_unit({"id": unit[0], "defid": unit[1], "team": 0, "visibility": "own", "dir": 0.0,
			"pos": Vector3(unit[2].x, 0, unit[2].y)})
	await _frames(5)
	var window := Rect2(Vector2.ZERO, Vector2(WINDOW))
	for tile in [chip, options]:
		var rect: Rect2 = tile.get_global_rect()
		_check(window.encloses(rect), "tile inside the window: %s" % [rect])
		for id in ["camera", "pause", "menu", "economy"]:
			var compared := 0
			for node in host.widget(id).get("panel").find_children("*", "Control", true, false) \
					if host.widget(id).get("panel") != null else []:
				if node.is_visible_in_tree() and node.mouse_filter != Control.MOUSE_FILTER_IGNORE:
					compared += 1
					_check(not node.get_global_rect().intersects(rect), "tile clear of %s: %s" % [id, node.get_global_rect()])
			if id in ["camera", "menu"]:
				_check(compared > 0, "%s has controls to compare" % id)
		# The economy bar is one drawn control, not a set of child controls.
		var bar: Control = _panel("economy")
		_check(bar.is_visible_in_tree() and not bar.get_global_rect().intersects(rect),
			"tile clear of the economy bar: %s" % [bar.get_global_rect()])
	_check(not chip.get_global_rect().intersects(options.get_global_rect()), "the two tiles do not overlap")

	# Placing through the tile.
	await _select([1])
	_check(not chip.disabled, "mobile unit selected: placing offered")
	await _click(_on(chip))
	_check(controls.order == "sethaven" and chip.active and sent.is_empty(), "tile: choosing a place, nothing sent")
	await _click(_screen(GOAL))
	_check(sent.size() == 1 and sent[0]["type"] == "cmd" and sent[0]["cmd"] == HAVEN and _near(sent[0], GOAL)
		and sent[0]["units"] == [1], "click on the map sends the zone: %s" % [sent])
	_check(controls.order == "" and not chip.active, "mode ends after one zone")
	await _click(_on(chip))
	await _shift(true)
	await _click(_screen(GOAL), MOUSE_BUTTON_LEFT, true)
	var first := sent.size()
	await _click(_screen(CON + Vector2(0, 300)), MOUSE_BUTTON_LEFT, true)
	await _shift(false)
	_check(first == 1 and sent.size() == 1 and sent[0]["cmd"] == HAVEN, "with Shift: several zones")
	await _frames()
	controls.cancel_mode()
	await _click(_on(chip))
	await _click(_on(chip))
	_check(controls.order == "" and sent.is_empty(), "second click on the tile ends the choice")

	# Zones from the bridge.
	var marks: Node = _retreat().marks
	var zones := [{"team": 0, "pos": [2400, 2100]}, {"team": 1, "pos": [3000, 2100]}, {"team": 2, "pos": [3600, 2100]}]
	_game(zones)
	await _frames()
	_check(world.havens.size() == 3 and marks.drawn.size() == 1 and marks.mesh != null and marks.symbols.size() == 1,
		"player: only the own zone drawn: %s" % [marks.drawn])
	var red := Color.html("ff1a1acc")
	_check(marks.drawn.size() == 1 and marks.drawn[0]["radius"] == 160.0 and marks.drawn[0]["colour"].is_equal_approx(red)
		and marks.drawn[0]["name"] == "", "own zone red, radius 160, no name")
	await _click(_on(chip), MOUSE_BUTTON_RIGHT)
	var panel: Control = _panel("retreat")
	_check(panel.card != null and sent.is_empty() and controls.order == "", "right click opens the options")
	await _click(_on(panel.tiles["allies"]))
	_check(host.settings.value("retreat", "zones") == "allies" and marks.drawn.size() == 3,
		"allies shown: all zones the bridge reports: %s" % marks.drawn.size())
	await _click(_on(panel.tiles["names"]))
	var labels := marks.find_children("*", "Label3D", false, false).map(func(l): return l.text)
	_check(labels == ["anna", "bert", "carl"], "names on: %s" % [labels])
	await _click(_on(panel.tiles["cyan"]))
	_check(marks.drawn[0]["colour"].is_equal_approx(Color.html("1ae6ffcc"))
		and not marks.drawn[1]["colour"].is_equal_approx(marks.drawn[0]["colour"]), "swatch colours the own zone only")
	await _click(_on(panel.tiles["team"]))
	_check(marks.drawn[0]["colour"].is_equal_approx(Color(0.07, 0.42, 1.0)), "team colour: %s" % marks.drawn[0]["colour"])
	_check(sent.is_empty(), "options send nothing")
	await _click(_on(panel.tiles["cancel"]))
	_check(sent.size() == 1 and sent[0]["cmd"] == RETREAT and sent[0]["params"] == [0] and sent[0]["units"] == [1],
		"retreat off sends value 0: %s" % [sent])
	await _select([1], false)
	_check(panel.tiles["cancel"].disabled, "selection without retreat: cancel greyed")
	await _click(_on(panel.tiles["cancel"]))
	_check(sent.is_empty(), "greyed cancel sends nothing")
	await _click(_on(chip), MOUSE_BUTTON_RIGHT)
	_check(panel.card == null, "right click closes the options")
	_game([{"team": 0, "pos": [-5, 2100]}, {"team": "x", "pos": [1, 1]}, {"team": 0, "pos": [1]}, 7])
	await _frames()
	_check(world.havens.is_empty() and marks.mesh == null, "invalid zones ignored")
	_game(zones.slice(0, 1))
	_game()
	await _frames()
	_check(marks.drawn.is_empty() and marks.mesh == null and marks.get_child_count() == 0, "no zones any more: removed")

	# Largest accepted radius.
	for case in [[1999.0, 1], [2000.0, 1], [2001.0, 0], [0.0, 0]]:
		_game(zones.slice(0, 1), case[0])
		_check(world.havens.size() == case[1], "radius %s: %d zones" % case)
	# A new connection starts without the zones of the old one.
	_game(zones)
	_check(world.havens.size() == 3, "zones before the new hello")
	_hello()
	_check(world.havens.is_empty(), "hello drops the zones")

	# Spectator: no tiles, all zones.
	host.settings.reset("retreat", "zones")
	await _session(true)
	_game(zones)
	await _frames()
	_check(not chip.visible and not options.visible and marks.drawn.size() == 3, "spectator: no tiles, all zones")

	# Double right click.
	await _session()
	await _select([1, 2])
	var other := GOAL + Vector2(300, 0)
	_check(host.settings.value("formation", "double_click_fight") == false, "double click off by default")
	var types := await _double(GOAL, GOAL)
	_check(types == ["move", "move"], "off: two moves: %s" % [types])
	await _click(_on(options))
	var switches: Dictionary = _panel("behaviour").tiles
	_check(switches.size() == 2 and not switches["double_click_fight"].active and switches["shift_removes_guard"].active,
		"order options show both switches with their values")
	await _click(_on(switches["double_click_fight"]))
	_check(host.settings.value("formation", "double_click_fight") == true
		and _panel("behaviour").tiles["double_click_fight"].active, "switched on in the widget")
	await _click(_on(options))
	types = await _double(GOAL, GOAL)
	_check(types == ["move", "fight"] and sent[1]["units"] == [1] and _near_target(sent[1], GOAL),
		"on: the second click is an attack move of the units that can fight: %s" % [sent])
	types = await _double(GOAL, GOAL, 0.3)
	_check(types == ["move", "move"], "later than 200 ms: two moves: %s" % [types])
	# The time the bridge reports counts for real clicks.
	await _session(false, {"double_click_ms": 1500})
	await _select([1, 2])
	commands.reset()  # the clicks before are within this longer time
	types = await _double(GOAL, GOAL, 0.4)
	_check(types == ["move", "fight"], "reported 1500 ms: a click 400 ms later is an attack move: %s" % [types])
	await _session()
	await _select([1, 2])
	types = await _double(GOAL, other)
	_check(types == ["move", "move"], "two places: two moves: %s" % [types])
	await _shift(true)
	types = await _double(GOAL, GOAL, 0.0, true)
	await _shift(false)
	_check(types == ["move", "fight"] and sent[1].get("queue") == true, "queued double click: queued fight: %s" % [sent])
	await _select([2])
	types = await _double(GOAL, GOAL)
	_check(types == ["move", "move"], "selection that cannot fight: two moves: %s" % [types])

	# ZK "shiftRemovesGuard".
	await _select([1])
	for on in [true, false]:
		host.settings.set_value("formation", "shift_removes_guard", on)
		await create_timer(0.4).timeout
		await _shift(true)
		await _click(_screen(GOAL), MOUSE_BUTTON_RIGHT, true)
		await _shift(false)
		_check(sent.size() == 1 and sent[0].get("shift_press", false) == on,
			"shift_removes_guard %s: Shift press %s: %s" % [on, "reported" if on else "not reported", sent])
		commands.shift_pressed = false
	await _double_limits()
	await _cards()
	await _minimap()
	finished = true
	host.queue_free()
	await _frames()

func _near_target(command: Dictionary, at: Vector2) -> bool:
	var p: Array = command.get("target", [])
	return p.size() == 3 and Vector2(p[0], p[2]).distance_to(at) < 6.0
