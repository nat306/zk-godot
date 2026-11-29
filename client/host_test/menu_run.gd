extends SceneTree
# Menu button, Esc menu, quitting, "confine mouse", quitting from the end screen and "minimap right" with real
# widgets, input (input/controls.gd) and key presses through the window, without a bridge (tests/test_menu.py):
# godot --headless --path client --script res://host_test/menu_run.gd [-- --quit=confirm|force|end]
# With --quit the run ends the named way (confirmation, Ctrl+Shift+Escape, end screen);
# "MENU end" reports the end of the main loop. "-- --render=<folder>" (needs graphics) saves screenshots.

const Host := preload("res://widgets/host/host.gd")
const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const Commands := preload("res://state/commands.gd")
const Controls := preload("res://input/controls.gd")
const Portraits := preload("res://widgets/shared/portraits.gd")
const SIZE := Vector2(6144, 4096)
const GRAB := "confine_mouse"
const FROM := Vector2(340, 300)  # command line on open map, clear of menu and panels
const TO := Vector2(600, 380)
const BEYOND := Vector2(700, 440)  # the drag of a single unit goes on to here after the key
const PAIR := [1, 2]  # two units: a command line sends nothing before the release
const SINGLE := [1]   # one unit: a command line sends waypoints while it is dragged (path mode)
const STEPS := 8      # mouse positions of _drag, each more than 50 elmos from the one before
# Drag gestures: name -> [mouse button, order or build started before the drag, drag type in controls]
const GESTURES := {
	"right line": [MOUSE_BUTTON_RIGHT, "", "move"],
	"left fight line": [MOUSE_BUTTON_LEFT, "fight", "fight"],
	"build row": [MOUSE_BUTTON_LEFT, "solar", "build"],
}

# Stands in for api.intents and records every pointer request: headless Godot keeps no mouse mode.
class MouseSpy extends RefCounted:
	var calls: Array = []

	func confine_mouse(on: bool) -> void:
		calls.append(on)

	func interface_hidden() -> bool:
		return false

var checks := 0
var failed := false
var finished := false  # a script error aborts without any check failing
var world: WorldState
var view: WorldView
var controls: Controls
var commands: Commands
var host: Host
var menu: Node
var sent: Array = []  # messages handed to the bridge

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	print("MENU %s: %s" % ["ok" if ok else "FAIL", text])
	failed = failed or not ok

func _finalize() -> void:
	print("MENU end")

func _frames(count := 3) -> void:
	for i in count:
		await process_frame

func _argument(name: String) -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with(name + "="):
			return argument.substr(name.length() + 1)
	return ""

func _run() -> void:
	for name in ["keys.cfg", "widgets.cfg"]:
		DirAccess.remove_absolute("user://" + name)
	_setup()
	await _frames()
	menu = host.widget("menu")
	if menu == null:
		_check(false, "widget menu loaded: %s" % [host.errors])
		quit(1)
		return
	var way := _argument("--quit")
	if way != "":
		await _quit_by(way)
		return
	if _argument("--render") != "":
		await _render(_argument("--render"))
	else:
		await _test()
	_check(finished, "all parts ran")
	host.queue_free()
	await _frames()
	if not failed:
		print("MENU OK: %d checks" % checks)
	quit(1 if failed else 0)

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
	host.settings.platform = "Linux"  # same defaults on every test machine; _platform_checks covers the others
	var pictures := Portraits.new()  # build buttons need pictures or short labels
	pictures.state = world
	# Order as in main.gd: HUD before the host in the tree, so it is torn down after it.
	for node in [view, controls, pictures, hud, host]:
		root.add_child(node)
	view.setup(world)
	controls.setup(world, view, commands)
	host.setup({"state": world, "controls": controls, "commands": commands, "hud": hud, "view": view, "pictures": pictures})
	host.load_all()
	_check(host.errors.is_empty(), "widgets without load errors: %s" % [host.errors])
	for node in [hud, controls, view, pictures]:
		host.tree_exited.connect(node.queue_free)

# Running game with a map and one builder per type.
func _game(types := 1) -> void:
	world.phase = "running"
	world.set_map(SIZE, "Test map")
	var units := {"solar": {"footprint": [64, 64]}}
	for i in types:
		units["builder%d" % i] = {"mobile": true, "builder": true, "build_options": ["solar"],
			"orders": ["move", "fight", "patrol", "attack", "stop", "repair"]}
	world.catalog.load_catalog({"units": units})
	for i in types:
		world.apply_unit({"id": i + 1, "defid": "builder%d" % i, "team": 0, "visibility": "own", "dir": 0.0,
			"pos": Vector3(1000 + 200 * i, 0, 1000)})
	world.game_changed.emit()

