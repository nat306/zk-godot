extends "res://host_test/reach_run.gd"
# World marks (tests/test_world_marks.py): widgets highlight_geos, missile_impacts and sudden_death.

const MapMarks := preload("res://widgets/shared/map_marks.gd")
const Lines := preload("res://widgets/shared/pixel_lines.gd")

var sent: Array = []

func _widget(id: String) -> Node:
	var widget: Node = main.host.widget(id)
	_check(widget != null, "widget loaded: %s %s" % [id, main.host.errors])
	return widget

func _frame(frame: int, fields := {}) -> void:
	main.state.set_frame(frame)
	_send("snapshot", fields.merged({"frame": frame, "units": []}))

func _part_geos() -> void:
	var widget := _widget("highlight_geos")
	main.commands.send = func(msg): sent.append(msg); return true
	_send("catalog", {"units": {"con": _type({"builder": true, "build_options": ["staticmex", "energygeo"]}, true),
		"raider": _type({}, true), "jumpscout": _type({}, true), "staticmex": _type({"extractor": true}),
		"energygeo": _type({"footprint": [64, 64]})}, "weapons": {}, "menu": {}})
	_send("mex_spots", {"spots": [], "geos": [[1000, 50, 2000], [6000, 0, 6000], [1, 2], "x"]})
	await _frames()
	_check(widget.pillars.size() == 2, "a pillar per valid spot: %d" % widget.pillars.size())
	var path: PackedVector3Array = widget.pillars[0].points
	_check(path[0] == Vector3(1000, 50, 2000) and path[1] == Vector3(1000, 1050, 2000)
		and widget.pillars[0].width == 20.0 and widget.pillars[0].colour == Color(1, 1, 0), "yellow 1000 elmo pillar")
	_check(not widget.api.world.visible and MapMarks.lines().is_empty(), "hidden in a running game")
	var minimap := _widget("minimap")
	await _frames()
	var draws := []
	minimap.view.draw.connect(func(): draws.append(minimap.marks_seen))
	_send("game", {"phase": "pregame", "frame": 0})
	main.state.set_frame(0)
	await _frames()
	_check(MapMarks.version in draws, "the minimap redraws with the marks: %s" % [draws])
	_check(widget.api.world.visible and MapMarks.lines().size() == 4, "shown before the first frame")
	var cross: Array = MapMarks.lines()[0]["points"]
	_check(cross == [Vector2(880, 1880), Vector2(1120, 2120)] and MapMarks.lines()[0]["width"] == 2.0
		and MapMarks.lines()[0]["colour"] == Color(1, 1, 0, 0.7), "minimap cross: %s" % [cross])
	_send("game", {"phase": "running", "frame": 5})
	await _frames()
	_check(not widget.api.world.visible and MapMarks.lines().is_empty(), "hidden again")
	widget.api.intents.start_build("energygeo")
	_snap([_unit(1, "con", 800, 2000)])
	main.state.select([1])
	widget.api.intents.start_build("energygeo")
	await _frames()
	_check(widget.api.world.visible, "shown while placing the plant")
	widget.api.intents.cancel()
	await _frames()
	_check(not widget.api.world.visible, "and gone after it")
	var near := Vector3(1020, 50, 1980)
	_check(main.commands.context_type(-1, near) == "move", "overlay off: a right click moves")
	var key := InputEventKey.new()
	key.keycode = KEY_F4
	key.physical_keycode = KEY_F4
	key.pressed = true
	root.push_input(key)
	await _frames()
	_check(widget.showeco and widget.api.world.visible, "F4 shows the overlay")
	_check(main.commands.context_type(-1, near) == "build", "right click on a free spot builds")
	_check(main.commands.context_type(-1, Vector3(1025, 50, 2000)) == "move", "24 elmos around the spot only")
	sent.clear()
	_check(main.commands.context(-1, near) != "", "order sent")
	var order: Dictionary = sent.back() if not sent.is_empty() else {}
	_check(order.get("type") == "build" and order.get("def") == "energygeo"
		and order.get("target") == [1000.0, 50.0, 2000.0], "build order at the spot: %s" % [order])
	_snap([_unit(1, "con", 800, 2000), _unit(2, "raider", 900, 2000)])
	main.state.select([1, 2])
	_check(main.commands.context_type(-1, near) == "move", "constructors only")
	_snap([_unit(1, "con", 800, 2000), _unit(4, "jumpscout", 900, 2000)])
	main.state.select([4])
	_check(main.commands.context_type(-1, near) == "move", "nobody selected can build the plant")
	sent.clear()
	main.commands.context(-1, near)
	_check(sent.size() == 1 and sent[0].get("type") == "move", "a right click moves them: %s" % [sent])
	main.state.select([1, 4])
	_check(main.commands.context_type(-1, near) == "build", "one builder of the plant is enough")
	_snap([_unit(1, "con", 800, 2000), _unit(3, "energygeo", 1000, 2000)])
	main.state.select([1])
	_check(main.commands.context_type(-1, near) == "move", "occupied spot")
	_snap([_unit(1, "con", 800, 2000)])
	main.host.stop("highlight_geos")
	_check(main.commands.context_type(-1, near) == "move" and MapMarks.lines().is_empty(),
		"removed with the widget")

