extends "res://host_test/reach_run.gd"
# Build helpers (tests/test_build_helpers.py): time left over constructions (widgets/build_eta), the icon dragged
# out of the build queue (widgets/build_menu/drag_icon.gd), antinuke coverage while a nuke aims and the reach rings
# of a missile silo (view/reach_overlay.gd). Same scene and messages as reach_run.gd. --part=<name> runs one part.

const Nuke := preload("res://state/nuke_intercept.gd")

func _types(units: Dictionary) -> void:
	_send("catalog", {"units": units, "weapons": {}, "menu": {
		"raider": {"tab": "units_factory", "factory": "factory", "row": 1, "col": 1}}})

func _part_eta() -> void:
	var widget: Node = main.host.widget("build_eta")
	_check(widget != null, "widget loaded: %s" % [main.host.errors])
	var Estimate: Script = widget.get_script().get_script_constant_map()["Estimate"]
	var e: RefCounted = Estimate.new(0.0, 0.1)
	e.sample(1.0, 0.2)
	_check(e.left == null and Estimate.text(e.left) == "?", "the first rate only starts the estimate")
	e.sample(2.0, 0.3)
	_check(e.left != null and absf(e.left - 7.0) < 0.001 and not e.negative, "rest / rate: %s" % [e.left])
	e.sample(3.0, 0.4)
	_check(absf(e.left - 6.0) < 0.001, "smoothed with the previous estimate: %s" % [e.left])
	e.sample(3.4, 0.45)
	_check(absf(e.left - 6.0) < 0.001, "samples closer than half a second are ignored")
	e.sample(4.0, 0.3)
	_check(e.negative and absf(e.left - 3.0) < 0.001, "reclaim counts down to nothing: %s" % [e.left])
	e.sample(7.0, 0.3)
	_check(e.left == null, "standing still forgets the estimate")
	var s: RefCounted = Estimate.new(0.0, 0.0, true)
	s.sample(30.0, 0.1)
	s.sample(45.0, 0.2)
	_check(s.left == null, "stockpile: sampled once a second at most")
	s.sample(60.0, 0.2)
	_check(s.left != null and absf(s.left - 8.0) < 0.001, "stockpile seconds from frames: %s" % [s.left])
	s.sample(90.0, 0.05)
	_check(s.left == null, "a finished missile starts over")
	_check(Estimate.text(125.9) == "2:05" and Estimate.text(0.0) == "0:00", "m:ss")

	_types({"solar": _type({"footprint": [80, 80]}), "staticnuke": _type(), "terraunit": _type()})
	for step in 4:
		var progress := 0.1 + 0.1 * step
		main.state.set_frame(30 * (step + 1))
		_send("snapshot", {"frame": 30 * (step + 1), "units": [
			_unit(1, "solar", 4000, 4000, {"build": progress}),
			_unit(2, "solar", 4100, 4000, {"visibility": "ally", "build": progress}),
			_enemy(3, "solar", 4200, 4000, {"build": progress}),
			_unit(4, "staticnuke", 4000, 4100, {"stockpile": progress}),
			_unit(5, "solar", 4100, 4100),
			_unit(6, "terraunit", 4100, 4200, {"build": progress}),
			_enemy(7, "staticnuke", 4200, 4100, {"stockpile": progress})]})
		await _frames()
	var keys: Array = widget.tracked.keys()
	keys.sort()
	_check(keys == [[1, false], [2, false], [4, true]], "own and allied work only: %s" % [keys])
	_check(widget.tracked[[1, false]]["estimate"].left != null and widget.tracked[[4, true]]["estimate"].left != null,
		"both kinds have a time")
	var camera: Camera3D = main.view.camera
	camera.place(Vector3(4050, 0, 4050), 900.0, 0.0, 60.0)
	camera.fixed = true
	camera.look_at_from_position(Vector3(4050, 900, 4600), Vector3(4050, 0, 4050))
	var chips: Array = widget.chips(camera)
	_check(chips.size() == 3, "a chip per tracked unit: %s" % [chips])
	_check(chips.any(func(c): return c["missile"] and ":" in c["text"]), "the stockpile chip shows the missile")
	camera.look_at_from_position(Vector3(4050, 1600, 5000), Vector3(4050, 0, 4050))
	_check(widget.chips(camera).is_empty(), "hidden from 1500 elmos above the ground")
	var before: int = widget.sampled
	_send("game", {"phase": "running", "frame": before + 60, "paused": true})
	await _frames()
	_check(widget.sampled == before, "nothing is sampled while paused")
	_send("game", {"phase": "running", "frame": before + 61})
	_send("snapshot", {"frame": before + 62, "units": [_unit(1, "solar", 4000, 4000)]})
	await _frames()
	_check(widget.tracked.is_empty(), "finished and vanished units lose their chip: %s" % [widget.tracked.keys()])

