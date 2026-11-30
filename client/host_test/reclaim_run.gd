extends SceneTree
# Metal highlight, reclaim totals and unit hover highlight (widgets metal_features, reclaim_info,
# unit_highlight) with the real state, world view, input, commands and widget host, without a bridge
# (tests/test_reclaim.py): godot --headless --path client --script res://host_test/reclaim_run.gd
# Mouse events go through the window. The window is fixed at 1280x720.

const Host := preload("res://widgets/host/host.gd")
const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const Commands := preload("res://state/commands.gd")
const Controls := preload("res://input/controls.gd")
const Features := preload("res://state/features.gd")
const SIZE := Vector2(6144, 4096)
const WINDOW := Vector2i(1280, 720)
const MIDDLE := Vector2(3000, 2000)
const PARTS := ["state", "highlight", "sum", "hover", "cost"]

var failed := false
var part := ""
var checks := {}
var done: Array = []
var world: WorldState
var view: WorldView
var controls: Controls
var host: Node
var hud: CanvasLayer
var sent: Array = []

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks[part] = checks.get(part, 0) + 1
	print("RECLAIM %s [%s] %s" % ["ok" if ok else "FAIL", part, text])
	failed = failed or not ok

func _frames(count := 3) -> void:
	for i in count:
		await process_frame

func _run() -> void:
	for name in ["keys.cfg", "widgets.cfg"]:
		DirAccess.remove_absolute("user://" + name)
	create_timer(120.0).timeout.connect(func(): quit(1))  # do not hang after a script error
	root.size = WINDOW
	_setup()
	await _session()
	for name in PARTS:
		part = name
		var before := failed
		failed = false
		await call("_" + name)
		done.append(part)
		if not failed:
			print("RECLAIM PART %s OK: %d checks" % [part, checks.get(part, 0)])
		failed = failed or before
	host.queue_free()
	await _frames()
	if not failed and done == PARTS:
		print("RECLAIM OK")
	quit(1 if failed or done != PARTS else 0)

func _setup() -> void:
	world = WorldState.new()
	view = WorldView.new()
	controls = Controls.new()
	var commands := Commands.new(world)
	commands.send = func(msg):
		sent.append(msg)
		return true
	host = Host.new()
	hud = CanvasLayer.new()
	controls.keys = host.keys
	for node in [view, controls, host, hud]:
		root.add_child(node)
	view.setup(world)
	controls.setup(world, view, commands)
	controls.add_box(hud)
	host.setup({"state": world, "controls": controls, "commands": commands, "hud": hud, "view": view, "pictures": null})
	controls.use_settings(host.settings)
	host.load_all()
	host.stop("build_menu")  # needs unit pictures, which this run does not have
	for node in [hud, controls, view]:
		host.tree_exited.connect(node.queue_free)

func _session() -> void:
	world.handle({"protocol_version": 8, "msg": "hello", "map": "Test Map", "map_size": [SIZE.x, SIZE.y],
		"my_team": 0, "my_ally_team": 0, "spectator": false, "teams": [],
		"ally_starts": [{"ally_team": 0, "origin": [900, 3300]}]})
	var types := {}
	for entry in [["con", ["staticmex", "other"]], ["tank", []], ["factory", ["con"]], ["staticcon", []]]:
		types[entry[0]] = {"mobile": true, "builder": true, "build_options": entry[1], "orders": ["move", "stop"]}
	world.catalog.load_catalog({"units": types})
	world.catalog_changed.emit()
	world.phase = "running"
	world.frame = 30
	world.game_changed.emit()
	controls.follow_start = false
	await _frames()

func _unit(id: int, at: Vector2, visibility := "own", def := "con") -> void:
	world.apply_unit({"id": id, "defid": def, "team": 0 if visibility == "own" else 1,
		"pos": Vector3(at.x, 0, at.y), "dir": 0.0, "visibility": visibility})

func _remove(id: int) -> void:
	world.handle({"protocol_version": 8, "msg": "unit_removed", "frame": world.frame, "id": id})

func _screen(at: Vector2, height := 0.0) -> Vector2:
	return view.camera.unproject_position(view.ground(Vector3(at.x, 0, at.y)) + Vector3(0, height, 0))

