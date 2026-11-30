extends "res://host_test/reach_run.gd"
# Icons above units (widgets/unit_status, rank_icons, state_icons; tests/test_unit_status.py), the real client
# headless without a bridge. Argument --part=<name>.

const Pictures := preload("res://widgets/shared/badge_pictures.gd")

var icons: RefCounted  # api.unit_icons

func _widget(id: String) -> Node:
	return main.host.running[id]["node"]

func _prepare() -> void:
	icons = main.host.unit_icons

# Names of the shown icons of a unit, left to right.
func _names(id: int) -> Array:
	return icons.row(id).map(func(i): return i["name"])

# Instances drawn right now: [unit position of the instance, offset in the row] for all pictures.
func _instances() -> Array:
	var out := []
	# The buffers the widget uploads (headless graphics keep no MultiMesh data to read back).
	for batch in _widget("unit_status").batches.values():
		var mask: int = batch.node.material_override.get_shader_parameter("hidden_mask")
		for i in batch.used:
			var at: int = i * 20
			if batch.data[at] != 0.0 and int(batch.data[at + 17]) & mask == 0:
				# the place in the row as the shader computes it (checked on screen by the part "render")
				out.append([Vector3(batch.data[at + 3], batch.data[at + 7], batch.data[at + 11]), 0.5 * (
					_ones(int(batch.data[at + 16]) & ~mask) - _ones(int(batch.data[at + 18]) & ~mask))])
	out.sort()
	return out

func _ones(value: int) -> int:
	return String.num_int64(value, 2).count("1")

# The uploaded buffers of all pictures.
func _buffers() -> Array:
	var out := []
	for batch in _widget("unit_status").batches.values():
		out.append([batch.used, batch.data.duplicate()])
	return out

func _part_row() -> void:
	_prepare()
	var drawer := _widget("unit_status")
	var a := Pictures.rank("star")
	var b := Pictures.rank("rank1")
	_snap([_unit(1, "raider", 1000, 1000), _unit(2, "raider", 2000, 1000)])
	await _frames(3)
	_check(_instances().is_empty(), "no icons without a supplier")
	icons.set_order("second", 2)
	icons.set_order("first", 1)
	icons.set_icon(1, "unordered", a)
	icons.set_icon(1, "second", b)
	icons.set_icon(1, "first", a)
	icons.set_icon(2, "second", b)
	await _frames(3)
	_check(_names(1) == ["first", "second", "unordered"], "order of the row: %s" % [_names(1)])
	var found := _instances()
	_check(found.size() == 4, "one instance per icon: %d" % found.size())
	var top1: Vector3 = main.view.views[1].position + Vector3(0, main.view.views[1].radius * 1.7 + 16.0, 0)
	var offsets: Array = found.filter(func(i): return i[0].is_equal_approx(top1)).map(func(i): return i[1])
	_check(offsets == [-1.0, 0.0, 1.0], "row of three centred above the unit: %s" % [offsets])
	_check(found.filter(func(i): return i[1] == 0.0).size() == 2, "single icon centred")
	_check(drawer.batches.size() == 2, "one batch per picture")
	_snap([_unit(1, "raider", 1300, 1000), _unit(2, "raider", 2000, 1000)])
	for i in 40:
		await process_frame
	var moved: Vector3 = main.view.views[1].position
	_check(moved.x > 1100.0 and _instances().filter(func(i):
		return is_equal_approx(i[0].x, moved.x)).size() == 3, "icons follow the drawn unit")
	var before := _buffers()
	var layout_before: int = icons.layout
	icons.show_name("second", false)
	await _frames(3)
	_check(_instances().size() == 2 and _names(1) == ["first", "unordered"], "hidden name")
	_check(_instances().map(func(i): return i[1]) == [-0.5, 0.5], "the rest of the row is centred: %s" % [_instances()])
	_check(_buffers() == before and icons.layout == layout_before, "hiding a name writes no row")
	# A row written while a name is hidden holds that name too.
	icons.set_icon(2, "first", a)
	await _frames(2)
	_check(_instances().size() == 3, "changed row with a hidden name: %d" % _instances().size())
	icons.show_name("second", true)
	await _frames(2)
	_check(_instances().size() == 5, "shown again: %d" % _instances().size())
	icons.set_icon(2, "first", null)
	icons.set_pulsing("first", true)
	await _frames(3)
	var blinking := 0
	for batch in drawer.batches.values():
		for i in batch.used:
			blinking += int(batch.data[i * 20 + 19] > 0.5)
	_check(blinking == 1, "pulsing name marks its instances: %d" % blinking)
	var world: Node3D = drawer.api.world
	_check(world.visible, "shown by default")
	main.controls.set_interface_hidden(true)
	await _frames(2)
	_check(not world.visible, "hidden with the interface")
	main.controls.set_interface_hidden(false)
	main.view.camera.distance = 100000.0
	await _frames(3)
	_check(main.view.icons.strength > 0.5 and world.visible, "shown when zoomed out by default")
	_check(drawer.api.set_setting("when_zoomed_out", false) == "", "setting stored")
	await _frames(2)
	_check(not world.visible, "setting off: hidden when zoomed out")
	drawer.api.set_setting("when_zoomed_out", true)
	drawer.api.set_setting("size", 12)
	await _frames(2)
	_check(drawer.batches.values().all(func(n):
		return n.node.material_override.get_shader_parameter("size") == 12.0), "size setting")
	_snap([_unit(2, "raider", 2000, 1000)])
	await _frames(3)
	_check(_instances().size() == 1, "removed unit: its icons are not drawn")
	# Changed icons rewrite only their row and take the freed slots again.
	icons.set_pulsing("first", false)
	await _frames(2)
	var units := []
	for id in range(2, 32):
		units.append(_unit(id, "raider", 1000 + id * 60, 1000))
	_snap(units)
	for id in range(3, 32):
		icons.set_icon(id, "second", b)
	await _frames(3)
	var batch: RefCounted = drawer.batches[b]
	var used: int = batch.used
	var layout: int = icons.layout
	_check(_instances().size() == 30 and used >= 30, "buffer grows: %d" % used)
	for turn in 3:
		for id in range(3, 32, 2):
			icons.set_icon(id, "second", null)
		await _frames(2)
		_check(_instances().size() == 15, "removed icons are not drawn: %d" % _instances().size())
		for id in range(3, 32, 2):
			icons.set_icon(id, "second", b)
		await _frames(2)
	_check(_instances().size() == 30 and batch.used == used and drawer.batches[b] == batch,
		"freed slots are taken again: %d of %d" % [batch.used, used])
	_check(icons.layout == layout and icons.changed.is_empty(), "changed icons need no complete rebuild")
	var places: Array = _instances().map(func(i): return roundi(i[0].x))
	var drawn: Array = range(2, 32).map(func(id): return roundi(main.view.views[id].position.x))
	places.sort()
	drawn.sort()
	_check(places == drawn, "every icon above its unit")