func _key(code: Key, ctrl := false, shift := false) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.ctrl_pressed = ctrl
		e.shift_pressed = shift
		e.pressed = down
		root.push_input(e, true)
	await _frames()

func _click(control: Control, button := MOUSE_BUTTON_LEFT) -> void:
	var at: Vector2 = control.get_global_transform_with_canvas() * (control.size / 2.0)
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = at
		e.global_position = at
		e.button_index = button
		e.button_mask = (1 << (button - 1)) if down else 0
		e.pressed = down
		root.push_input(e, true)
	await _frames()

# Adds a second builder of the first type (PAIR).
func _second_unit() -> void:
	world.apply_unit({"id": 2, "defid": "builder0", "team": 0, "visibility": "own", "dir": 0.0,
		"pos": Vector3(1100, 0, 1100)})

# Command messages from index from on, after the send queue (rate limit of the bridge) has run empty.
func _commands_since(from: int) -> Array:
	while not commands.outbox.is_empty():
		commands.pump()
		await process_frame
	return sent.slice(from).filter(func(m): return m["msg"] == "command")

# Waypoints of path mode for one unit (client/README.md, "Line formation"): one per mouse position of _drag, each
# on the ground under it and more than 50 elmos after the one before; the first replaces the queue unless Shift,
# the others are appended.
func _check_waypoints(list: Array, type: String, right: bool, shift: bool, text: String) -> void:
	_check(list.size() == STEPS, "%s: %d waypoints while dragging" % [text, list.size()])
	var wrong := []
	var last = null
	for i in list.size():
		var m: Dictionary = list[i]
		var spot: Vector3 = view.camera.ground_point(FROM.lerp(TO, float(i + 1) / STEPS))
		var at := Vector2(m["target"][0], m["target"][2])
		if m["type"] != type or m["units"] != SINGLE or at.distance_to(Vector2(spot.x, spot.z)) > 0.5 \
				or last != null and at.distance_to(last) <= 50.0 or m.get("queue", false) != (shift or i > 0) \
				or m.get("right", false) != right or m.has("meta"):
			wrong.append(m)
		last = at
	_check(wrong.is_empty(), "%s: waypoints along the drag %s" % [text, wrong.slice(0, 2)])

# Press the button at FROM and drag to TO; _drop releases it there.
func _drag(button := MOUSE_BUTTON_RIGHT, shift := false) -> void:
	var press := InputEventMouseButton.new()
	press.position = FROM
	press.global_position = FROM
	press.button_index = button
	press.button_mask = 1 << (button - 1)
	press.shift_pressed = shift
	press.pressed = true
	root.push_input(press, true)
	var last := FROM
	for step in STEPS:
		var at := FROM.lerp(TO, float(step + 1) / STEPS)
		_motion(last, at, button, shift)
		last = at
	await _frames()

func _motion(from: Vector2, to: Vector2, button: MouseButton, shift: bool) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = to
	motion.global_position = to
	motion.relative = to - from
	motion.button_mask = 1 << (button - 1)
	motion.shift_pressed = shift
	root.push_input(motion, true)

func _drop(button := MOUSE_BUTTON_RIGHT, shift := false, at := TO) -> void:
	var release := InputEventMouseButton.new()
	release.position = at
	release.global_position = at
	release.button_index = button
	release.shift_pressed = shift
	release.pressed = false
	root.push_input(release, true)
	await _frames()

func _page(page: String, text: String) -> void:
	_check(menu.page == page and menu.panel.card.visible == (page != ""), "%s: menu '%s' (is '%s')"
		% [text, page, menu.page])

func _rect(control: Control) -> Rect2:
	return control.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, control.size)

