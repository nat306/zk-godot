extends SceneTree
# Ferry routes and Newton firezones (widgets ferry and firezone) with the real state, world view, input and
# commands, without a bridge (tests/test_ferry_firezone.py):
# godot --headless --path client --script res://host_test/ferry_run.gd
# Mouse and key events go through the window; sent commands are caught. The window is fixed at 1280x720.

const Host := preload("res://widgets/host/host.gd")
const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const Commands := preload("res://state/commands.gd")
const Controls := preload("res://input/controls.gd")
const SIZE := Vector2(6144, 4096)
const WINDOW := Vector2i(1280, 720)
const FERRY := 11000
const ZONE := 10283
const STOP := 10284
const START := Vector2(2000, 2000)
const END := Vector2(2600, 2200)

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
	print("FERRY %s: %s" % ["ok" if ok else "FAIL", text])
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
		print("FERRY OK: %d checks" % checks)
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
	_check(host.errors.is_empty() and host.widget("ferry") != null and host.widget("firezone") != null,
		"widgets loaded: %s" % [host.errors])
	host.stop("build_menu")  # needs unit pictures, which this run does not have
	for node in [hud, controls, view]:
		host.tree_exited.connect(node.queue_free)

func _game(extra := {}) -> void:
	var msg := {"protocol_version": 7, "msg": "game", "frame": 100, "phase": "running", "paused": false, "speed": 1.0}
	msg.merge(extra)
	world.handle(msg)

func _session(spectator := false) -> void:
	world.clear()
	world.handle({"protocol_version": 7, "msg": "hello", "map": "Test Map", "map_size": [SIZE.x, SIZE.y],
		"my_team": -1 if spectator else 0, "my_ally_team": 0, "spectator": spectator, "teams": []})
	world.catalog.load_catalog({"units": {
		"newton": {"mobile": false, "builder": false, "build_options": [], "orders": ["stop"]}}})
	_game()
	world.apply_unit({"id": 1, "defid": "newton", "team": 0, "visibility": "own", "dir": 0.0,
		"pos": Vector3(START.x - 300, 0, START.y)})
	view.camera.frame_map(SIZE)
	await _frames(20)

func _select(actions: Array) -> void:
	controls.cancel_mode()
	world.select([1] if not actions.is_empty() else [])
	var known := {"setferry": [FERRY, "icon_map"], "setfirezone": [ZONE, "icon_unit_or_rectangle"],
		"cancelfirezone": [STOP, "icon"]}
	world.handle({"protocol_version": 7, "msg": "command_descs", "frame": 100, "units": [1],
		"commands": actions.map(func(action): return {"id": known[action][0], "name": action, "action": action,
			"type": known[action][1], "tooltip": "", "hidden": false, "disabled": false, "source": "widget",
			"units": [1]})})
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

func _motion(at: Vector2, mask := 0) -> void:
	var e := InputEventMouseMotion.new()
	e.button_mask = mask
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

func _tile(id: String, name: String) -> Control:
	return host.widget(id).panel.tiles[name]

func _on(tile: Control) -> Vector2:
	return tile.get_global_rect().get_center()

func _near(params: Array, from: int, at: Vector2) -> bool:
	return params.size() >= from + 3 and Vector2(params[from], params[from + 2]).distance_to(at) < 6.0

func _test() -> void:
	_setup()
	await _ferry()
	await _firezone()
	_layout()
	_invalid()
	finished = true
	host.queue_free()
	await _frames()

func _ferry() -> void:
	await _session()
	var tile := _tile("ferry", "setferry")
	_check(not tile.visible, "no selection: no ferry tile")
	await _select(["setferry"])
	_check(tile.visible and not tile.active, "offered: ferry tile shown")
	await _click(_on(tile))
	_check(controls.order == "setferry" and sent.is_empty() and tile.active, "tile starts placing without a command")
	await _click(_screen(START))
	_check(sent.size() == 1 and sent[0].get("cmd") == FERRY and _near(sent[0].get("params", []), 0, START),
		"first click sends the start: %s" % [sent])
	_check(controls.order == "", "without Shift the mode ends")
	_game({"ferry": {"pending": {"path": [[START.x, START.y]]}}})
	await _frames()
	_check(controls.order == "setferry", "a pending route arms placing again")
	var ferry: Node = host.widget("ferry")
	_check(ferry.marks.drawn.size() == 1 and ferry.marks.mesh != null, "pending start: circle on the ground")
	await _click(_screen(END), MOUSE_BUTTON_RIGHT)
	_check(sent.size() == 1 and sent[0].get("cmd") == FERRY and sent[0].get("params") == [] \
		and sent[0].get("right") == true and controls.order == "", "right click discards the route: %s" % [sent])
	_game({"ferry": {"pending": {"path": [[START.x, START.y]]}}})
	await _frames()
	_check(controls.order == "", "an unchanged pending route does not arm again")
	await _click(_on(tile))
	await _click(_on(tile))
	_check(sent.size() == 1 and sent[0].get("params") == [] and sent[0].get("right") == true \
		and controls.order == "", "second tile click discards and ends: %s" % [sent])
	_game({"ferry": {"routes": [{"path": [[START.x, START.y], [END.x, END.y]], "transports": 1}]}})
	await _frames()
	_check(controls.order == "" and ferry.marks.drawn.size() == 2 and ferry.marks.drawn[1]["points"] == [START, END],
		"finished route: circle and line, not armed")
	_game()
	await _frames()
	_check(ferry.marks.drawn.is_empty() and ferry.marks.mesh == null, "route gone: nothing drawn")