func _missile(over := {}) -> Dictionary:
	return {"id": 7, "def": "tacnuke_weapon", "aoe": 256, "pos": [3000, 0, 3000], "fire": 100, "impact": 200,
		"die": 212, "homing": false}.merged(over, true)

func _part_missiles() -> void:
	var widget := _widget("missile_impacts")
	_frame(150, {"missiles": [_missile()]})
	await _frames()
	_check(widget.rings.has(7), "missile shown")
	if not widget.rings.has(7):
		return
	var outer: MeshInstance3D = widget.rings[7]["outer"]
	var inner: MeshInstance3D = widget.rings[7]["inner"]
	_check(outer.shape[1] == 256.0 and outer.shape[2] == 111 and inner.shape[1] == 128.0 and inner.shape[2] == 136,
		"radius and segments: %s %s" % [outer.shape, inner.shape])
	_check(is_equal_approx(outer.colour.a, 0.6) and absf(inner.colour.a - 0.6 * (150 - 0.5) / 150) < 0.001, "opacity: %s %s" % [outer.colour, inner.colour])
	_check(Color(outer.colour, 1) == Color.html("#ff2626") and outer.width >= 1.5, "colour and width: %s %f"
		% [outer.colour, outer.width])
	var builds: int = outer.builds
	await _frames(5)
	_check(outer.builds == builds, "unchanged circle is not rebuilt")
	_frame(104, {"missiles": [_missile()]})
	await _frames()
	_check(absf(outer.colour.a - 0.6 * sqrt(0.5)) < 0.001, "fades in over 8 frames: %f" % outer.colour.a)
	_frame(209, {"missiles": [_missile()]})
	await _frames()
	_check(absf(outer.colour.a - 0.3) < 0.001 and not inner.visible, "fades out: %f" % outer.colour.a)
	_frame(210, {"missiles": [_missile({"def": "missileslow_weapon", "homing": true, "pos": [3100, 0, 3000],
		"die": 300}), _missile({"id": 8, "def": "staticnuke_crblmssl", "aoe": 1920}),
		_missile({"id": 9, "def": "unknown"}), _missile({"id": 10, "pos": "x"}),
		_missile({"id": 11, "impact": 100})]})
	await _frames()
	_check(widget.rings.keys() == [7, 8], "tracked and valid missiles only: %s" % [widget.rings.keys()])
	_check(outer.shape[0] == Vector2(3100, 3000) and outer.shape[1] == 280.0 and outer.shape[2] == 256,
		"homing: moved, fixed radius, segments of the radius: %s" % [outer.shape])
	_check(widget.rings[8]["outer"].shape[1] == 1891.0, "nuke radius times 0.985")
	_check(widget.api.set_setting("color_nuke", Color(0, 1, 0)) == "", "colour setting")
	await _frames()
	_check(Color(widget.rings[8]["outer"].colour, 1) == Color(0, 1, 0), "colour applied")
	_widget("highlight_geos").api.intents.hide_interface(true)
	await _frames()
	_check(not widget.api.world.visible, "hidden with the interface")
	_widget("highlight_geos").api.intents.hide_interface(false)
	_frame(212, {"missiles": [_missile()]})
	await _frames()
	_check(widget.rings.is_empty(), "gone at the die frame")
	_frame(150, {"missiles": [_missile()]})
	await _frames()
	_frame(151)
	await _frames()
	_check(widget.rings.is_empty() and widget.api.world.get_children().all(func(n): return n.is_queued_for_deletion()),
		"gone when the bridge stops reporting it")