func _quit_by(way: String) -> void:
	_game()
	await _frames()
	match way:
		"confirm":
			await _key(KEY_F10)
			await _click(menu.panel.tiles["quit"])
			_page("confirm", "confirmation before quitting")
			print("MENU quitting")
			await _click(menu.panel.tiles["yes"])
		"force", "force_tab":
			if way == "force_tab":  # also with a build tab open
				world.select([1])
				await _key(KEY_N)
				_check(host.widget("build_menu").api.menu.tab != "", "build tab open")
			print("MENU quitting")
			await _key(KEY_ESCAPE, true, true)
		"end":
			world.phase = "over"
			world.game_changed.emit()
			await _frames(40)
			var end: Control = host.widget("game_end").panel
			_check(end.visible and end.button.visible, "end screen with button")
			print("MENU quitting")
			await _click(end.button)
	await _frames(30)
	_check(false, "client still running after quitting (%s)" % way)
	quit(1)

func _test() -> void:
	_check(menu.panel.button.visible, "button also without a game")
	_game()
	await _frames()
	# Bar: button at the top right, left of it clock (main.tscn) and pause, without overlap
	var button := _rect(menu.panel.button)
	var chip := _rect(host.widget("pause").panel.chip)
	_check(button.end.x == root.get_visible_rect().size.x - 8 and button.position.y == 8, "button in the corner %s" % button)
	var scene: SceneState = load("res://main.tscn").get_state()
	var clock := Rect2()
	for node in scene.get_node_count():
		if scene.get_node_name(node) == "Chip":
			var values := {}
			for i in scene.get_node_property_count(node):
				values[scene.get_node_property_name(node, i)] = scene.get_node_property_value(node, i)
			var width: float = root.get_visible_rect().size.x
			clock = Rect2(width + values["offset_left"], values["offset_top"],
				values["offset_right"] - values["offset_left"], values["offset_bottom"] - values["offset_top"])
	_check(clock.has_area() and not clock.intersects(button) and not clock.intersects(chip) \
		and chip.end.x <= clock.position.x and clock.end.x <= button.position.x,
		"pause, clock, button side by side: %s %s %s" % [chip, clock, button])
	# Button, tiles, confirmation
	_page("", "start")
	await _click(menu.panel.button, MOUSE_BUTTON_RIGHT)
	_page("", "right click on the button")
	await _click(menu.panel.button)
	_page("menu", "button opens")
	await _click(menu.panel.button)
	_page("", "button closes")
	await _click(menu.panel.button)
	await _click(menu.panel.tiles["resume"])
	_page("", "resume")
	await _click(menu.panel.button)
	await _click(menu.panel.tiles["quit"])
	_page("confirm", "quit asks")
	await _click(menu.panel.tiles["no"])
	_page("", "no")
	# Escape with nothing to cancel
	await _key(KEY_ESCAPE)
	_page("menu", "Escape without selection opens")
	await _key(KEY_ESCAPE)
	_page("", "Escape closes")
	await _key(KEY_ESCAPE)
	await _click(menu.panel.tiles["quit"])
	await _key(KEY_ESCAPE)
	_page("", "Escape in the confirmation means no")
	# Clearing the selection takes precedence
	world.select([1])
	await _key(KEY_ESCAPE)
	_page("", "Escape with selection")
	_check(world.selected.is_empty(), "... clears the selection")
	await _key(KEY_ESCAPE)
	_page("menu", "next Escape opens")
	await _key(KEY_ESCAPE)
	# Cancelling order and placement takes precedence, also with the menu open
	for open in [false, true]:
		for mode in ["order", "build"]:
			world.select([1])
			if open:
				await _key(KEY_F10)
			if mode == "order":
				controls.start_order("fight")
			else:
				controls.start_build("solar")
			_check(controls.order != "" or controls.placement.active(), "mode %s on" % mode)
			await _key(KEY_ESCAPE)
			_check(controls.order == "" and not controls.placement.active() and world.selected == [1],
				"Escape cancels %s, selection kept" % mode)
			_page("menu" if open else "", "... menu unchanged")
			if open:
				await _key(KEY_ESCAPE)
				_page("", "then Escape closes the menu")
				_check(world.selected == [1], "... selection kept")
			world.select([])
	# F10 and Shift+Escape (ZK), with selection
	world.select([1])
	for press in [[KEY_F10, false], [KEY_ESCAPE, true]]:
		await _key(press[0], false, press[1])
		_page("menu", "key %s opens" % OS.get_keycode_string(press[0]))
		await _key(press[0], false, press[1])
		_page("", "... and closes")
	_check(world.selected == [1], "selection unchanged")
	_check("F10" in menu.panel.button.tooltip_text, "tooltip names the key: %s" % menu.panel.button.tooltip_text)
	world.select([])
	await _gesture_checks()
	await _mode_checks()
	await _tab_checks()
	_keys_checks()
	await _grab_checks()
	await _focus_checks()
	_platform_checks()
	await _corner_checks()
	finished = true

