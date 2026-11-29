extends SceneTree
# Hotkeys of zk_keys.lua for commands and states the bridge reports, with the real widgets orders and
# build_menu, real input and key bindings, without a bridge (tests/test_hotkeys.py):
# godot --headless --path client --script res://host_test/hotkeys_run.gd

const Host := preload("res://widgets/host/host.gd")
const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const Commands := preload("res://state/commands.gd")
const Controls := preload("res://input/controls.gd")
const Portraits := preload("res://widgets/shared/portraits.gd")
const FIGHTER := 1
const BUILDER := 2
# action name -> [command id, type]
const COMMANDS := {
	"manualfire": [105, "icon_unit_or_map"], "airmanualfire": [38521, "icon_unit_or_map"],
	"oneclickwep": [35000, "icon"], "placebeacon": [35170, "icon_map"], "stopproduction": [13954, "icon"], "wait": [5, "icon"],
	"areaattack": [21, "icon_area"], "areaterramex": [39751, "icon_area"], "globalbuildcancel": [38101, "icon_area"],
	"firestate": [45, "icon_mode"], "pushpull": [35666, "icon_mode"], "wantonoff": [35670, "icon_mode"],
}
const STATES := {"firestate": ["Hold fire", "Return fire", "Fire at will"], "pushpull": ["Pull", "Push"],
	"wantonoff": ["Off", "On"]}

var checks := 0
var failed := false
var part_done := false
var finished := false
var sent: Array = []
var world: WorldState
var view: WorldView
var controls: Controls
var commands: Commands
var host: Host

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	print("HOTKEYS %s: %s" % ["ok" if ok else "FAIL", text])
	failed = failed or not ok

func _frames(count := 3) -> void:
	for i in count:
		await process_frame

func _run() -> void:
	for name in ["keys.cfg", "widgets.cfg"]:
		DirAccess.remove_absolute("user://" + name)
	root.size = Vector2i(1280, 720)
	create_timer(60.0).timeout.connect(func(): quit(1))
	_setup()
	await _frames()
	for part in ["bindings", "facing", "instant", "areas", "states", "fire_state"]:
		var before := checks
		var failed_before := failed
		failed = false
		part_done = false
		await call("_%s_checks" % part)
		if not part_done:
			_check(false, "part %s ran to its end" % part)
		if not failed:
			print("HOTKEYS PART %s OK: %d checks" % [part, checks - before])
		failed = failed or failed_before
	finished = true
	host.queue_free()
	await _frames()
	if not failed:
		print("HOTKEYS OK: %d checks" % checks)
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
	var pictures := Portraits.new()
	pictures.state = world
	for node in [view, controls, pictures, hud, host]:
		root.add_child(node)
	view.setup(world)
	controls.setup(world, view, commands)
	host.setup({"state": world, "controls": controls, "commands": commands, "hud": hud, "view": view,
		"pictures": pictures})
	host.load_all()
	_check(host.errors.is_empty(), "widgets without load errors: %s" % [host.errors])
	for node in [hud, controls, view, pictures]:
		host.tree_exited.connect(node.queue_free)
	world.phase = "running"
	world.set_map(Vector2(6144, 4096), "Test map")
	world.catalog.load_catalog({"units": {
		"raider": {"mobile": true, "orders": ["move", "stop"]},
		"builder": {"mobile": true, "builder": true, "build_options": ["solar"], "orders": ["move", "stop"]},
		"solar": {"footprint": [64, 64]}}})
	for entry in [[FIGHTER, "raider"], [BUILDER, "builder"]]:
		world.apply_unit({"id": entry[0], "defid": entry[1], "team": 0, "visibility": "own", "dir": 0.0,
			"pos": Vector3(1000 + 200 * entry[0], 0, 1000)})
	world.game_changed.emit()

# Select unit and report these commands for it; "name!" marks a disabled one, values: state name -> value.
func _offer(names: Array, unit := FIGHTER, values := {}) -> void:
	controls.cancel_mode()
	world.select([unit])
	var list := []
	for raw in names:
		var name: String = raw.trim_suffix("!")
		var entry := {"id": COMMANDS[name][0], "name": name, "action": name, "type": COMMANDS[name][1],
			"tooltip": "", "hidden": name == "wait", "disabled": raw.ends_with("!"), "units": [unit]}
		if STATES.has(name):
			entry.merge({"states": STATES[name], "value": values.get(name, 0)})
		list.append(entry)
	world.handle({"msg": "command_descs", "protocol_version": WorldState.PROTOCOL_VERSION, "units": [unit],
		"commands": list})
	await _frames()

