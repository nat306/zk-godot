extends SceneTree
# Original pictures from the foreign assets: loading, rejecting, fallback (tests/test_icons.py builds the fixture):
# godot --headless --path client --script res://host_test/icons_run.gd -- --fixture=<ordner>

const Host := preload("res://widgets/host/host.gd")
const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const Controls := preload("res://input/controls.gd")
const Commands := preload("res://state/commands.gd")
const ExternalAssets := preload("res://view/external_assets.gd")
const Portraits := preload("res://widgets/shared/portraits.gd")
const Tile := preload("res://widgets/shared/tile.gd")

var checks := 0
var failed := false
var finished := false  # a script error aborts a part without failing a check
var fixture := ""

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	print("ICONS %s: %s" % ["ok" if ok else "FAIL", text])
	failed = failed or not ok

func _frames(count := 4) -> void:
	for i in count:
		await process_frame

func _run() -> void:
	for name in ["keys.cfg", "widgets.cfg"]:
		DirAccess.remove_absolute("user://" + name)
	create_timer(60.0).timeout.connect(func(): quit(1))
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--fixture="):
			fixture = arg.trim_prefix("--fixture=")
	_loading()
	await _widgets(ExternalAssets.open(fixture, false), true)
	await _widgets(ExternalAssets.open(fixture, true), false)
	await _widgets(ExternalAssets.open(fixture.path_join("fehlt"), false), false)
	_check(finished, "all parts ran to the end")
	if not failed:
		print("ICONS OK: %d checks" % checks)
	quit(1 if failed else 0)

func _loading() -> void:
	var assets: RefCounted = ExternalAssets.open(fixture, false)
	var good: Texture2D = assets.icon("builds", "con")
	_check(good != null and good.get_size() == Vector2(96, 96), "good build picture")
	_check(assets.icon("builds", "con") == good, "loaded once")
	# Each entry points to an existing or tempting file; tests/test_icons.py creates them.
	for name in ["outside", "backslash", "absolute", "scheme", "wide", "empty_side", "heavy", "text", "suffix",
			"cut", "missing", "number", "unbekannt", ""]:
		_check(assets.icon("builds", name) == null, "rejected: '%s'" % name)
	_check(assets.icon("commands", "bold/move") != null, "command icon")
	_check(assets.icon("nichts", "con") == null, "unknown group")
	for broken in [5, {"dir": 5, "builds": {"con": "unitpics/con.png"}}, {"dir": "orig/", "builds": []},
			{"builds": {"con": "unitpics/con.png"}}, {"dir": "../", "builds": {"con": "outside.png"}}]:
		var other: RefCounted = ExternalAssets.open(fixture, false)
		other.manifest["icons"] = broken
		_check(other.icon("builds", "con") == null, "manifest rejected: %s" % [broken])
	_check(ExternalAssets.open(fixture, true).icon("builds", "con") == null, "--no-assets: nothing")
	_check(ExternalAssets.open(fixture.path_join("fehlt"), false).icon("builds", "con") == null, "without folder: nothing")
	var portraits := Portraits.new()
	_check(portraits.texture("con") == null and portraits.command_icon("move") == null,
		"without assets (headless): no pictures")
	portraits.assets = assets
	_check(portraits.texture("con") == good, "build picture for the defid, headless too")
	_check(portraits.texture("missing") == null and portraits.texture("") == null, "else fallback")
	_check(portraits.command_icon("move") == assets.icon("commands", "bold/move") and portraits.command_icon("move") != null
		and portraits.command_icon("") == null and portraits.command_icon("mystery") == null
		and portraits.command_icon("attack") == null, "command icon only with mapping and file")
	_check(portraits.command_icon("movestate", 0, 3) != null and portraits.command_icon("movestate", 0, 2) == null
		and portraits.command_icon("movestate", 3, 3) == null, "state picture only with a matching number of values")
	portraits.free()

# All tiles below node that satisfy f.
func _tiles(node: Node, f: Callable, out := []) -> Array:
	if node is Tile and node.is_visible_in_tree() and f.call(node):
		out.append(node)
	for child in node.get_children():
		_tiles(child, f, out)
	return out