# Opens the menu state: "closed", "open", "confirm" or "tab" (build tab and menu open).
func _enter(state: String) -> void:
	if state == "tab":
		await _key(KEY_N)
		_check(host.widget("build_menu").api.menu.tab != "", "build tab open")
	if state != "closed":
		await _key(KEY_F10)
	if state == "confirm":
		await _click(menu.panel.tiles["quit"])

func _leave() -> void:
	controls.cancel_mode()
	world.orders.clear()  # queued build orders would block the spots for the next row
	if menu.page != "":
		await _key(KEY_F10)
	host.widget("build_menu").api.menu.show_tab("")
	await _frames()

# Escape cancels a running drag gesture first, also with the menu open; Shift+Escape (Shift queues commands and
# draws build rows) cancels it as well while opening or closing the menu. With two units nothing is sent, neither
# while dragging nor on release. One unit has already sent its waypoints while dragging (path mode, as in
# Zero-K): they stay, no further ones follow. Without a cancel key the same gesture is sent (control case), F10
# included. Menu and map stay usable side by side.
func _gesture_checks() -> void:
	_second_unit()
	await _frames(60)  # camera at rest
	for gesture in GESTURES:
		# A build row has no path mode.
		for chosen in [PAIR] if gesture == "build row" else [PAIR, SINGLE]:
			await _gesture(gesture, chosen)
	world.select([])

func _gesture(gesture: String, chosen: Array) -> void:
	var button: MouseButton = GESTURES[gesture][0]
	var mode: String = GESTURES[gesture][1]
	var path := chosen == SINGLE
	world.select(chosen)
	await _frames()
	for state in ["closed", "open", "confirm", "tab"]:
		for cancel in ["", "F10", "Escape", "Shift+Escape"]:
			# A build row needs Shift, so Escape without it cannot occur there.
			var shift: bool = cancel != "Escape"
			if not shift and gesture == "build row":
				continue
			var text := "%s, %d units, menu %s, %s" % [gesture, chosen.size(), state,
				cancel if cancel != "" else "no key"]
			await _enter(state)
			if mode == "fight":
				controls.start_order(mode)
			elif mode != "":
				controls.start_build(mode)
			await _frames()
			var page: String = menu.page
			var toggled := "menu" if page == "" else ""
			var before := sent.size()
			await _drag(button, shift)
			_check(controls.drag.get("type") == GESTURES[gesture][2] and controls.drag.get("dragged") == true,
				text + ": running")
			var early := await _commands_since(before)
			if path:
				_check_waypoints(early, GESTURES[gesture][2], button == MOUSE_BUTTON_RIGHT, shift, text)
			else:
				_check(early.is_empty(), text + ": %d commands while dragging" % early.size())
			var during := sent.size()
			if cancel == "F10":
				await _key(KEY_F10)
				_check(not controls.drag.is_empty(), text + ": still running")
				_page(toggled, text)
			elif cancel != "":
				await _key(KEY_ESCAPE, false, shift)
				_check(controls.drag.is_empty() and world.selected == chosen, text + ": cancelled, selection kept")
				# As without the widget: only the gesture goes, target selection and placement stay; in an open
				# build tab Escape ends them as well.
				var kept: bool = state != "tab"
				_check(controls.order == (mode if mode == "fight" and kept else "") \
					and controls.placement.active() == (gesture == "build row" and kept),
					text + ": mode " + ("kept" if kept else "ended"))
				_page(page if cancel == "Escape" else toggled, text)
			var end := TO
			if path:
				end = BEYOND
				_motion(TO, end, button, shift)
				await _frames()
			await _drop(button, shift, end)
			var later := (await _commands_since(during)).size()
			var cancelled: bool = cancel in ["Escape", "Shift+Escape"]
			_check(later == 0 if cancelled else later > 0, text + ": %d commands afterwards" % later)
			await _leave()
			_check(world.selected == chosen, text + ": selection kept afterwards")