# Press a key given like in widget.json ("Ctrl+S"); the messages sent because of it.
func _press(spec: String) -> Array:
	var binding: Dictionary = Host.Keys.parse(spec)
	var from := sent.size()
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = binding["code"]
		e.physical_keycode = binding["code"]
		e.ctrl_pressed = binding["mods"] & Host.Keys.CTRL != 0
		e.shift_pressed = binding["mods"] & Host.Keys.SHIFT != 0
		e.alt_pressed = binding["mods"] & Host.Keys.ALT != 0
		e.pressed = down
		root.push_input(e, true)
	await _frames()
	while not commands.outbox.is_empty():
		commands.pump()
		await process_frame
	return sent.slice(from).filter(func(m): return m["msg"] == "command")

func _sends(spec: String, name: String, text: String, params := [], queue := false) -> void:
	var got: Array = await _press(spec)
	var ok: bool = got.size() == 1 and got[0]["type"] == "cmd" and got[0]["cmd"] == COMMANDS[name][0] \
		and got[0]["params"].map(func(v): return int(v)) == params and got[0].get("queue", false) == queue
	_check(ok, "%s: %s sends %s %s: %s" % [text, spec, name, params, got])

func _silent(spec: String, text: String) -> void:
	var got: Array = await _press(spec)
	_check(got.is_empty() and controls.order == "", "%s: %s does nothing: %s %s" % [text, spec, got, controls.order])

func _bindings_checks() -> void:
	var keys := {"areaattack": ["Alt+A"], "areaterramex": ["Alt+W"], "globalbuildcancel": ["Alt+S"],
		"wait": ["Ctrl+W"], "uikey4": ["Ctrl+S"], "manualfire": ["D"], "orders.state_firestate": ["N"],
		"orders.state_wantonoff": ["O"], "build_menu.tab_units": ["N", "Shift+N"],
		"buildfacing_inc": ["Any+Insert", "[", "Shift+["], "buildfacing_dec": ["Any+Delete", "]", "Shift+]"]}
	for action in keys:
		_check(host.keys.specs(action) == keys[action], "binding %s %s" % [action, host.keys.specs(action)])
	# Only the one declared pair may share a key.
	var error: String = host.keys.define("other", ["N"], "global")
	_check(error != "", "a third action on N is a conflict: %s" % error)
	error = host.keys.rebind("orders.state_wantonoff", ["N"])
	_check(error != "", "another state on N is a conflict: %s" % error)
	# The units tab comes first on N, whichever of the two was registered first.
	var reversed: Object = Host.Keys.new()
	for action in ["orders.state_firestate", "build_menu.tab_units"]:
		reversed.define(action, ["N"], "global")
	var press := InputEventKey.new()
	press.keycode = KEY_N
	press.physical_keycode = KEY_N
	_check(reversed.resolve(press, "global") == "build_menu.tab_units", "tab first on N in reversed order")
	reversed.off["build_menu.tab_units"] = true
	_check(reversed.resolve(press, "global") == "orders.state_firestate", "fire state once the tab key is off")
	part_done = true

func _facing_checks() -> void:
	for turn in [["Insert", "buildfacing_inc"], ["Shift+Insert", "buildfacing_inc"], ["Ctrl+Insert", "buildfacing_inc"],
			["Delete", "buildfacing_dec"], ["Shift+Delete", "buildfacing_dec"], ["Alt+Delete", "buildfacing_dec"]]:
		await _offer([], BUILDER)
		controls.start_build("solar")
		var before: int = controls.placement.facing
		await _press(turn[0])
		var step := 1 if turn[1] == "buildfacing_inc" else 3
		_check(controls.placement.facing == posmod(before + step, 4),
			"%s while placing: facing %d -> %d" % [turn[0], before, controls.placement.facing])
		controls.cancel_mode()
		controls.placement.cancel()
	part_done = true