func _on_unit(id: int) -> Vector2:
	var v: Node3D = view.views[id]
	return view.camera.unproject_position(v.position + Vector3(0, v.radius * 0.5, 0))

func _look(at := MIDDLE, distance := 900.0) -> void:
	view.camera.place(view.ground(Vector3(at.x, 0, at.y)), distance, 0.0, -1.0)
	await _frames()

func _button(at: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.position = at
	e.global_position = at
	e.button_index = MOUSE_BUTTON_LEFT
	e.button_mask = 1 if down else 0
	e.pressed = down
	root.push_input(e, true)

func _motion(at: Vector2, mask := 0) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.global_position = at
	e.button_mask = mask
	root.push_input(e, true)

func _widget(id: String) -> Node:
	return host.running[id]["node"] if host.running.has(id) else null

func _report(add: Array, res: Array, full := false, remove := []) -> void:
	world.handle({"protocol_version": 8, "msg": "snapshot", "frame": world.frame, "units": null,
		"features": {"full": full, "add": add, "remove": remove, "res": res}})
	if world.features.items.is_empty() and not add.is_empty():
		world.features.apply({"full": full, "add": add, "remove": remove, "res": res})

func _wreck(id: int, at: Vector2, model := "mbot_d") -> Array:
	return [id, model, at.x, at.y, 0.0, 32]

# ---- snapshot.features.res

func _state() -> void:
	var f := Features.new()
	var updates := []
	f.resources_changed.connect(func(ids): updates.append(ids))
	f.apply({"full": true, "remove": [], "add": [_wreck(1, Vector2(10, 10)), _wreck(2, Vector2(20, 10))],
		"res": [[1, 120.5, 3], [9, 5, 5]]})
	_check(f.items[1]["metal"] == 120.5 and f.items[1]["energy"] == 3.0 and f.items[2]["metal"] == 0.0
			and f.items.size() == 2 and updates.is_empty(), "resources of new features, unknown ids ignored")
	var revision := f.revision
	f.apply({"full": false, "add": [], "remove": [], "res": [[2, 7.25, 0]]})
	_check(updates == [[2]] and f.items[2]["metal"] == 7.25 and f.revision > revision, "changed resources: %s" % [updates])
	revision = f.revision
	f.apply({"full": false, "add": [], "remove": [], "res": [[2, -1, 0], [2, 1], [2, "1", 0], [2, INF, 0], [2, 0, 2e9],
		"x", [1.5, 1, 1]]})
	f.apply({"full": false, "add": [], "remove": [], "res": 3})
	_check(f.items[2]["metal"] == 7.25 and f.revision == revision, "invalid rows are ignored")
	f.apply({"full": false, "add": [_wreck(1, Vector2(10, 10))], "remove": [], "res": []})
	_check(f.items[1]["metal"] == 0.0, "a replaced feature starts without resources")
	var many := []
	var rows := []
	for i in 8100:
		many.append(_wreck(i, Vector2(5, 5)))
		rows.append([i, 1, 1])
	f.apply({"full": true, "add": many, "remove": [], "res": rows})
	_check(f.items.size() == 8000, "both kinds of the bridge fit: %d" % f.items.size())

# ---- G6-024

func _colour(id: int) -> Color:
	var c: Color = view.wrecks.written[id]
	return Color(c.g, c.b, c.a)

# ZK AddFeature, written out for a metal value.
func _zk(m: float, r: float, g: float, b: float, id: int) -> void:
	var c := _colour(id)
	_check(absf(c.r - r) < 0.001 and absf(c.g - g) < 0.001 and absf(c.b - b) < 0.001,
			"colour for %s metal: %s" % [m, c])

func _shown() -> bool:
	var flags: Array = view.wrecks.materials.values().map(func(m): return m.get_shader_parameter("highlight") == true)
	return view.wrecks.highlighting and not flags.is_empty() and not false in flags

func _off() -> bool:
	return not view.wrecks.highlighting and view.wrecks.materials.values().all(
			func(m): return m.get_shader_parameter("highlight") != true)

func _highlight() -> void:
	var w := _widget("metal_features")
	_check(w != null and w.api.setting("show") == "constructors" and w.api.setting("pregame") == true
			and w.api.setting("hide_with_ui") == true, "on by default with the original defaults")
	if w == null:
		return
	await _look()
	_report([_wreck(1, MIDDLE), _wreck(2, MIDDLE + Vector2(60, 0)), _wreck(3, MIDDLE + Vector2(120, 0)),
		_wreck(4, MIDDLE + Vector2(180, 0), "rock2"), _wreck(5, MIDDLE + Vector2(240, 0), "pinetree")],
		[[1, 80, 0], [2, 1, 0], [3, 920, 0], [4, 80, 0], [5, 0, 40]], true)
	await _frames()
	_zk(80, 0.074074, 0.425926, 0.5, 1)
	_zk(920, 0.479167, 0.440833, 0.08, 3)
	_check(_colour(2) == Color(0, 0, 0), "1 metal is not highlighted")
	_check(view.wrecks.placed.get(4) != null and not view.wrecks.placed.has(5), "a rock gets a mark, a tree none")
	var mark: Node3D = view.wrecks.cells[view.wrecks.placed[4]]["node"]
	var nodes := view.wrecks.get_children().map(func(n): return n.get_instance_id())
	_check(_off() and not mark.visible, "nothing selected, no order: off")
	_unit(1, MIDDLE + Vector2(0, 200))
	_unit(2, MIDDLE + Vector2(60, 200), "own", "tank")
	_unit(3, MIDDLE + Vector2(120, 200), "own", "staticcon")
	_unit(4, MIDDLE + Vector2(180, 200), "own", "factory")
	for case in [[[1], true], [[1, 2], false], [[3], true], [[1, 3], true], [[4], false], [[2], false], [[], false]]:
		world.select(case[0])
		await _frames()
		_check(_shown() == case[1] and mark.visible == case[1], "selection %s: %s" % [case[0], case[1]])
	_check(nodes == view.wrecks.get_children().map(func(n): return n.get_instance_id()), "switching rebuilds nothing")
	for order in ["reclaim", "resurrect", "move"]:
		controls.order = order
		await _frames()
		_check(_shown() == (order != "move"), "order %s" % order)
	controls.order = ""
	world.frame = 0
	await _frames()
	_check(_shown(), "before the game starts")
	w.api.set_setting("pregame", false)
	await _frames()
	_check(_off(), "pregame off")
	w.api.set_setting("pregame", true)
	world.frame = 30
	w.api.set_setting("show", "always")
	await _frames()
	_check(_shown(), "always")
	controls.set_interface_hidden(true)
	await _frames()
	_check(_off(), "hidden interface switches it off")
	w.api.set_setting("hide_with_ui", false)
	await _frames()
	_check(_shown(), "unless switched off")
	controls.set_interface_hidden(false)
	w.api.set_setting("hide_with_ui", true)
	_report([_wreck(6, MIDDLE + Vector2(0, 60))], [[6, 80, 0]])
	await _frames()
	_check(_shown() and _colour(6).b > 0.4, "a new wreck is highlighted at once")
	_report([], [[1, 920, 0], [4, 0, 0], [5, 30, 0]])
	await _frames()
	_zk(920, 0.479167, 0.440833, 0.08, 1)
	_check(not view.wrecks.placed.has(4) and view.wrecks.placed.has(5), "marks follow the metal")
	w.api.set_setting("show", "reclaiming")
	world.select([1])
	await _frames()
	_check(_off(), "reclaiming ignores the selection")
	w.api.set_setting("show", "always")
	await _frames()
	host.stop("metal_features")
	_check(_off(), "stopping the widget switches it off")
	world.select([])

# ---- G5-007

func _orders() -> Array:
	return sent.filter(func(m): return m["msg"] == "command")

func _ground_at(screen: Vector2) -> Vector2:
	var p = view.camera.ground_point(screen)
	return Vector2(p.x, p.z)

func _sum() -> void:
	var w := _widget("reclaim_info")
	_check(w != null, "on by default")
	if w == null:
		return
	await _look()
	_unit(1, MIDDLE + Vector2(0, 300))
	world.select([1])
	world.catalog.load_command_descs({"units": [1], "commands": [{"id": 90, "name": "Reclaim", "action": "reclaim",
		"type": "icon_unit_feature_or_area", "units": [1]}, {"id": 125, "name": "Resurrect", "action": "resurrect",
		"type": "icon_unit_feature_or_area", "units": [1]}]})
	await _frames()
	var press := _screen(MIDDLE)
	var release := press + Vector2(200, 0)
	var centre := _ground_at(press)
	var radius := centre.distance_to(_ground_at(release))
	_report([_wreck(1, centre + Vector2(10, 0)), _wreck(2, centre + Vector2(0, radius - 2.0)),
		_wreck(3, centre + Vector2(0, radius + 2.0)), _wreck(4, centre - Vector2(20, 0), "pinetree")],
		[[1, 10.6, 0], [2, 10.6, 0.9], [3, 1000, 1000], [4, 0, 40.9]], true)
	controls.start_order("reclaim")
	_check(controls.order == "reclaim", "reclaim order chosen")
	_button(press, true)
	_motion(press + Vector2(12, 0), 1)
	await _frames()
	_check(not w.row.visible, "no text before the drag threshold of 25 px")
	_motion(release, 1)
	await _frames()
	# ZK: sums of all features strictly inside, each total rounded down: 21.2 -> 21, 41.8 -> 41.
	_check(w.row.visible and w.metal.text == "    M:21" and w.energy.text == " E:41",
			"totals: '%s%s'" % [w.metal.text, w.energy.text])
	_check(w.metal.get_theme_color("font_color") == Color.WHITE
			and w.energy.get_theme_color("font_color").is_equal_approx(Color8(255, 255, 128)), "colours")
	_check(w.metal.get_theme_font_size("font_size") == 14, "font size 1280 / 87")
	var box: Rect2 = w.row.get_global_rect()
	_check(box.position.distance_to(release - Vector2(0, box.size.y)) < 1.5, "stands on the pointer: %s %s" % [box, release])
	var before: int = w.sums
	await _frames(10)
	_check(w.sums == before, "a resting circle is not added up again")
	_report([], [[1, 2.0, 0]])
	await _frames()
	_check(w.sums == before + 1 and w.metal.text == "    M:12", "follows reclaimed metal: %s" % w.metal.text)
	_report([], [], false, [2])
	await _frames()
	_check(w.metal.text == "    M:2" and w.energy.text == " E:40", "follows removed wrecks")
	_motion(press + Vector2(600, 0), 1)
	await _frames()
	_check(w.metal.text == "    M:1002" and w.energy.text == " E:1040", "a larger circle: %s" % w.metal.text)
	var extent := Vector2(100, 20)
	_check(w.place(Vector2(500, 300), extent, Vector2(1280, 720), 14) == Vector2(500, 280), "place")
	_check(w.place(Vector2(1250, 300), extent, Vector2(1280, 720), 14) == Vector2(1140, 280), "left at the right edge")
	_check(w.place(Vector2(500, 5), extent, Vector2(1280, 720), 14) == Vector2(500, -1), "lower at the top edge")
	controls.set_interface_hidden(true)
	await _frames()
	_check(not w.row.visible, "hidden interface")
	controls.set_interface_hidden(false)
	await _frames()
	_check(w.row.visible, "back")
	_button(press + Vector2(600, 0), false)
	await _frames()
	_check(not w.row.visible and _orders().size() == 1 and _orders()[0]["cmd"] == 90 and _orders()[0]["params"].size() == 4,
			"gone after the release, area reclaim sent: %s" % [_orders()])
	controls.start_order("resurrect")
	_button(press, true)
	_motion(release, 1)
	await _frames()
	_check(not controls.area_circle().is_empty() and not w.row.visible, "no totals for resurrect")
	_button(release, false)
	controls.cancel_mode()
	world.select([])
	await _frames()

# ---- G6-036

func _overlay(id: int) -> ShaderMaterial:
	var parts: Array = view.views[id].model.find_children("*", "MeshInstance3D", true, false)
	if parts.is_empty():
		return null
	var first: Material = parts[0].material_overlay
	return first if parts.all(func(p): return p.material_overlay == first) else null

func _near(a: Color, r: float, g: float, b: float) -> bool:
	return absf(a.r * 255 - r) < 0.6 and absf(a.g * 255 - g) < 0.6 and absf(a.b * 255 - b) < 0.6

func _hover() -> void:
	var w := _widget("unit_highlight")
	_check(w != null and w.api.setting("strength") == 0.35 and w.api.setting("saturation") == 0.5
			and w.api.setting("self_as_ally") == false, "on by default with the original defaults")
	if w == null:
		return
	for id in world.units.keys():
		_remove(id)
	await _look()
	_unit(11, MIDDLE + Vector2(-200, 0))
	_unit(12, MIDDLE, "ally")
	_unit(13, MIDDLE + Vector2(200, 0), "enemy")
	await _frames()
	var empty := _screen(MIDDLE + Vector2(0, 250))
	_motion(empty)
	await create_timer(0.2).timeout
	_check([11, 12, 13].all(func(id): return _overlay(id) == null), "nothing under the pointer")
	# ZK colours mixed with half white: c * 0.5 + 0.5.
	for case in [[11, 152.5, 252.5, 152.5], [12, 152.5, 182.5, 255.0], [13, 255.0, 160.0, 160.0]]:
		_motion(_on_unit(case[0]))
		await create_timer(0.2).timeout
		var m := _overlay(case[0])
		_check(m != null and _near(m.get_shader_parameter("colour"), case[1], case[2], case[3]),
				"unit %d colour %s" % [case[0], m.get_shader_parameter("colour") if m else null])
		_check(m != null and is_equal_approx(m.get_shader_parameter("strength"), 0.35)
				and m.get_shader_parameter("fade") == 1.0, "strength 0.35, faded in")
		_check([11, 12, 13].filter(func(id): return _overlay(id) != null) == [case[0]], "only this unit")
	var material := _overlay(13)
	_motion(empty)
	await process_frame
	await create_timer(0.2).timeout
	_check(material != null and _overlay(13) == null and w.entries.is_empty(), "faded out and removed")
	w.api.set_setting("self_as_ally", true)
	w.api.set_setting("saturation", 1.0)
	_motion(_on_unit(11))
	await _frames()
	_check(_overlay(11) != null and _near(_overlay(11).get_shader_parameter("colour"), 50, 110, 255),
			"own in the ally colour, full saturation")
	w.api.set_setting("self_as_ally", false)
	w.api.set_setting("saturation", 0.0)
	await _frames()
	_check(_near(_overlay(11).get_shader_parameter("colour"), 255, 255, 255), "saturation 0 is white")
	world.spectator = true
	w.api.set_setting("saturation", 1.0)
	await _frames()
	_check(_near(_overlay(11).get_shader_parameter("colour"), 50, 110, 255), "spectator: no own colour")
	world.spectator = false
	controls.set_interface_hidden(true)
	await create_timer(0.2).timeout
	_check(_overlay(11) == null, "hidden interface")
	controls.set_interface_hidden(false)
	await create_timer(0.2).timeout
	_check(_overlay(11) != null, "back")
	var cover := ColorRect.new()
	cover.size = Vector2(WINDOW)
	hud.add_child(cover)
	_motion(_on_unit(11) + Vector2(1, 0))
	await create_timer(0.2).timeout
	_check(_overlay(11) == null, "none under the interface")
	cover.free()
	_motion(_on_unit(11))
	await create_timer(0.2).timeout
	controls.notification(Node.NOTIFICATION_WM_MOUSE_EXIT)
	await create_timer(0.2).timeout
	_check(_overlay(11) == null, "none outside the window")
	_motion(_on_unit(11))
	await create_timer(0.2).timeout
	_unit(11, MIDDLE + Vector2(-200, 0), "own", "tank")  # new look, new model
	await create_timer(0.2).timeout
	_check(_overlay(11) != null, "follows a replaced model")
	_remove(11)
	await _frames()
	_check(w.entries.is_empty(), "a removed unit is forgotten: %d" % w.entries.size())
	await _radar(w)
	await _drives_under(w)
	_motion(_on_unit(12))
	w.api.set_setting("strength", 0.0)
	_motion(_on_unit(12))
	await _frames()
	_check(_overlay(12) == null, "strength 0 switches off")
	w.api.set_setting("strength", 0.35)
	await _frames()
	host.stop("unit_highlight")
	_check(_overlay(12) == null, "stopping the widget removes the overlay")

# ZK gfx_highlight_api_gl4.lua gives a unit that is not drawn as a model (a radar contact) no glow; the
# pre-selection (api_preselection.lua) still takes it.
func _radar(w: Node) -> void:
	_unit(14, MIDDLE + Vector2(0, -150), "radar")
	await _frames()
	_motion(_on_unit(14))
	await create_timer(0.2).timeout
	_check(controls.hovered_unit() == 14 and not view.views[14].model.find_children("*", "MeshInstance3D",
			true, false).is_empty(), "radar contact under the pointer")
	_check(_overlay(14) == null and w.entries.is_empty(), "no glow on a radar contact")
	_check(controls.preselection() == [14], "radar contact still preselected: %s" % [controls.preselection()])
	_unit(14, MIDDLE + Vector2(0, -150), "enemy")
	await create_timer(0.2).timeout
	_check(_overlay(14) != null, "glows once seen")
	_unit(14, MIDDLE + Vector2(0, -150), "radar")
	await create_timer(0.2).timeout
	_check(_overlay(14) == null and w.entries.is_empty(), "glow ends when only radar sees it")
	_remove(14)
	await _frames()

# The pointer rests, a unit moves under it: the shared pick is renewed every frame.
func _drives_under(w: Node) -> void:
	var spot := MIDDLE + Vector2(0, 150)
	_unit(15, spot + Vector2(300, 0), "enemy")
	await _frames()
	_motion(_screen(spot, 10.0))
	await create_timer(0.2).timeout
	_check(_overlay(15) == null and view.pick_hover(controls.mouse) == -1, "pointer rests on free ground")
	_unit(15, spot, "enemy")
	for i in 20:  # the client's main loop is not part of this run: move the models by hand
		view.update(0.05)
		await process_frame
	await create_timer(0.2).timeout
	_check(view.pick_hover(controls.mouse) == 15 and _overlay(15) != null,
			"a unit driving under the resting pointer glows")
	_remove(15)
	await _frames()

# ---- Cost with many wrecks and units (times are printed; the limits only catch work that grows per frame)

func _usec(times: int, work: Callable) -> float:
	var start := Time.get_ticks_usec()
	for i in times:
		work.call()
	return float(Time.get_ticks_usec() - start) / times

func _cost() -> void:
	for id in ["metal_features", "unit_highlight"]:
		host.start(id)
	for id in world.units.keys():
		_remove(id)
	var add := []
	var rows := []
	for i in 4000:
		add.append(_wreck(i, Vector2(100 + (i % 80) * 70, 100 + (i / 80) * 70), "mbot_d" if i % 2 == 0 else "rock2"))
		rows.append([i, 50, 10])
	var placing := Time.get_ticks_usec()
	_report(add, rows, true)
	placing = Time.get_ticks_usec() - placing
	for i in 1000:
		_unit(100 + i, MIDDLE + Vector2((i % 40) * 40 - 800, (i / 40) * 40 - 500), "own" if i % 2 == 0 else "enemy")
	await _look(MIDDLE, 2500.0)
	var nodes := view.wrecks.get_children().map(func(n): return n.get_instance_id())
	var switching := _usec(50, func():
		view.wrecks.set_highlight(true)
		view.wrecks.set_highlight(false))
	_check(switching < 4000.0 and nodes == view.wrecks.get_children().map(func(n): return n.get_instance_id()),
			"4000 features: highlight on and off %.0f us, no rebuild (placing once %d us)" % [switching, placing])
	var metal_widget := _widget("metal_features")
	world.select(range(100, 1100, 2))
	var idle := _usec(1000, func(): metal_widget._process(0.016))
	_check(idle < 100.0, "metal_features per frame with 500 selected: %.1f us" % idle)
	var total: Array = [{}]
	var summing := _usec(20, func(): total[0] = world.features.sum_in(MIDDLE, 20000.0))
	_check(total[0]["metal"] == 200000.0 and summing < 20000.0, "sum over 4000 features: %.0f us" % summing)
	var changing := _usec(20, func(): _report([], [[randi() % 4000, randf() * 90.0 + 2.0, 1]]))
	_check(changing < 4000.0, "one changed resource row: %.0f us" % changing)
	var hover := _widget("unit_highlight")
	_motion(_on_unit(100 + 520))
	await create_timer(0.2).timeout
	var pick := _usec(20, func(): view.pick(controls.mouse))
	var frame := _usec(200, func(): hover._process(0.016))
	_check(hover.entries.size() == 1 and frame < pick * 0.5 + 100.0,
			"1000 units: unit_highlight per frame %.0f us beside the shared pick of %.0f us" % [frame, pick])