func _mouse(at: Vector2, pressed = null) -> void:
	var e: InputEventMouse
	if pressed == null:
		e = InputEventMouseMotion.new()
		e.button_mask = MOUSE_BUTTON_MASK_LEFT
	else:
		e = InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		e.pressed = pressed
	e.position = at
	e.global_position = at
	root.push_input(e, true)
	await _frames()

# Build progress as the bridge sends it (--samples=<json>: build time -> one value per 6 game frames, from 0.1).
func _part_eta_sent() -> void:
	var widget: Node = main.host.widget("build_eta")
	_check(widget != null, "widget loaded: %s" % [main.host.errors])
	var Estimate: Script = widget.get_script().get_script_constant_map()["Estimate"]
	var path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--samples="):
			path = a.substr(10)
	var sent: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	_check(sent is Dictionary and sent.size() == 3, "samples read")
	if not sent is Dictionary:
		return
	for key in sent:
		var total := float(key)
		var values: Array = sent[key]
		var e: RefCounted = Estimate.new(0.0, values[0])
		var unknown := 0
		var worst := 0.0
		for i in range(1, values.size()):
			var time := i * 6 / 30.0
			e.sample(time, values[i])
			if time < 2.0:  # the first rate only starts the estimate
				continue
			if e.left == null:
				unknown += 1
				continue
			var truth := (1.0 - 0.1) * total - time
			# The estimate belongs to the last accepted sample, at most 0.6 s ago.
			worst = maxf(worst, absf(e.left - truth) / truth)
		_check(unknown == 0, "%s s: never unknown after 2 s: %d" % [key, unknown])
		_check(worst < 0.01 and not e.negative, "%s s: within 1 %%: %.4f" % [key, worst])

func _part_drag() -> void:
	_types({"factory": _type({"factory": true, "builder": true, "build_options": ["raider"]}),
		"raider": _type({}, true)})
	_send("snapshot", {"frame": 10, "units": [_unit(1, "factory", 4000, 4000,
		{"queue": [{"def": "raider", "count": 4}]})]})
	main.state.selected = [1]
	main.state.selection_changed.emit()
	await _frames(4)
	var panel: Control = main.host.widget("build_menu").panel
	_check(panel.visible and not panel.queue_tiles.is_empty(), "factory queue shown")
	var tile: Control = panel.queue_tiles[0]
	var home: Vector2 = tile.get_global_transform_with_canvas() * (tile.size / 2.0)
	var away := home + Vector2(300, -200)
	var drag: Control = panel.drag
	await _mouse(home, true)
	_check(not drag.visible, "pressing shows nothing")
	await _mouse(home + Vector2(4, 4))
	_check(not drag.visible, "nothing over the field itself")
	await _mouse(away)
	_check(drag.visible and drag.count == 4, "icon with the count away from the field: %d" % drag.count)
	var centre: Vector2 = drag.get_global_transform_with_canvas() * (drag.size / 2.0)
	_check(centre.distance_to(away) < 1.5 and drag.size == tile.size, "centred on the pointer: %s" % [centre])
	_check(drag.mouse_filter == Control.MOUSE_FILTER_IGNORE, "the icon takes no input")
	await _mouse(home)
	_check(not drag.visible, "hidden back over the field")
	await _mouse(away)
	await _mouse(away, false)
	_check(not drag.visible, "gone on release")
	await _mouse(home, true)
	await _mouse(away)
	_send("snapshot", {"frame": 20, "units": [_unit(1, "factory", 4000, 4000, {"queue": []})]})
	await _frames(4)
	_check(not drag.visible, "gone when the dragged field disappears")

