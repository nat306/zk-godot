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