func _death(over := {}) -> Dictionary:
	return {"frames": 5000, "origin": [4096, 4096], "start": 6000, "radius": 6000, "progress": 0}.merged(over, true)

func _part_death() -> void:
	var widget := _widget("sudden_death")
	_frame(100)
	await _frames()
	_check(not widget.centre.visible and MapMarks.lines().is_empty(), "nothing without sudden death")
	_frame(3199, {"sudden_death": _death()})
	await _frames()
	_check(not widget.centre.visible and not widget.border.visible, "nothing before the lead-in")
	_check(MapMarks.lines().size() == 1 and MapMarks.lines()[0]["width"] == 3.0
		and MapMarks.lines()[0]["colour"] == Color(Color.html("#ff3333"), 1.0)
		and MapMarks.lines()[0]["points"][0] == Vector2(10096, 4096), "minimap border all game long")
	_frame(4100, {"sudden_death": _death()})
	await _frames()
	_check(widget.centre.visible and widget.second.visible and not widget.border.visible, "two rings in the lead-in")
	_check(widget.centre.shape[1] == 120.0 and widget.second.shape[1] == 60.0, "radii: %s %s"
		% [widget.centre.shape, widget.second.shape])
	_check(absf(widget.centre.colour.a - 0.3) < 0.01 and widget.centre.colour.g > 0.9, "middle colour, half faded: %s"
		% widget.centre.colour)
	_check(is_equal_approx(widget.second.width, widget.centre.width), "same width")
	_frame(4973, {"sudden_death": _death()})  # 98.5 %: half of the closing in
	await _frames()
	_check(absf(widget.second.shape[1] - (3000.0 + 0.5 * 120.0 * 0.985)) <= 1.0, "closing in: %s"
		% [widget.second.shape])
	_check(not widget.border.visible, "no border before the start")
	_frame(6000, {"sudden_death": _death({"radius": 3000, "progress": 0.5})})
	await _frames()
	_check(widget.border.visible and widget.border.shape[1] == 3000.0 and not widget.second.visible,
		"shrinking border")
	_check(widget.centre.shape[1] == 60.0 and is_equal_approx(widget.border.colour.a, 0.8)
		and absf(widget.centre.width - widget.border.width * 0.6) < 0.001, "inner ring and widths")
	_widget("highlight_geos").api.intents.hide_interface(true)
	await _frames()
	_check(not widget.border.visible and widget.centre.visible, "ZK hides the border with the interface")
	_widget("highlight_geos").api.intents.hide_interface(false)
	_frame(9000, {"sudden_death": _death({"radius": -10, "progress": 1.01})})
	await _frames()
	_check(not widget.border.visible and not widget.centre.visible and MapMarks.lines().is_empty(),
		"negative radius: nothing")
	_frame(6000, {"sudden_death": _death({"radius": 3000, "progress": 0.5})})
	await _frames()
	_send("game", {"phase": "over", "frame": 6001, "result": "won"})
	await _frames()
	_check(widget.border.visible and widget.border.colour.a < 0.8, "fades after the game")
	widget._process(1.0)
	_check(not widget.border.visible and not widget.centre.visible, "world rings then gone")
	await _frames()
	_check(MapMarks.lines().size() == 1, "the minimap border stays after the game: %d" % MapMarks.lines().size())
	_send("snapshot", {"frame": 6002, "units": [], "sudden_death": {"frames": "x"}})
	_check(main.state.sudden_death.is_empty(), "invalid data ignored")