func _part_silo() -> void:
	var placement: RefCounted = main.controls.placement
	main.state.selected = []
	placement.start("staticmissilesilo")
	placement.aim(Vector3(3003, 0, 3005))
	var at: Vector3 = placement.position
	reach.update_cursor("", null, placement, false)
	_check(_plain("cursor") == [[at.x, at.z, 3500.0], [at.x, at.z, 6000.0]], "tacnuke and seismic reach at the build site: %s"
		% [_plain("cursor")])
	_check(reach.rings["cursor"][0][3].r == 1.0 and reach.rings["cursor"][1][3].g == 1.0, "red inside, green outside")
	_check(_mesh_ok("cursor"), "drawn")
	var builds: int = reach.builds["cursor"]
	reach.update_cursor("", null, placement, false)
	_check(reach.builds["cursor"] == builds, "unchanged rings are not rebuilt")
	_check(reach.settings.set_value("reach", "silo_advanced", true) == "", "setting accepted")
	reach.update_cursor("", null, placement, false)
	_check(reach.rings["cursor"].map(func(r): return r[2]) == [3500.0, 6000.0, 3675.0, 1500.0, 600.0],
		"advanced radii")
	reach.settings.reset("reach", "silo_advanced")
	placement.start("solar")
	placement.aim(Vector3(3003, 0, 3005))
	reach.update_cursor("", null, placement, false)
	_check(reach.rings["cursor"].is_empty(), "no rings for other buildings")

