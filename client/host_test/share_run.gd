extends SceneTree
# Player list and share menu with the real host, state and input, without a bridge (tests/test_share.py):
# godot --headless --path client --script res://host_test/share_run.gd [-- --shot=<png>]

const Host := preload("res://widgets/host/host.gd")
const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const Controls := preload("res://input/controls.gd")
const Commands := preload("res://state/commands.gd")
const ShareTile := preload("res://widgets/shared/share_tile.gd")

var world: WorldState
var controls: Controls
var host: Host
var menu: Control
var list: Control
var sent := []
var checks := 0
var failed := false
var finished := false

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	print("SHARE %s: %s" % ["ok" if ok else "FAIL", text])
	failed = failed or not ok

func _frames() -> void:
	for i in 3:
		await process_frame

func _setup() -> void:
	world = WorldState.new()
	var view := WorldView.new()
	controls = Controls.new()
	var commands := Commands.new(world)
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
	host.setup({"state": world, "controls": controls, "commands": commands, "hud": hud, "view": view, "pictures": null})
	host.load_all()
	for node in [hud, controls, view]:
		host.tree_exited.connect(node.queue_free)

func _press(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		root.push_input(event)
	await _frames()

func _click(control: Control, button := MOUSE_BUTTON_LEFT, mods := {}) -> void:
	var at := control.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = at
	motion.global_position = at
	root.push_input(motion)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.position = at
		event.global_position = at
		event.pressed = down
		event.alt_pressed = mods.get("alt", false)
		event.ctrl_pressed = mods.get("ctrl", false)
		event.shift_pressed = mods.get("shift", false)
		root.push_input(event)
	await _frames()

func _wait(ms: int) -> void:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		await process_frame

func _row(team: int, player: int, ally: int, name: String, actions: Array, extra := {}) -> Dictionary:
	return {"player": player, "team": team, "ally_team": ally, "name": name, "ai": player < 0, "me": false,
		"leader": player >= 0, "state": "", "actions": actions}.merged(extra, true)

func _players(friend: Array, extra := []) -> void:
	world.handle({"protocol_version": 8, "msg": "players", "players": [
		_row(0, 0, 0, "Commander", [], {"me": true, "ping": 40, "cpu": 20}),
		_row(2, 2, 0, "[b]Northwind[/b]", friend, {"ping": 120, "cpu": 55, "invite": 40}),
		_row(3, -1, 0, "CAI", ["units", "metal", "energy"]),
		_row(1, 1, 1, "Opponent", [], {"ping": 700, "cpu": 90, "state": "lagging"})] + extra})

func _start() -> void:
	var teams := []
	for i in 4:
		teams.append({"id": i, "ally_team": 1 if i == 1 else 0, "color": [0, 0, 1], "name": "t%d" % i, "ai": i == 3})
	world.handle({"protocol_version": 8, "msg": "hello", "map": "Test Map", "map_size": [4096, 4096], "my_team": 0,
		"my_ally_team": 0, "spectator": false, "teams": teams})
	world.handle({"protocol_version": 8, "msg": "game", "frame": 1, "phase": "running", "paused": false, "speed": 1.0})
	var units := []
	for i in 2:
		units.append({"id": 101 + i, "defid": "shieldraid", "team": 0, "pos": [900 + i * 60, 0, 900], "dir": 0.0,
			"visibility": "own", "hp": 1.0})
	var store := {"current": 212.5, "storage": 500, "income": 4.0, "expense": 3.0, "pull": 3.0}
	world.handle({"protocol_version": 8, "msg": "snapshot", "frame": 2, "units": units,
		"economy": {"metal": store, "energy": store.merged({"current": 340.0}, true)}})

func _tile(of: Control, key: String) -> ShareTile:
	return of.tiles.get(key)

func _shares() -> Array:
	return sent.filter(func(m): return m.get("msg") == "share")

func _last() -> Dictionary:
	return _shares().back() if not _shares().is_empty() else {}

# One gift takes at most SHARE_UNITS units: above that both buttons are off and say why.
func _limit(from_menu: ShareTile, from_list: ShareTile) -> void:
	var most: int = WorldState.SHARE_UNITS
	var units := []
	for i in most + 1:
		units.append({"id": 101 + i, "defid": "shieldraid", "team": 0, "pos": [900 + i % 20 * 60, 0, 900 + i / 20 * 60],
			"dir": 0.0, "visibility": "own", "hp": 1.0})
	var store := {"current": 212.5, "storage": 500, "income": 4.0, "expense": 3.0, "pull": 3.0}
	world.handle({"protocol_version": 8, "msg": "snapshot", "frame": 3, "units": units,
		"economy": {"metal": store, "energy": store}})
	var ids: Array = units.map(func(u): return u["id"])
	for tile in [from_menu, from_list]:
		var where := "menu" if tile == from_menu else "list"
		if where == "list":
			await _press(KEY_TAB)
		sent.clear()
		world.select(ids)
		await _frames()
		_check(world.selected.size() == most + 1 and tile.disabled and str(most) in tile.tooltip_text
			and "Too many" in tile.tooltip_text, "%s: too many units, button off: %s" % [where, tile.tooltip_text])
		await _click(tile)
		_check(not tile.armed(), "%s: too many units cannot be armed" % where)
		await _wait(400)
		await _click(tile)
		_check(_shares().is_empty() and world.selected.size() == most + 1, "%s: too many units, nothing sent" % where)
		world.select(ids.slice(0, most))
		await _frames()
		await _click(tile)
		await _wait(400)
		await _click(tile)
		_check(_shares().size() == 1 and _last()["units"].size() == most, "%s: the limit itself is given" % where)
		if where == "list":
			await _press(KEY_TAB)

func _run() -> void:
	root.size = Vector2i(1280, 720)
	_setup()
	await _frames()
	_check(host.errors.is_empty(), "widgets loaded: %s" % [host.errors])
	menu = host.widget("share_menu").panel
	list = host.widget("player_list").panel
	await _press(KEY_TAB)
	_check(not menu.card.visible and not list.card.visible, "nothing before a match")
	_start()
	_players(["units", "metal", "energy", "accept"])
	await _frames()
	_check(list.card.visible and list.rows.size() == 4, "list shows every row")
	_check(list.rows["2:2"].title() == "[b]Northwind[/b]" and list.rows["3:-1"].title() == "CAI (AI)", "names as data")
	_check(list.rows["0:0"].position.y < list.rows["1:1"].position.y, "own side first")
	_check(list.tiles.keys() == ["2:2", "3:-1"], "unit button only where offered: %s" % [list.tiles.keys()])
	var give := _tile(list, "2:2")
	await _click(give)
	await _wait(400)
	await _click(give)
	_check(_shares().is_empty() and not give.armed(), "nothing selected, nothing given")
	world.select([101, 102])
	await _frames()
	await _click(give)
	await _click(give)
	_check(give.armed() and _shares().is_empty(), "a double click only arms")
	await _wait(400)
	_players(["units", "metal", "energy", "accept"])
	await _frames()
	_check(_tile(list, "2:2") == give and give.armed(), "an update keeps the armed button")
	await _click(give, MOUSE_BUTTON_RIGHT)
	_check(not give.armed() and _shares().is_empty(), "right click disarms")
	await _click(give)
	world.select([101])
	await _frames()
	_check(not give.armed(), "another selection disarms")
	await _click(give)
	await _wait(400)
	world.select([102])
	await _frames()
	_check(not give.armed(), "list: as many other units disarm")
	await _click(give)
	_check(_shares().is_empty() and give.armed(), "list: the next press only arms again")
	world.select([101])
	await _frames()
	await _click(give)
	await _wait(400)
	await _click(list.fold)
	_check(not list.scroll.visible and not give.armed(), "folding hides and disarms")
	await _click(list.fold)
	await _click(give)
	await _wait(4300)
	_check(not give.armed(), "arming runs out")
	await _click(give)
	await _wait(400)
	await _click(give)
	_check(_shares().size() == 1 and _last()["action"] == "units" and _last()["units"] == [101]
		and _last()["team"] == 2 and _last()["player"] == 2 and not _last().has("amount"), "units given: %s" % [_last()])
	_check(world.selected.is_empty(), "selection cleared after giving")
	sent.clear()
	await _press(KEY_TAB)
	_check(menu.card.visible and menu.rows.size() == 2, "Tab opens, rows with something to do")
	var metal := _tile(menu, "2:2:metal")
	await _click(metal)
	_check(_last().get("amount") == 100 and _last().get("action") == "metal", "100 metal")
	await _click(metal, MOUSE_BUTTON_LEFT, {"ctrl": true})
	_check(_last().get("amount") == 20, "Ctrl 20")
	await _click(_tile(menu, "3:-1:energy"), MOUSE_BUTTON_LEFT, {"shift": true})
	_check(_last().get("amount") == 500 and _last().get("action") == "energy" and _last().get("player") == -1, "Shift 500")
	sent.clear()
	await _click(metal, MOUSE_BUTTON_LEFT, {"alt": true})
	_check(metal.armed() and _shares().is_empty(), "everything asks first")
	await _wait(400)
	await _click(metal)
	_check(not metal.armed() and _last().get("amount") == 100, "without Alt only 100, disarmed")
	await _click(metal, MOUSE_BUTTON_LEFT, {"alt": true})
	await _wait(400)
	await _click(metal, MOUSE_BUTTON_LEFT, {"alt": true})
	_check(_last().get("amount") == 10000000, "everything after the second press")
	sent.clear()
	var units := _tile(menu, "3:-1:units")
	await _click(units)
	_check(units.disabled and not units.armed() and _shares().is_empty(), "no units selected")
	world.select([102])
	await _frames()
	var accept := _tile(menu, "2:2:accept")
	await _click(accept)
	_check(accept.armed() and _shares().is_empty(), "accept asks first")
	await _press(KEY_TAB)
	await _press(KEY_TAB)
	_check(menu.card.visible and not accept.armed(), "closing disarms")
	await _click(accept)
	await _wait(400)
	await _click(accept)
	_check(_shares().size() == 1 and _last()["action"] == "accept" and not _last().has("amount"), "accepted")
	await _click(accept)
	await _wait(400)
	_players(["units", "metal", "energy", "invite"])
	await _frames()
	_check(not menu.tiles.has("2:2:accept") and _tile(menu, "2:2:invite") != null
		and not _tile(menu, "2:2:invite").armed(), "a changed offer is a new, disarmed button")
	sent.clear()
	await _click(units)
	await _wait(400)
	world.select([101])
	await _frames()
	_check(not units.armed(), "menu: as many other units disarm")
	await _click(units)
	_check(_shares().is_empty() and units.armed(), "menu: the next press only arms again")
	world.select([102])
	await _frames()
	await _click(units)
	await _wait(400)
	await _click(units)
	_check(_shares().size() == 1 and _last()["units"] == [102] and world.selected.is_empty(), "units from the menu")
	await _limit(units, _tile(list, "2:2"))
	_check(not world.share_message("kick", 2, 2).size() > 0 and world.share_message("metal", 2, 2).is_empty(),
		"the state offers only listed actions and needs an amount")
	for path in OS.get_cmdline_user_args():
		if path.begins_with("--shot="):
			world.select([101])
			_players(["units", "metal", "energy", "accept"], [_row(4, -1, 0, "Gone", [], {"state": "dead", "ai": false})])
			await _frames()
			await _click(_tile(menu, "2:2:accept"))
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(path.trim_prefix("--shot="))
	await _click(menu.close)
	_check(not menu.card.visible, "the cross closes")
	await _press(KEY_TAB)
	world.handle({"protocol_version": 8, "msg": "game", "frame": 9, "phase": "over", "paused": false, "speed": 1.0})
	await _frames()
	_check(not menu.card.visible, "closes at game over")
	world.clear()
	await _frames()
	_check(not list.card.visible and list.rows.is_empty() and list.tiles.is_empty(), "empty after the connection ends")
	host.queue_free()
	await _frames()
	finished = true
	if failed:
		print("SHARE FAIL")
	else:
		print("SHARE OK: %d checks" % checks)
	quit(1 if failed else 0)