func _instant_checks() -> void:
	await _offer(["oneclickwep"])
	await _sends("D", "oneclickwep", "special weapon")
	await _sends("Shift+D", "oneclickwep", "special weapon, appended", [], true)
	await _offer(["oneclickwep!"])
	await _silent("D", "disabled special weapon")
	await _offer(["manualfire", "oneclickwep"])
	var got: Array = await _press("D")
	_check(got.is_empty() and controls.order == "manualfire", "D: manual fire comes first %s %s" % [got, controls.order])
	await _offer(["airmanualfire", "oneclickwep"])
	await _press("D")
	_check(controls.order == "airmanualfire", "D: air manual fire comes before the special weapon")
	await _offer(["placebeacon", "oneclickwep"])
	await _sends("D", "oneclickwep", "the special weapon comes before the beacon")
	_check(controls.order == "", "... no beacon placement started: %s" % controls.order)
	await _offer(["placebeacon", "oneclickwep!"])
	got = await _press("D")
	_check(got.is_empty() and controls.order == "placebeacon",
		"D: the beacon follows a disabled special weapon %s %s" % [got, controls.order])
	await _offer(["stopproduction"])
	await _sends("Ctrl+S", "stopproduction", "stop production")
	_check(world.selected == [FIGHTER], "... the selection stays %s" % [world.selected])
	await _offer([])
	var from := sent.size()
	var selected := world.selected.duplicate()
	await _press("Ctrl+S")
	_check(sent.slice(from).all(func(m): return m["msg"] != "command") and world.selected != selected,
		"Ctrl+S without stop production selects as before: %s" % [world.selected])
	await _offer(["stopproduction!"])
	selected = world.selected.duplicate()
	got = await _press("Ctrl+S")
	_check(got.is_empty() and world.selected != selected,
		"disabled stop production: nothing sent, the selection key acts: %s %s" % [got, world.selected])
	await _offer(["wait"])
	await _sends("Ctrl+W", "wait", "wait")
	await _sends("Ctrl+Shift+W", "wait", "wait, appended", [], true)
	await _offer([])
	await _silent("Ctrl+W", "wait not offered")
	var orders: Node = host.widget("orders")
	await _offer(["oneclickwep", "stopproduction"])
	for pair in [["oneclickwep", "D"], ["stopproduction", "Ctrl+S"]]:
		var tiles: Array = orders.panel.find_children("*", "Control", true, false).filter(
			func(c): return c.tooltip_text == "%s (%s)" % [pair[0], pair[1]])
		_check(tiles.size() == 1, "button %s shows the key %s: %d" % [pair[0], pair[1], tiles.size()])
	part_done = true

func _areas_checks() -> void:
	for pair in [["Alt+A", "areaattack"], ["Alt+W", "areaterramex"], ["Alt+S", "globalbuildcancel"]]:
		await _offer([pair[1]])
		var got: Array = await _press(pair[0])
		_check(got.is_empty() and controls.order == pair[1], "%s starts %s: %s %s" % [pair[0], pair[1], controls.order, got])
		await _offer([pair[1] + "!"])
		await _silent(pair[0], "disabled " + pair[1])
		await _offer([])
		await _silent(pair[0], pair[1] + " not offered")
	part_done = true

func _states_checks() -> void:
	await _offer(["pushpull"])
	await _sends("O", "pushpull", "impulse mode", [1])
	await _offer(["pushpull"], FIGHTER, {"pushpull": 1})
	var tile: Control = host.widget("orders").panel.state_tiles["pushpull"]
	_check(tile.tooltip_text.ends_with("(O)"), "impulse tile shows the key: %s" % tile.tooltip_text)
	await _offer([])
	await _offer(["wantonoff", "pushpull"])
	await _sends("O", "wantonoff", "on/off comes first", [1])
	await _offer([])
	await _silent("O", "neither state")
	part_done = true

func _fire_state_checks() -> void:
	var menu: RefCounted = host.widget("build_menu").api.menu
	await _offer(["firestate"])
	await _sends("N", "firestate", "fire state of a unit without unit tab", [1])
	_check(menu.tab == "", "... no tab opened")
	await _offer([], BUILDER)  # a new selection forgets the value just sent
	await _offer(["firestate"], FIGHTER, {"firestate": 2})
	await _sends("N", "firestate", "next value wraps", [0])
	# A tab with units wins over the fire state.
	world.catalog.menu["solar"] = {"tab": "units_mobile", "factory": "", "row": 0, "col": 0}
	world.catalog_changed.emit()
	await _offer(["firestate"], BUILDER)
	var got: Array = await _press("N")
	_check(got.is_empty() and menu.tab == "units_mobile", "N opens the units tab first: %s %s" % [menu.tab, got])
	menu.show_tab("")
	await _offer([])
	await _offer(["firestate"])
	await _sends("N", "firestate", "back to a unit without unit tab", [1])
	part_done = true