func _part_antinuke() -> void:
	# GetNukeIntercepted: silo at the origin, flight along +x to 1000, radius 100.
	var hit := func(x: float, z: float) -> bool:
		return Nuke.intercepted(Vector2(x, z), Vector2.ZERO, Vector2(1000, 0), 100.0)
	_check(hit.call(500.0, 99.0) and not hit.call(500.0, 101.0), "beside the flight")
	_check(hit.call(1099.0, 0.0) and not hit.call(1101.0, 0.0), "behind the target")
	_check(hit.call(-99.0, 0.0) and not hit.call(-101.0, 0.0), "behind the silo")
	_check(Nuke.intercepted(Vector2(500, 600), Vector2(500, 500), Vector2(500, 2000), 150.0), "any direction")
	_check(Nuke.intercepted(Vector2(50, 0), Vector2.ZERO, Vector2.ZERO, 100.0), "target on the silo")

	_types({"staticnuke": _type(), "staticantinuke": _type({"coverage": 2500}), "solar": _type()})
	var units := [_unit(1, "staticnuke", 1000, 1000),
		_enemy(2, "staticantinuke", 4000, 2000), _enemy(3, "staticantinuke", 4000, 7900),
		_enemy(4, "staticantinuke", 6000, 3000, {"build": 0.5}),
		_unit(5, "staticantinuke", 2000, 6000), _unit(6, "staticantinuke", 6000, 6000,
			{"visibility": "ally", "build": 0.2})]
	_snap(units)
	await _settle()
	main.state.selected = [1]
	var target := Vector3(7000, 0, 1000)
	var placement: RefCounted = main.controls.placement
	reach.update_cursor("", null, placement, false)
	_check(reach.rings["intercept"].is_empty() and reach.flight.drawn.is_empty(), "nothing without aiming")
	reach.update_cursor("attack", target, placement, false)
	var colours := {}
	for r in reach.rings["intercept"]:
		colours[[r[0], r[1]]] = r[3]
	_check(colours.size() == 3 and colours.get([4000.0, 2000.0]) == Overlay.STOPPED
		and colours.get([4000.0, 7900.0]) == Overlay.CLEAR and colours.get([6000.0, 3000.0]) == Overlay.MAYBE,
		"enemy coverage by effect: %s" % [colours])
	_check(reach.rings["intercept"].all(func(r): return r[2] == 2500.0) and _mesh_ok("intercept"), "coverage radius")
	_check(reach.flight.drawn.size() == 1 and reach.flight.drawn[0]["colour"] == Overlay.STOPPED
		and reach.flight.drawn[0]["points"] == [Vector2(1000, 1000), Vector2(7000, 1000)]
		and reach.flight.mesh != null, "red flight line from the silo to the target")
	# Only the unfinished one in the way, then none.
	_snap([units[0], units[2], units[3]], [[3, 1], [4, 1], [3, 2], [4, 2]])
	for i in 12:
		main.state.set_frame(main.state.frame + 1)
		reach.update(0.3)
	reach.update_cursor("attack", target, placement, false)
	_check(reach.rings["intercept"].size() == 2 and reach.flight.drawn[0]["colour"] == Overlay.MAYBE,
		"orange when only an unfinished antinuke is in the way (the destroyed one forgotten): %s" % [reach.rings["intercept"]])
	reach.update_cursor("attack", Vector3(1000, 0, 2000), placement, false)
	_check(reach.flight.drawn[0]["colour"] == Overlay.CLEAR, "green flight past all coverage")
	reach.update_cursor("attack", Vector3(1000, 0, 2000), placement, false, 3)
	_check(reach.flight.drawn[0]["points"][1] == Vector2(4000, 7900), "aiming at a unit flies to its centre")
	reach.update_cursor("move", target, placement, false)
	_check(reach.rings["intercept"].is_empty() and reach.flight.mesh == null, "gone with another order")
	# Allied coverage while an antinuke is selected or placed.
	_snap(units)
	await _settle()
	main.state.selected = [5]
	reach.update_cursor("attack", target, placement, false)
	_check(_plain("intercept") == [[2000.0, 6000.0, 2500.0], [6000.0, 6000.0, 2500.0]]
		and reach.flight.drawn.is_empty(), "selected antinuke: allied coverage only")
	_check(reach.rings["intercept"].any(func(r): return r[3] == Overlay.UNFINISHED), "unfinished one dimmed")
	main.state.selected = [1]
	placement.start("staticantinuke")
	reach.update_cursor("", null, placement, false)
	_check(reach.rings["intercept"].size() == 2, "placing an antinuke shows the allied coverage")

# ---- Build helpers while placing (ZKG-188). Expectations follow the Zero-K widgets gui_persistent_build_height.lua,
# unit_building_starter.lua and init_autofirstbuildfacing.lua (v1.14.10.3).

var sent: Array = []

func _builder_scene(units: Array) -> void:
	main.commands.send = func(msg):
		sent.append(msg)
		return true
	_types({"con": _type({"builder": true, "build_options": ["solar", "odd", "pad", "staticmex"]}, true),
		"solar": _type({"footprint": [64, 64]}), "odd": _type({"footprint": [48, 80]}),
		"pad": _type({"footprint": [64, 64], "floats": true}),
		"staticmex": _type({"footprint": [48, 48], "extractor": true})})
	_send("snapshot", {"frame": 10, "units": units})
	main.state.selected = units.map(func(u): return int(u["id"]))
	main.state.selection_changed.emit()
	await _frames()

# A real key press or release, so that held keys are seen as well.
func _key_event(code: Key, down: bool, shift := false) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.shift_pressed = shift
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	await _frames()

func _tap(code: Key) -> void:
	await _key_event(code, true)
	await _key_event(code, false)

func _wheel_event(button: MouseButton, alt := true) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.alt_pressed = alt
	e.pressed = true
	e.factor = 1.0
	e.position = Vector2(640, 360)
	root.push_input(e, true)
	await _frames()

# Place at a ground point; the build messages this sent.
func _build_at(point: Vector3, keep := true) -> Array:
	var from := sent.size()
	main.controls.place_at(point, keep)
	for i in 20:
		if main.commands.outbox.is_empty():
			break
		main.commands.pump()
		await process_frame
	return sent.slice(from).filter(func(m): return m["msg"] == "command" and m["type"] == "build")