func _part_rank() -> void:
	_prepare()
	var widget := _widget("rank_icons")
	var units := []
	for rank in range(0, 11):
		units.append(_unit(rank + 1, "raider", 500 + rank * 100, 1000, {} if rank == 0 else {"rank": rank}))
	units.append(_enemy(20, "raider", 3000, 3000, {"rank": 5}))
	units.append(_unit(21, "raider", 3100, 3000, {"visibility": "ally", "rank": 2}))
	units.append(_unit(22, "raider", 3200, 3000, {"rank": 11}))
	units.append(_unit(23, "raider", 3300, 3000, {"rank": 1.5}))
	_snap(units)
	await _frames(3)
	_check(_names(1) == [] and _names(2) == ["rank"], "icon from rank 1")
	var wanted := ["rank1", "rank2", "rank3", "star", "star", "star", "goldstar", "goldstar", "goldstar",
		"goldeverything"]
	for rank in range(1, 11):
		_check(icons.row(rank + 1)[0]["picture"] == widget.picture(wanted[rank - 1]), "picture of rank %d" % rank)
	var distinct := {}
	for file in wanted:
		distinct[widget.picture(file)] = true
	_check(distinct.size() == 6, "six different pictures")
	_check(_names(20) == [] and _names(21) == ["rank"], "allied yes, enemy no")
	_check(_names(22) == [] and _names(23) == [], "invalid ranks ignored")
	_snap([_unit(2, "raider", 500, 1000, {"rank": 4}), _enemy(21, "raider", 3100, 3000)])
	await _frames(3)
	_check(icons.row(2)[0]["picture"] == widget.picture("star"), "rank rises")
	_check(_names(21) == [] and _names(3) == [], "left sight or gone: cleared")
	main.host.stop("rank_icons")
	_check(_names(2) == [], "stopped widget leaves nothing")