# Shift+Escape without a running gesture ends target selection and placement like Escape and toggles the menu.
func _mode_checks() -> void:
	for state in ["closed", "open", "confirm", "tab"]:
		for mode in ["order", "build"]:
			var text := "Shift+Escape with %s, menu %s" % [mode, state]
			world.select([1])
			await _enter(state)
			if mode == "order":
				controls.start_order("fight")
			else:
				controls.start_build("solar")
			await _frames()
			_check(controls.order != "" or controls.placement.active(), text + ": mode on")
			var toggled := "menu" if menu.page == "" else ""
			var before: int = commands.seq
			await _key(KEY_ESCAPE, false, true)
			_check(controls.order == "" and not controls.placement.active() and world.selected == [1],
				text + ": mode ended, selection kept")
			_check(commands.seq == before, text + ": %d commands" % (commands.seq - before))
			_page(toggled, text)
			await _leave()
			world.select([])
	world.select([1])
	await _key(KEY_F10)
	var before: int = commands.seq
	await _key(KEY_S)
	_check(commands.seq > before, "open menu: stop still works (not modal)")
	await _key(KEY_F10)
	world.select([])

# Open build tab: its "Any+Escape" does not take Shift+Escape away; plain Escape still closes the tab.
func _tab_checks() -> void:
	world.select([1])
	await _key(KEY_N)
	var tabs: RefCounted = host.widget("build_menu").api.menu
	var tab: String = tabs.tab
	_check(tab != "", "build tab open")
	for page in ["menu", ""]:
		await _key(KEY_ESCAPE, false, true)
		_page(page, "Shift+Escape in the build tab")
		_check(tabs.tab == tab, "... tab kept")
	await _key(KEY_F10)
	for chosen in [PAIR, SINGLE]:
		world.select(chosen)
		if tabs.tab == "":
			await _key(KEY_N)
		var text := "line with tab and menu open, %d units" % chosen.size()
		_check(tabs.tab == tab and menu.page == "menu", text)
		var before := sent.size()
		await _drag()
		_check(not controls.drag.is_empty(), text + ": running")
		var early := await _commands_since(before)
		if chosen == SINGLE:
			_check_waypoints(early, "move", true, false, text)
		else:
			_check(early.is_empty(), text + ": %d commands while dragging" % early.size())
		var during := sent.size()
		await _key(KEY_ESCAPE)
		_check(controls.drag.is_empty() and tabs.tab == "", text + ": Escape: line gone, tab closed")
		_page("menu", "... menu stays")
		_motion(TO, BEYOND, MOUSE_BUTTON_RIGHT, false)
		await _frames()
		await _drop(MOUSE_BUTTON_RIGHT, false, BEYOND)
		var later := (await _commands_since(during)).size()
		_check(later == 0, text + ": %d commands afterwards" % later)
	await _key(KEY_F10)
	world.select([])

# Without focus the pointer is free, with focus the setting applies again; stop() releases it.
func _focus_checks() -> void:
	host.settings.set_value("menu", GRAB, true)
	var spy := MouseSpy.new()
	menu.api.intents = spy
	notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(spy.calls == [false], "focus lost: pointer free %s" % [spy.calls])
	spy.calls.clear()
	host.settings.set_value("menu", GRAB, false)
	host.settings.set_value("menu", GRAB, true)
	_check(not spy.calls.is_empty() and not true in spy.calls, "without focus the setting does not confine %s"
		% [spy.calls])
	spy.calls.clear()
	notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	_check(spy.calls == [true], "focus back: confined again %s" % [spy.calls])
	host.settings.set_value("menu", GRAB, false)
	spy.calls.clear()
	notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	_check(spy.calls == [false, false], "setting off: stays free %s" % [spy.calls])
	host.settings.set_value("menu", GRAB, true)
	spy.calls.clear()
	host.stop("menu")
	_check(spy.calls == [false], "stop() releases the pointer %s" % [spy.calls])
	host.start("menu")
	menu = host.widget("menu")