func _part_height() -> void:
	await _builder_scene([_unit(1, "con", 1000, 4000)])
	var controls: Node = main.controls
	var placement: RefCounted = controls.placement
	var point := Vector3(3003, 0, 3005)
	controls.start_build("solar")
	_check(not placement.height_mode() and placement.height == 40, "off at first, default height 40")
	await _tap(KEY_C)
	_check(placement.height == 40 and placement.active(), "raise does nothing while the mode is off")
	var got: Array = await _build_at(point)
	_check(got.size() == 1 and not got[0].has("height") and not got[0].has("start_only"), "plain order: %s" % [got])
	await _tap(KEY_B)
	_check(placement.height_mode() and placement.active(), "B switches the height mode on")
	await _tap(KEY_C)
	await _tap(KEY_C)
	await _tap(KEY_V)
	_check(placement.height == 60, "steps of 20: %d" % placement.height)
	got = await _build_at(point)
	_check(got.size() == 1 and int(got[0].get("height", -1)) == 60, "the order carries the height: %s" % [got])
	_check(placement.forces_height(), "a height other than 0 terraforms, no row")
	for i in 3:
		await _tap(KEY_V)
	got = await _build_at(point)
	_check(placement.height == 0 and not placement.forces_height() and got.size() == 1
		and int(got[0].get("height", -1)) == 0, "height 0 is sent, the engine test decides: %s" % [got])
	await _tap(KEY_V)
	controls.start_build("odd")
	_check(placement.height_mode() and placement.height == 40, "another building: own height, mode stays")
	placement.aim(point)
	# 48 x 80 elmos: 3 and 5 squares of 16, both odd: floor((p + 8 - 8) / 16) * 16 + 8.
	_check(placement.position.x == 3000.0 and placement.position.z == 3000.0, "odd footprint: %s" % [placement.position])
	placement.rotate(1)
	controls.start_build("solar")
	_check(placement.height == -20, "height remembered per building: %d" % placement.height)
	placement.aim(point)
	_check(placement.position.x == 3008.0 and placement.position.z == 3008.0, "even footprint: %s" % [placement.position])
	await _tap(KEY_B)
	_check(not placement.height_mode(), "B switches it off again")
	var zoom: float = main.view.camera.distance_goal
	await _wheel_event(MOUSE_BUTTON_WHEEL_UP)
	_check(placement.height_mode() and placement.height == -20, "first notch only switches on: %d" % placement.height)
	await _wheel_event(MOUSE_BUTTON_WHEEL_UP)
	_check(placement.height == 0, "Alt+wheel raises: %d" % placement.height)
	await _wheel_event(MOUSE_BUTTON_WHEEL_DOWN)
	_check(placement.height == -20, "Alt+wheel lowers: %d" % placement.height)
	_check(main.view.camera.distance_goal == zoom, "no zoom meanwhile")
	await _wheel_event(MOUSE_BUTTON_MIDDLE)
	_check(not placement.height_mode(), "Alt+middle button switches")
	await _wheel_event(MOUSE_BUTTON_MIDDLE)
	_check(placement.height_mode(), "and back")
	controls.cancel_mode()
	controls.start_build("solar")
	_check(not placement.height_mode(), "leaving the build command ends the mode")
	# Extractor: in height mode the closest spot at any distance.
	_send("mex_spots", {"spots": [[5000, 0, 5000, 2]]})
	controls.start_build("staticmex")
	placement.aim(point)
	_check(not placement.valid, "extractor away from spots is not placed")
	await _tap(KEY_B)
	placement.aim(point)
	_check(placement.valid and placement.position.x == 5000.0, "height mode snaps to it: %s" % [placement.position])
	# Floating building over water: height counts from the surface, 0 becomes 2.
	placement.ground = func(p): return Vector3(p.x, -30.0, p.z)
	controls.start_build("pad")
	placement.aim(point)
	placement.height = 0
	_check(placement.floating() and placement.level() == 2.0 and placement.forces_height(), "floating level")
	controls.start_build("solar")
	placement.aim(point)
	placement.height = 40
	_check(placement.level() == 10.0, "ground plus height: %s" % [placement.level()])
	controls.cancel_mode()
	# ZK option "enterSetHeightWithB" off: always in height mode, B stays with the build menu.
	_check(controls.settings.set_value(controls.SETTINGS_ID, "enterSetHeightWithB", false) == "", "set option")
	_check(controls.settings.set_value(controls.SETTINGS_ID, "altMouseToSetHeight", false) == "", "set option")
	await _frames()
	controls.start_build("solar")
	_check(placement.height_mode() and main.host.keys.off.has("buildheight_toggle"), "always on, B released")
	var before: int = placement.height
	await _wheel_event(MOUSE_BUTTON_WHEEL_UP)
	_check(placement.height == before, "Alt+wheel off by option")
	controls.settings.reset(controls.SETTINGS_ID, "enterSetHeightWithB")
	controls.settings.reset(controls.SETTINGS_ID, "altMouseToSetHeight")