func _firezone() -> void:
	await _session()
	await _select(["setfirezone", "cancelfirezone"])
	var tile := _tile("firezone", "setfirezone")
	var stop := _tile("firezone", "cancelfirezone")
	_check(tile.visible and stop.visible, "Newtons selected: both tiles")
	await _click(_on(stop))
	_check(sent.size() == 1 and sent[0].get("cmd") == STOP and sent[0].get("params", []) == [],
		"remove sends cancelfirezone: %s" % [sent])
	await _click(_on(tile))
	_check(controls.order == "setfirezone" and sent.is_empty(), "tile starts the drag")
	await _click(_screen(START))
	_check(sent.is_empty(), "a click without dragging sends nothing: %s" % [sent])
	if controls.order == "":
		controls.start_order("setfirezone")
	sent.clear()
	commands.burst_at = -Commands.BURST_MS
	_motion(_screen(START))
	_button(_screen(START), MOUSE_BUTTON_LEFT, true)
	await _frames()
	_motion(_screen(END), MOUSE_BUTTON_MASK_LEFT)
	await _frames()
	_check(sent.is_empty(), "nothing before the release")
	_button(_screen(END), MOUSE_BUTTON_LEFT, false)
	await _frames(5)
	var params: Array = sent[0].get("params", []) if sent.size() == 1 else []
	_check(sent.size() == 1 and sent[0].get("cmd") == ZONE and params.size() == 6 and _near(params, 0, START) \
		and _near(params, 3, END) and controls.order == "", "drag sends the two corners: %s" % [sent])
	var zones := {"firezones": {"zones": [{"rect": [START.x, START.y, END.x, END.y], "color": [0, 1, 0],
		"newtons": [1, 99]}]}}
	_game(zones)
	await _frames()
	var widget: Node = host.widget("firezone")
	_check(widget.marks.drawn.size() == 2 and widget.marks.drawn[0]["colour"] == Color(0, 1, 0),
		"zone and the known Newton drawn: %d" % widget.marks.drawn.size())
	await _select([])
	_check(not tile.visible and not stop.visible and widget.marks.drawn.is_empty(), "no Newton: no tiles, no zones")
	host.settings.set_value("firezone", "always_draw", true)
	await _frames()
	_check(widget.marks.drawn.size() == 2, "setting always_draw shows the zones")
	host.settings.set_value("firezone", "always_draw", false)
	_game({"firezones": {"landings": [[3000, 3000]]}})
	await _frames()
	_check(widget.marks.drawn.size() == 9, "landing point: nine rings without selection")
	await _session(true)
	await _select(["setferry", "setfirezone", "cancelfirezone"])
	_check(not tile.visible and not _tile("ferry", "setferry").visible, "spectator: no tiles")

# At 1280 pixels the three tiles overlap no other tile or panel at the top.
func _layout() -> void:
	var own := [_tile("ferry", "setferry"), _tile("firezone", "setfirezone"), _tile("firezone", "cancelfirezone")]
	var others := [host.widget("behaviour").panel.chip, host.widget("retreat").panel.chip]
	var economy: Node = host.widget("economy")
	if economy != null:
		others.append(economy.panel)
	for tile in own:
		tile.visible = true
	var rects: Array = (own + others).map(func(c): return c.get_global_rect())
	var free := true
	for i in own.size():
		for k in range(i + 1, rects.size()):
			free = free and not rects[i].intersects(rects[k])
	_check(economy != null and free, "tiles overlap nothing: %s" % [rects])

func _invalid() -> void:
	_game({"ferry": {"routes": [{"path": [[-1, 0], "x"]}, 5], "pending": {"path": []}, "moving": 3},
		"firezones": {"zones": [{"rect": [1, 2, 3], "color": [0, 0, 0]}, {"rect": [1, 2, 3, 4], "color": [2, 0, 0]}],
		"landings": [[1e9, 0], null]}})
	_check(world.ferry.is_empty() and world.firezones.is_empty(), "invalid entries are left out: %s %s"
		% [world.ferry, world.firezones])