# Default of "confine mouse" per platform (off on macOS) and precedence of a stored choice: real manifest,
# settings file and widget; the widget starts anew each time. The file holds only a deviation from the default.
func _platform_checks() -> void:
	var settings = host.settings
	_check(settings.get_script().new().platform == OS.get_name(), "platform: the running system unless set")
	var spy := MouseSpy.new()
	# Restart on this platform with this stored value (null: nothing stored), then let the widget apply it.
	var restart := func(platform: String, stored):
		host.stop("menu")
		var file := ConfigFile.new()
		if stored != null:
			file.set_value("menu", GRAB, stored)
		_check(file.save(settings.path) == OK, "settings file written")
		settings.platform = platform
		settings.load_user()
		settings.declare("menu", host.found["menu"]["manifest"]["einstellungen"])
		host.start("menu")
		menu = host.widget("menu")
		menu.api.intents = spy
		spy.calls.clear()
		notification(NOTIFICATION_APPLICATION_FOCUS_IN)
		menu.panel.button_pressed.emit()  # opens the menu: the tiles exist only there
	# What the settings file holds (null: nothing).
	var saved := func():
		var file := ConfigFile.new()
		file.load(settings.path)
		return file.get_value("menu", GRAB) if file.has_section_key("menu", GRAB) else null
	for case in [["macOS", null, false], ["macOS", true, true], ["macOS", false, false],
			["Linux", null, true], ["Linux", true, true], ["Linux", false, false],
			["Windows", null, true], ["Windows", true, true], ["Windows", false, false]]:
		restart.call(case[0], case[1])
		var text := "%s, stored %s: confine %s" % case
		_check(menu.api.setting(GRAB) == case[2] and menu.panel.tiles["grab"].active == case[2] \
			and spy.calls == [case[2]], "%s (tile %s, calls %s)" % [text, menu.panel.tiles["grab"].active, spy.calls])
	for platform in ["macOS", "Linux"]:
		var standard: bool = platform != "macOS"
		restart.call(platform, null)
		menu.panel.grab_toggled.emit()
		_check(menu.api.setting(GRAB) == (not standard) and saved.call() == (not standard),
			"%s: toggled away from the default: stored %s" % [platform, saved.call()])
		restart.call(platform, saved.call())
		_check(menu.api.setting(GRAB) == (not standard) and spy.calls == [not standard],
			"%s: choice survives a restart %s" % [platform, spy.calls])
		menu.panel.grab_toggled.emit()
		_check(menu.api.setting(GRAB) == standard and saved.call() == null,
			"%s: back to the default: nothing stored (%s)" % [platform, saved.call()])
	restart.call("macOS", true)
	_check(settings.reset("menu", GRAB) == "" and menu.api.setting(GRAB) == false and saved.call() == null,
		"macOS: reset gives off")
	restart.call("Linux", null)
	host.stop("menu")
	host.start("menu")
	menu = host.widget("menu")

# Only "cancel" with Any+ may lie below an exact key.
func _keys_checks() -> void:
	var keys = host.keys
	_check(keys.define("x.a", ["Escape"], "global") != "", "second Escape: duplicate")
	_check(keys.define("x.b", ["Any+F10"], "global") != "", "Any+ over another exact key: duplicate")
	_check(keys.rebind("cancel", ["Escape"]) != "", "exact Escape for cancel: duplicate")
	_check(keys.rebind("cancel", ["Any+Escape", "Y"]) == "" and keys.reset("cancel") == "", "rebind cancel, back")
	_check(keys.rebind("menu.escape", []) == "" and keys.reset("menu.escape") == "", "menu.escape off and back")
	_check(keys.rebind("menu.toggle", ["Escape"]) != "", "menu.toggle on Escape: duplicate")
	_check(keys.rebind("cancel", ["Any+F10"]) != "", "Any+ over an exact key only for the old Escape pair")

func _grab_checks() -> void:
	_check(menu.api.setting(GRAB) == true, "confine mouse: on by default (ZK)")
	var headless := DisplayServer.get_name() == "headless"
	var held := func(on: bool) -> bool:
		return headless or Input.mouse_mode == (Input.MOUSE_MODE_CONFINED if on else Input.MOUSE_MODE_VISIBLE)
	_check(held.call(true), "pointer confined (%s)" % Input.mouse_mode)
	await _key(KEY_F10)
	_check(menu.panel.tiles["grab"].active, "tile shows it")
	await _click(menu.panel.tiles["grab"])
	_page("menu", "toggling keeps the menu open")
	_check(menu.api.setting(GRAB) == false and not menu.panel.tiles["grab"].active and held.call(false), "off")
	var file := ConfigFile.new()
	_check(file.load(host.settings.path) == OK and file.get_value("menu", GRAB, null) == false, "saved")
	host.stop("menu")
	host.start("menu")
	menu = host.widget("menu")
	_check(menu.api.setting(GRAB) == false and held.call(false), "restart: stays off")
	_check(host.settings.set_value("menu", GRAB, true) == "" and held.call(true), "settings store applies at once")
	host.stop("menu")
	_check(held.call(false), "widget off: pointer free")
	_check(not host.keys.actions.has("menu.escape"), "... keys unregistered")
	world.select([1])
	await _key(KEY_ESCAPE)
	_check(world.selected.is_empty(), "without widget: Escape clears the selection as before")
	host.start("menu")
	menu = host.widget("menu")
	world.select([1])
	await _key(KEY_ESCAPE)
	_page("", "restart without selection change")
	_check(world.selected.is_empty(), "... Escape clears the selection")
	world.select([1])
	host.stop("menu")
	host.start("menu")
	menu = host.widget("menu")
	await _key(KEY_ESCAPE)
	_page("", "start with selection: Escape belongs to the selection")
	_check(world.selected.is_empty(), "... cleared")