func _part_starter() -> void:
	await _builder_scene([_unit(1, "con", 1000, 4000)])
	var controls: Node = main.controls
	var spots: Array = range(5).map(func(i): return Vector3(2000 + 256 * i, 0, 3008))  # a queued site is taken
	controls.start_build("solar")
	var got: Array = await _build_at(spots[0])
	_check(got.size() == 1 and not got[0].has("start_only"), "without Q: %s" % [got])
	for shift in [false, true]:
		await _key_event(KEY_SHIFT, shift, shift)
		await _key_event(KEY_Q, true, shift)
		got = await _build_at(spots[2 if shift else 1])
		_check(got.size() == 1 and got[0].get("start_only") == true, "Q held, shift %s: %s" % [shift, got])
		_check(controls.placement.active() and main.state.selected == [1], "Q changes nothing else")
		await _key_event(KEY_Q, false, shift)
	await _key_event(KEY_SHIFT, false)
	got = await _build_at(spots[3])
	_check(got.size() == 1 and not got[0].has("start_only"), "released: %s" % [got])
	await _tap(KEY_B)
	await _key_event(KEY_Q, true)
	got = await _build_at(spots[4])
	_check(got.size() == 1 and got[0].get("start_only") == true and got[0].has("height"), "with height: %s" % [got])
	await _key_event(KEY_Q, false)

# init_autofirstbuildfacing.lua l.70-86 on an 8192 x 8192 map: 0 south, 1 east, 2 north, 3 west.
func _part_facing() -> void:
	await _builder_scene([_unit(1, "con", 1000, 4000)])
	var controls: Node = main.controls
	var placement: RefCounted = controls.placement
	for entry in [[[1000, 4000], 1], [[7000, 4000], 3], [[4000, 1000], 0], [[4000, 7000], 2]]:
		_send("snapshot", {"frame": 20 + entry[1], "units": [_unit(1, "con", entry[0][0], entry[0][1])]})
		controls.reset()
		placement.facing = (entry[1] + 2) % 4
		controls.start_build("solar")
		_check(placement.facing == entry[1], "units at %s face %d: %d" % [entry[0], entry[1], placement.facing])
		controls.cancel_mode()
	# Mean of all own units; allies do not count.
	_send("snapshot", {"frame": 30, "units": [_unit(1, "con", 1000, 4000), _unit(2, "con", 7800, 4000),
		_unit(3, "con", 7800, 4000), _unit(4, "con", 100, 4000, {"visibility": "ally"})]})
	controls.reset()
	controls.start_build("solar")
	_check(placement.facing == 3, "mean of the own units: %d" % placement.facing)
	placement.rotate(1)
	controls.start_build("odd")
	_check(placement.facing == 0, "only once per match: %d" % placement.facing)
	controls.cancel_mode()
	_check(controls.settings.set_value(controls.SETTINGS_ID, "auto_first_facing", false) == "", "set option")
	controls.reset()
	placement.facing = 0
	controls.start_build("solar")
	_check(placement.facing == 0, "off by option: %d" % placement.facing)
	controls.settings.reset(controls.SETTINGS_ID, "auto_first_facing")
