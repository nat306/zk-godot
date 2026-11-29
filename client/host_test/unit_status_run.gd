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
		for i in batch.used:
			var at: int = i * 20
			if batch.data[at] != 0.0:
				out.append([Vector3(batch.data[at + 3], batch.data[at + 7], batch.data[at + 11]),
					batch.data[at + 16]])
	out.sort()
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
	icons.show_name("second", false)
	await _frames(3)
	_check(_instances().size() == 2 and _names(1) == ["first", "unordered"], "hidden name")
	icons.show_name("second", true)
	icons.set_pulsing("first", true)
	await _frames(3)
	var blinking := 0
	for batch in drawer.batches.values():
		for i in batch.used:
			blinking += int(batch.data[i * 20 + 17] > 0.5)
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
	_snap([_unit(1, "raider", 1000, 1000, {"firestate": 1, "movestate": 2})])
	await _frames(3)
	_check(icons.row(1)[0]["picture"] == widget.picture("firestate", 1), "changed state")
	_check(widget.api.set_setting("only_on_shift", true) == "", "setting stored")
	await _frames(2)
	_check(_names(1) == [] and _instances().is_empty(), "only on Shift: hidden without Shift")
	_shift(true)
	await _frames(3)
	_check(_names(1) == ["firestate", "movestate"] and _instances().size() == 2, "shown while Shift is held")
	_shift(false)
	await _frames(3)
	_check(_names(1) == [], "hidden after release")
	main.host.stop("state_icons")
	await _frames(2)
	_check(icons.units.is_empty(), "stopped widget leaves nothing")