func _corner_checks() -> void:
	host.stop("minimap")
	world.catalog.load_catalog({"units": {}})
	_game(10)
	host.start("minimap")
	var map: Node = host.widget("minimap")
	var selection: Control = host.widget("selection").panel
	await _frames()
	var room := root.get_visible_rect().size
	_check(map.api.setting("on_right") == false and map.panel.position == Vector2(8, 8) \
		and map.api.menu.corner == 0.0, "minimap at the top left by default")
	await _click(map.side_switch)
	var at := _rect(map.panel)
	_check(map.api.setting("on_right") == true and at.end == room - Vector2(8, 8), "button: bottom right %s" % at)
	for switch in [map.fog_switch, map.side_switch]:
		var area := _rect(switch)
		_check(area.end.x <= at.position.x and area.position.y >= at.position.y and area.end.y <= at.end.y,
			"button left of the map %s" % area)
	for types in [1, 3, 10]:
		world.select(range(1, types + 1))
		await _frames()
		var shown := _rect(selection)
		_check(selection.visible and not shown.intersects(at) and not shown.intersects(_rect(map.side_switch)) \
			and is_equal_approx(shown.end.y, room.y - 8), "selection panel (%d types) clear: %s" % [types, shown])
	_check(selection.scale.x < 1.0, "10 types: shrunk %s" % selection.scale)
	world.set_map(Vector2(4096, 8192), "Tall map")
	await _frames()
	_check(_rect(map.panel).end == room - Vector2(8, 8), "new map size: stays in the corner")
	world.set_map(SIZE, "Test map")
	var file := ConfigFile.new()
	_check(file.load(host.settings.path) == OK and file.get_value("minimap", "on_right", null) == true, "saved")
	host.stop("minimap")
	await _frames()
	_check(selection.scale == Vector2.ONE, "without minimap full size again")
	host.start("minimap")
	map = host.widget("minimap")
	await _frames()
	_check(_rect(map.panel).end == room - Vector2(8, 8) and selection.scale.x < 1.0, "restart: on the right")
	await _click(map.side_switch)
	_check(map.panel.position == Vector2(8, 8) and map.side_switch.position.x > map.panel.size.x \
		and map.api.menu.corner == 0.0 and selection.scale == Vector2.ONE, "back to the left")
	world.select([])

# Screenshots as evidence: bar and menu, confirmation, end screen, minimap on the right.
func _render(folder: String) -> void:
	_game(10)
	var save := func(name: String):
		await _frames(30)
		_check(root.get_texture().get_image().save_png(folder.path_join(name + ".png")) == OK, "screenshot " + name)
	await _key(KEY_F10)
	_check(Input.mouse_mode == Input.MOUSE_MODE_CONFINED, "with display: pointer confined (%s)" % Input.mouse_mode)
	notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "with display: free without focus (%s)" % Input.mouse_mode)
	notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	_check(Input.mouse_mode == Input.MOUSE_MODE_CONFINED, "with display: confined with focus (%s)" % Input.mouse_mode)
	host.stop("menu")
	_check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "with display: widget off, free (%s)" % Input.mouse_mode)
	host.start("menu")
	menu = host.widget("menu")
	await _key(KEY_F10)
	await save.call("harness-menu")
	await _click(menu.panel.tiles["grab"])
	_check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "with display: pointer free")
	await _click(menu.panel.tiles["quit"])
	await save.call("harness-confirm")
	await _key(KEY_ESCAPE)
	host.settings.set_value("minimap", "on_right", true)
	world.select(range(1, 11))
	await save.call("harness-minimap-right")
	world.select([])
	world.phase = "over"
	world.game_changed.emit()
	await _frames(40)
	await save.call("harness-end")
	finished = true