func _shift(down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_SHIFT
	event.pressed = down
	event.shift_pressed = down
	root.push_input(event)

func _part_state() -> void:
	_prepare()
	var widget := _widget("state_icons")
	_snap([_unit(1, "raider", 1000, 1000, {"firestate": 0, "movestate": 2, "rank": 1}),
		_unit(2, "turretlaser", 1200, 1000, {"firestate": 2}),
		_unit(3, "raider", 1400, 1000, {"visibility": "ally", "firestate": 1, "movestate": 1}),
		_enemy(4, "raider", 3000, 3000, {"firestate": 1, "movestate": 1}),
		_unit(5, "raider", 1600, 1000, {"firestate": 3, "movestate": -1})])
	await _frames(3)
	# As the original with showstateonshift off (the default): no fire and movement icons, Shift or not.
	_check(_names(1) == ["rank"] and _names(2) == [] and _instances().size() == 1, "default: no state icons")
	_shift(true)
	await _frames(3)
	_check(_names(1) == ["rank"] and _instances().size() == 1, "default: none with Shift either")
	_shift(false)
	_check(widget.api.setting("show_on_shift") == false, "off by default")
	_check(widget.api.set_setting("show_on_shift", true) == "", "setting stored")
	await _frames(3)
	_check(_names(1) == ["rank"] and _instances().size() == 1, "switched on: hidden without Shift")
	_shift(true)
	await _frames(3)
	_check(_names(1) == ["rank", "firestate", "movestate"], "rank, fire, movement: %s" % [_names(1)])
	_check(_names(2) == ["firestate"], "building: fire state only")
	_check(_names(3) == ["firestate", "movestate"], "allied units too")
	_check(_names(4) == [] and _names(5) == [], "no enemy and no invalid states")
	var row: Array = icons.row(1)
	_check(row[1]["picture"] == widget.picture("firestate", 0)
		and row[2]["picture"] == widget.picture("movestate", 2), "picture of the value")
	var distinct := {}
	for name in ["firestate", "movestate"]:
		for value in 3:
			distinct[widget.picture(name, value)] = true
	_check(distinct.size() == 6, "six different pictures")
	_snap([_unit(1, "raider", 1000, 1000, {"firestate": 1, "movestate": 2, "rank": 1})])
	await _frames(3)
	_check(icons.row(1)[1]["picture"] == widget.picture("firestate", 1), "changed state")
	var written := _buffers()
	var layout: int = icons.layout
	_shift(false)
	await _frames(3)
	_check(_names(1) == ["rank"] and _instances().size() == 1 and _instances()[0][1] == 0.0,
		"hidden after release, rank centred")
	_check(_buffers() == written and icons.layout == layout, "releasing Shift writes no row")
	_shift(true)
	await _frames(3)
	_check(_instances().size() == 3, "shown while Shift is held: %d" % _instances().size())
	_check(_buffers() == written and icons.layout == layout, "pressing Shift writes no row")
	_check(widget.api.set_setting("show_on_shift", false) == "", "setting stored")
	await _frames(3)
	_check(_names(1) == ["rank"] and _instances().size() == 1, "switched off while Shift is held: gone")
	_shift(false)
	widget.api.set_setting("show_on_shift", true)
	await _frames(2)
	main.host.stop("state_icons")
	await _frames(2)
	_check(icons.units.keys() == [1] and _names(1) == ["rank"], "stopped widget leaves nothing")

# The shader on screen: where the icons of a row appear, with all names and with one hidden.
func _part_render() -> void:
	_prepare()
	_snap([_unit(1, "raider", 4000, 4000)])
	await _frames(3)
	var colours := {"left": Color(1, 0, 1), "middle": Color(0, 1, 1), "right": Color(1, 1, 0)}
	var white := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	white.fill(Color.WHITE)
	var picture := ImageTexture.create_from_image(white)
	var place := 1
	for name in colours:
		icons.set_order(name, place)
		icons.set_icon(1, name, picture, colours[name])
		place += 1
	_widget("unit_status").api.set_setting("size", 40)
	main.view.camera.focus_goal = main.view.views[1].position
	main.view.camera.distance = 700.0
	var all := await _seen(colours)
	_check(all.size() == 3 and all["left"] < all["middle"] and all["middle"] < all["right"], "row: %s" % [all])
	if all.size() != 3:
		return
	var width: float = (all["right"] - all["left"]) / 2.0
	icons.show_name("middle", false)
	var two := await _seen(colours)
	_check(two.keys() == ["left", "right"] and absf(two["right"] - two["left"] - width) < 3.0
		and absf((two["left"] + two["right"]) / 2.0 - all["middle"]) < 3.0, "hidden middle, rest centred: %s" % [two])
	icons.show_name("left", false)
	var one := await _seen(colours)
	_check(one.keys() == ["right"] and absf(one.get("right", 0.0) - all["middle"]) < 3.0, "one icon centred: %s" % [one])
	icons.show_name("middle", true)
	icons.show_name("left", true)
	var again := await _seen(colours)
	_check(again.size() == 3 and absf(again["left"] - all["left"]) < 3.0, "all shown again: %s" % [again])

# {name: mean screen x of the pixels in its colour}, only for colours that are on screen.
func _seen(colours: Dictionary) -> Dictionary:
	await create_timer(0.5).timeout
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var out := {}
	for name in colours:
		var sum := 0.0
		var count := 0
		for y in image.get_height():
			for x in image.get_width():
				if _like(image.get_pixel(x, y), colours[name]):
					sum += x
					count += 1
		if count > 100:
			out[name] = sum / count
	return out

# Tone mapping shifts the colours: the full channels stay bright and clearly above the empty one.
func _like(seen: Color, wanted: Color) -> bool:
	var low := 0.0
	var high := 1.0
	for i in 3:
		if wanted[i] > 0.5:
			high = minf(high, seen[i])
		else:
			low = maxf(low, seen[i])
	return high > 0.8 and high - low > 0.2