func _widgets(assets: RefCounted, with: bool) -> void:
	var label := "with pictures" if with else "without pictures"
	var world := WorldState.new()
	var view := WorldView.new()
	var controls := Controls.new()
	var commands := Commands.new(world)
	commands.send = func(_msg): return true
	var portraits := Portraits.new()
	portraits.assets = assets
	portraits.state = world
	var host := Host.new()
	var hud := CanvasLayer.new()
	controls.keys = host.keys
	for node in [view, controls, portraits, host, hud]:
		root.add_child(node)
	view.setup(world)
	controls.setup(world, view, commands)
	host.setup({"state": world, "controls": controls, "commands": commands, "hud": hud, "view": view,
		"pictures": portraits})
	host.load_all()
	world.set_map(Vector2(4096, 4096), "Test map")
	world.catalog.load_catalog({"units": {
		"con": {"mobile": true, "builder": true, "build_options": ["staticmex", "solar"],
			"orders": ["move", "fight", "patrol", "stop", "repair"], "menu": "units"},
		"staticmex": {"extractor": true, "footprint": [48, 48]}, "solar": {"footprint": [80, 80]}}})
	world.catalog_changed.emit()
	world.apply_unit({"id": 1, "defid": "con", "team": 0, "pos": Vector3(100, 0, 100), "dir": 0.0,
		"visibility": "own"})
	world.phase = "running"
	world.game_changed.emit()
	world.select([1])
	var state := func(id: int, action: String, count: int, value: int, extra := {}):
		var states := []
		for i in count:
			states.append(str(i))
		var entry := {"id": id, "name": action, "action": action, "type": "icon_mode", "states": states,
			"value": value, "units": [1]}
		entry.merge(extra)
		return entry
	var instant := func(id: int, action: String, disabled := false):
		return {"id": id, "name": action, "action": action, "type": "icon", "disabled": disabled, "units": [1]}
	world.handle({"msg": "command_descs", "protocol_version": WorldState.PROTOCOL_VERSION, "units": [1], "commands": [
		state.call(10, "retreat", 4, 2), state.call(11, "repeat", 2, 1, {"mixed": true}),
		state.call(12, "movestate", 2, 0), state.call(13, "mystery", 2, 0),
		state.call(14, "apFlyState", 2, 1, {"disabled": true}), instant.call(20, "stopproduction", true),
		instant.call(21, "mystery2")]})
	await _frames(8)
	var orders: Control = host.widget("orders").panel
	var pic := func(name: String): return assets.icon("commands", name) if with else null
	_check(not with or pic.call("bold/move") != null, "fixture picture exists")
	var move: Control = orders.tiles["move"]
	_check(move.glyph == pic.call("bold/move") and move.icon == "move" and move.key != "",
		"%s: move, drawn symbol and key stay" % label)
	_check(orders.tiles["stop"].glyph == pic.call("bold/cancel"), "%s: stop" % label)
	var stop: Control = orders.tiles["stopproduction"]
	_check(stop.glyph == pic.call("bold/stopbuild") and stop.disabled and stop.short == "stop",
		"%s: disabled instant command" % label)
	_check(orders.tiles["mystery2"].glyph == null and orders.tiles["mystery2"].short == "myst",
		"%s: unknown command keeps the short name" % label)
	var retreat: Control = orders.state_tiles["retreat"]
	_check(retreat.glyph == pic.call("states/retreat_60") and retreat.icon == "retreat" and retreat.value == 2,
		"%s: state picture for the value" % label)
	var repeat: Control = orders.state_tiles["repeat"]
	_check(repeat.glyph == pic.call("states/repeat_on") and repeat.mixed and repeat.key != "",
		"%s: mixed, key stays" % label)
	_check(orders.state_tiles["movestate"].glyph == null, "%s: different number of values: no picture" % label)
	_check(orders.state_tiles["mystery"].glyph == null and orders.state_tiles["mystery"].icon == "state",
		"%s: unknown state" % label)
	var fly: Control = orders.state_tiles["apFlyState"]
	_check(fly.glyph == pic.call("states/fly_off") and fly.disabled, "%s: letter case, disabled" % label)
	# A value change swaps the picture.
	world.handle({"msg": "command_descs", "protocol_version": WorldState.PROTOCOL_VERSION, "units": [1],
		"commands": [state.call(10, "retreat", 4, 0)]})
	await _frames()
	_check(orders.state_tiles["retreat"].glyph == pic.call("states/retreat_off"), "%s: new value" % label)
	# Selection and build menu: build picture for the defid, without one the short name (headless).
	var build: Texture2D = assets.icon("builds", "staticmex")
	var face: Texture2D = assets.icon("builds", "con")
	_check((build != null and face != null) == with, "%s: build pictures in the fixture" % label)
	if with:
		_check(not _tiles(hud, func(t): return t.picture == face).is_empty(), "selection tile shows the build picture")
	host.widget("build_menu").api.menu.show_tab("units_mobile")
	await _frames()
	var shown := _tiles(hud, func(t): return t.picture != null)
	_check(shown.any(func(t): return t.picture == build) if with else shown.is_empty(),
		"%s: build menu shows build pictures or short names" % label)
	_check(not _tiles(hud, func(t): return t.picture == null and t.short == "sol").is_empty(),
		"%s: type without build picture keeps the short name" % label)
	host.free()
	for node in [hud, controls, view, portraits]:
		node.queue_free()
	await _frames()
	finished = true
