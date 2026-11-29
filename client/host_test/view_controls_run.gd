extends SceneTree
# Pre-selection, camera positions, camera smoothness, middle button scrolling and the hidden interface with the
# real state, world view, input, commands and widgets, without a bridge (tests/test_view_controls.py):
# godot --headless --path client --script res://host_test/view_controls_run.gd
# Mouse and key events go through the window. The window is fixed at 1280x720.

const Host := preload("res://widgets/host/host.gd")
const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const Commands := preload("res://state/commands.gd")
const Controls := preload("res://input/controls.gd")
const Selection := preload("res://input/selection.gd")
const Shots := preload("res://shots.gd")
const SIZE := Vector2(6144, 4096)
const WINDOW := Vector2i(1280, 720)
const LIMIT_MS := 800
const MIDDLE := Vector2(3000, 2000)

var failed := false
var part := ""
var checks := {}  # part -> checks done
var done: Array = []
var world: WorldState
var view: WorldView
var controls: Controls
var host: Node
var hud: CanvasLayer

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks[part] = checks.get(part, 0) + 1
	print("VIEWCTL %s [%s] %s" % ["ok" if ok else "FAIL", part, text])
	failed = failed or not ok

func _frames(count := 3) -> void:
	for i in count:
		await process_frame

func _run() -> void:
	for name in ["keys.cfg", "widgets.cfg"]:
		DirAccess.remove_absolute("user://" + name)
	create_timer(90.0).timeout.connect(func(): quit(1))  # do not hang after a script error
	root.size = WINDOW
	_setup()
	await _session()
	for entry in [["preselection", _preselection], ["positions", _positions], ["smooth", _smooth],
			["scroll", _scroll], ["hide", _hide], ["rules", _rules], ["cost", _cost], ["still", _still]]:
		part = entry[0]
		var before := failed
		failed = false
		await entry[1].call()
		done.append(part)
		if not failed:
			print("VIEWCTL PART %s OK: %d checks" % [part, checks.get(part, 0)])
		failed = failed or before
	host.queue_free()
	await _frames()
	if not failed and done.size() == 8:
		print("VIEWCTL OK")
	quit(1 if failed or done.size() != 8 else 0)

func _setup() -> void:
	world = WorldState.new()
	view = WorldView.new()
	controls = Controls.new()
	var commands := Commands.new(world)
	commands.send = func(_msg): return true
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
	world.handle({"protocol_version": 6, "msg": "hello", "map": "Test Map", "map_size": [SIZE.x, SIZE.y],
		"my_team": 0, "my_ally_team": 0, "spectator": false, "teams": [],
		"ally_starts": [{"ally_team": 0, "origin": [900, 3300]}]})
	world.catalog.load_catalog({"units": {"con": {"mobile": true, "builder": true, "build_options": [],
		"orders": ["move", "stop"]}}})
	world.phase = "running"
	world.game_changed.emit()
	controls.follow_start = false
	await _frames()

func _unit(id: int, at: Vector2, own := true) -> void:
	world.apply_unit({"id": id, "defid": "con", "team": 0 if own else 1, "pos": Vector3(at.x, 0, at.y),
		"dir": 0.0, "visibility": "own" if own else "enemy"})

func _screen(id: int) -> Vector2:
	var v: Node3D = view.views[id]
	return view.camera.unproject_position(v.position + Vector3(0, v.radius * 0.5, 0))

func _look(at := MIDDLE, distance := 900.0) -> void:
	view.camera.place(view.ground(Vector3(at.x, 0, at.y)), distance, 0.0, -1.0)
	await _frames()

func _button(at: Vector2, button: int, down: bool, mask := -1) -> void:
	var e := InputEventMouseButton.new()
	e.position = at
	e.global_position = at
	e.button_index = button
	e.button_mask = mask if mask >= 0 else ((1 << (button - 1)) if down else 0)
	e.pressed = down
	root.push_input(e, true)

func _motion(at: Vector2, mask := 0, ctrl := false, shift := false, alt := false) -> void:
	var e := InputEventMouseMotion.new()
	e.ctrl_pressed = ctrl
	e.shift_pressed = shift
	e.alt_pressed = alt
	e.position = at
	e.global_position = at
	e.button_mask = mask
	root.push_input(e, true)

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

func _hidden() -> bool:
	return controls.mouse_mode() in [Input.MOUSE_MODE_HIDDEN, Input.MOUSE_MODE_CONFINED_HIDDEN]

func _marked() -> Array:
	var ids := view.highlights.keys()
	ids.sort()
	return ids

func _preselection() -> void:
	await _look()
	_unit(1, MIDDLE + Vector2(-120, 0))
	_unit(2, MIDDLE + Vector2(120, 0))
	_unit(3, MIDDLE + Vector2(0, -230), false)
	await _frames(5)
	var empty := MIDDLE + Vector2(0, 170)
	var free := view.camera.unproject_position(view.ground(Vector3(empty.x, 0, empty.y)))
	_check(view.pick(free) < 0 and _screen(2).x > _screen(1).x + 150.0, "premise: free point and two separate units")
	_motion(free)
	await _frames()
	_check(_marked() == [], "nothing under the pointer: no mark: %s" % [_marked()])
	_motion(_screen(1))
	await _frames()
	_check(_marked() == [1] and world.selected == [], "hover marks the unit before any click: %s" % [_marked()])
	_motion(_screen(3))
	await _frames()
	_check(_marked() == [3], "hover marks a foreign unit too: %s" % [_marked()])
	var from := _screen(1) - Vector2(60, 60)
	var to := _screen(2) + Vector2(60, 60)
	_motion(from)
	_button(from, MOUSE_BUTTON_LEFT, true)
	await create_timer(0.25).timeout  # past the click leeway
	_motion(to, MOUSE_BUTTON_MASK_LEFT)
	await _frames()
	var inside := _marked()
	_check(inside == [1, 2] and world.selected == [], "box marks the own units before the release: %s" % [inside])
	_motion(Vector2(_screen(1).x + 60.0, to.y), MOUSE_BUTTON_MASK_LEFT)
	await _frames()
	_check(_marked() == [1], "shrinking the box removes marks: %s" % [_marked()])
	_motion(to, MOUSE_BUTTON_MASK_LEFT)
	await _frames()
	_button(to, MOUSE_BUTTON_LEFT, false)
	var selected := world.selected.duplicate()
	selected.sort()
	_check(selected == inside, "the release selects exactly the marked units: %s" % [selected])
	_motion(free)
	await _frames()
	_check(_marked() == [], "mark gone after the release: %s" % [_marked()])
	controls.start_order("move")
	_motion(_screen(1))
	await _frames()
	_check(controls.order == "move" and _marked() == [], "no mark while aiming a command")
	controls.cancel_mode()
	await _frames()
	_check(_marked() == [1], "mark back without the command")
	host.stop("preselection")
	await _frames()
	_check(_marked() == [], "widget off: no mark")
	host.start("preselection")
	world.select([])

func _positions() -> void:
	var widget: Node = host.widget("camera_positions")
	_check(widget != null, "widget loaded")
	for action in ["save1", "recall1", "save10", "recall10", "start"]:
		_check(host.keys.actions.has("camera_positions." + action)
			and host.keys.actions["camera_positions." + action]["bindings"].is_empty(), "%s without default key" % action)
	await _look(Vector2(1500, 1200), 1100.0)
	view.camera.turn(0.7)
	await _frames(60)
	view.camera.place(view.ground(Vector3(1500, 0, 1200)), 1100.0, 40.0, -1.0)
	widget.save(1)
	var kept := view.camera.snapshot()
	await _look(Vector2(4500, 3000), 2200.0)
	_check(not widget.recall(2) and view.camera.focus_goal.x == 4500.0, "empty number: camera stays")
	controls.follow_start = true
	_check(widget.recall(1) and view.camera.snapshot() == kept and is_equal_approx(view.camera.focus.x, 1500.0)
		and is_equal_approx(view.camera.distance, 1100.0) and not controls.follow_start,
		"recall jumps back with zoom and heading: %s" % view.camera.snapshot())
	host.settings.set_value("camera_positions", "save_zoom", false)
	await _look(Vector2(4500, 3000), 2200.0)
	widget.recall(1)
	_check(view.camera.distance == 2200.0 and view.camera.yaw == 0.0 and is_equal_approx(view.camera.focus.x, 1500.0),
		"without save_zoom only the point changes")
	host.settings.set_value("camera_positions", "save_zoom", true)
	host.settings.set_value("camera_positions", "recall_seconds", 0.5)
	await _look(Vector2(4500, 3000), 1100.0)
	widget.recall(1)
	view.camera.update(0.1)
	_check(view.camera.focus.x < 4500.0 and view.camera.focus.x > 1700.0, "with seconds the camera glides: %.0f" % view.camera.focus.x)
	view.camera.update(0.5)
	_check(absf(view.camera.focus.x - 1500.0) < 40.0, "arrived after the set time: %.0f" % view.camera.focus.x)
	view.camera.pan(Vector2(10, 0))
	_check(view.camera.glide_left == 0.0, "moving the camera ends the glide")
	host.settings.reset_widget("camera_positions")
	# Through a key the user bound.
	_check(host.keys.rebind("camera_positions.recall1", ["F6"]) == "", "key bound")
	await _look(Vector2(4500, 3000), 1100.0)
	await _key(KEY_F6)
	_check(is_equal_approx(view.camera.focus_goal.x, 1500.0), "the bound key recalls: %.0f" % view.camera.focus_goal.x)
	_check(widget.recall_start() and Vector2(view.camera.focus_goal.x, view.camera.focus_goal.z)
		.distance_to(Vector2(900, 3300)) < 1.0, "jump to the own start: %s" % view.camera.focus_goal)
	world.map_changed.emit()
	_check(not widget.recall(1), "a new map clears the positions")
	await _session()

# Share of a pan still missing after "seconds" at a frame rate.
func _rest(rate: int, seconds: float) -> float:
	view.camera.place(view.ground(Vector3(2000, 0, 2000)), 900.0, 0.0, -1.0)
	view.camera.pan(Vector2(1000, 0))
	for i in int(round(seconds * rate)):
		view.camera.update(1.0 / rate)
	return (view.camera.focus_goal.x - view.camera.focus.x) / 1000.0

func _smooth() -> void:
	_check(is_equal_approx(view.camera.smooth_time, 0.3), "default 0.3 s")
	var slow := _rest(30, 0.1)
	var fast := _rest(120, 0.1)
	_check(absf(slow - fast) < 0.001 and absf(fast - exp(-1.2)) < 0.001,
		"same movement at 30 and 120 frames per second, as before this change: %.4f %.4f" % [slow, fast])
	_check(_rest(60, 0.3) < 0.03, "settled after the smooth time")
	host.settings.set_value("camera_motion", "smoothness", 0.9)
	var soft := _rest(60, 0.1)
	_check(soft > 0.6, "higher smoothness: slower: %.3f" % soft)
	host.settings.set_value("camera_motion", "smoothness", 0.0)
	_check(_rest(60, 1.0 / 60.0) == 0.0, "0: at once")
	host.stop("camera_motion")
	_check(is_equal_approx(view.camera.smooth_time, 0.3), "widget off: default again")
	host.start("camera_motion")
	_check(view.camera.smooth_time == 0.0, "widget on: stored value")
	host.settings.reset_widget("camera_motion")

func _scroll() -> void:
	await _look()
	var press := Vector2(640, 360)
	_motion(press)
	_button(press, MOUSE_BUTTON_MIDDLE, true)
	_check(controls.panning and not controls.scrolling, "default: the middle button drags the map")
	_button(press, MOUSE_BUTTON_MIDDLE, false)
	host.settings.set_value("camera_motion", "middle_scroll", true)
	await _look()
	var start := view.camera.focus_goal
	_motion(press)
	_button(press, MOUSE_BUTTON_MIDDLE, true)
	_check(controls.scrolling and not controls.panning and _hidden(),
		"setting on: scrolling with hidden pointer")
	await _frames()
	_check(view.camera.focus_goal == start, "pointer on the anchor: no movement")
	_motion(press + Vector2(100, 0), MOUSE_BUTTON_MASK_MIDDLE)
	var from := view.camera.focus_goal.x
	controls._process(0.1)
	var step := view.camera.focus_goal.x - from
	_check(absf(step - 250.0) < 0.5, "100 px for 0.1 s: 250 elmos right: %.1f" % step)
	await _frames()
	var mark: Dictionary = host.widget("camera_motion").mark.shown
	_check(mark.get("pointer", Vector2.ZERO) - mark.get("anchor", Vector2.ZERO) == Vector2(100, 0), "line shown: %s" % mark)
	_motion(press + Vector2(0, -50), MOUSE_BUTTON_MASK_MIDDLE)
	var at := view.camera.focus_goal
	controls._process(0.1)
	_check(view.camera.focus_goal.z < at.z - 100.0 and absf(view.camera.focus_goal.x - at.x) < 0.5, "up scrolls north")
	_button(press, MOUSE_BUTTON_MIDDLE, false)
	await _frames()
	at = view.camera.focus_goal
	await _frames()
	_check(not controls.scrolling and view.camera.focus_goal == at and host.widget("camera_motion").mark.shown.is_empty()
		and not _hidden(), "release ends movement, line and hidden pointer")
	_button(press, MOUSE_BUTTON_MIDDLE, true)
	_motion(press + Vector2(30, 0))  # no button held: the release got lost
	_check(not controls.scrolling, "lost release ends scrolling")
	# A running box or command line: the middle button must not start scrolling (it would move the pointer).
	await _look()
	var from_box := Vector2(500, 300)
	_motion(from_box)
	_button(from_box, MOUSE_BUTTON_LEFT, true)
	_motion(from_box + Vector2(90, 90), MOUSE_BUTTON_MASK_LEFT)
	_check(controls.boxing, "premise: box running")
	_button(from_box + Vector2(90, 90), MOUSE_BUTTON_MIDDLE, true)
	_check(not controls.scrolling and controls.panning and controls.mouse == from_box + Vector2(90, 90),
		"middle button during the box: no scrolling, pointer stays")
	_button(from_box + Vector2(90, 90), MOUSE_BUTTON_MIDDLE, false)
	_button(from_box + Vector2(90, 90), MOUSE_BUTTON_LEFT, false)
	_unit(1, MIDDLE + Vector2(-120, 0))
	await _frames(5)
	world.select([1])
	_motion(press)
	_button(press, MOUSE_BUTTON_RIGHT, true)
	_motion(press + Vector2(60, 0), MOUSE_BUTTON_MASK_RIGHT)
	_check(not controls.drag.is_empty(), "premise: command line running")
	_button(press + Vector2(60, 0), MOUSE_BUTTON_MIDDLE, true)
	_check(not controls.scrolling and not controls.drag.is_empty(), "middle button during the line: no scrolling")
	_button(press + Vector2(60, 0), MOUSE_BUTTON_MIDDLE, false)
	controls.cancel_drag()
	world.select([])
	host.settings.reset_widget("camera_motion")
	_check(not controls.middle_scroll, "setting off again")

func _hide() -> void:
	await _look()
	_unit(1, MIDDLE)
	await _frames(5)
	world.select([1])
	var panels: Control = host.layer
	_check(hud.visible and view.overlay.visible and panels.is_visible_in_tree(), "premise: interface shown")
	await _key(KEY_F5, true)
	_check(not hud.visible and not view.overlay.visible and not panels.is_visible_in_tree()
		and _hidden(), "Ctrl+F5 hides panels, icons, bars and pointer")
	var was := controls.confined
	controls.set_confined(false)
	_check(controls.mouse_mode() == Input.MOUSE_MODE_HIDDEN, "not confined: pointer hidden")
	controls.set_confined(true)
	_check(controls.mouse_mode() == Input.MOUSE_MODE_CONFINED_HIDDEN, "confinement keeps the pointer hidden")
	controls.set_confined(was)
	await _key(KEY_F5, true)
	_check(hud.visible and view.overlay.visible and not _hidden(),
		"Ctrl+F5 shows it again")
	await _key(KEY_F5, true)
	await _key(KEY_ESCAPE)
	_check(hud.visible and view.overlay.visible and world.selected == [1] and host.widget("menu").page == "",
		"Escape shows it and does nothing else: %s" % [world.selected])
	await _key(KEY_ESCAPE)
	_check(world.selected == [], "premise: with the interface shown Escape acts again")
	await _key(KEY_ESCAPE)
	_check(host.widget("menu").page == "menu", "and opens the menu")
	await _key(KEY_ESCAPE)
	await _key(KEY_F5, true)
	await _key(KEY_ESCAPE)
	_check(hud.visible and host.widget("menu").page == "", "nothing selected: Escape still only shows the interface")
	for entry in [["F10", KEY_F10, false], ["Shift+Escape", KEY_ESCAPE, true]]:
		await _key(KEY_F5, true)
		_check(not hud.visible and host.widget("menu").page == "", "premise: hidden, menu closed")
		await _key(entry[1], false, entry[2])
		_check(hud.visible and panels.is_visible_in_tree() and host.widget("menu").page == "menu",
			"%s while hidden shows interface and menu" % entry[0])
		await _key(KEY_F5, true)
		await _key(entry[1], false, entry[2])
		_check(hud.visible and host.widget("menu").page == "menu", "%s: menu left open stays and is shown" % entry[0])
		await _key(KEY_ESCAPE)
		_check(host.widget("menu").page == "", "premise: menu closed again")
	await _key(KEY_F5, true)
	host.stop("hud_hide")
	_check(hud.visible and view.overlay.visible, "widget off: interface shown")
	host.start("hud_hide")

# Starts a box over both units; the modifiers travel with the motion, as from a real mouse.
func _drag_box(from: Vector2, to: Vector2, ctrl := false, shift := false, alt := false) -> void:
	_motion(from)
	_button(from, MOUSE_BUTTON_LEFT, true)
	await create_timer(0.25).timeout  # past the click leeway
	_motion(to, MOUSE_BUTTON_MASK_LEFT, ctrl, shift, alt)
	await _frames()

func _end_box(to: Vector2, ctrl := false, shift := false, alt := false) -> void:
	var e := InputEventMouseButton.new()
	e.position = to
	e.global_position = to
	e.button_index = MOUSE_BUTTON_LEFT
	e.ctrl_pressed = ctrl
	e.shift_pressed = shift
	e.alt_pressed = alt
	root.push_input(e, true)
	await _frames()

# Pre-selection under modifier keys, rank filter, click leeway, pointer over the interface and game end.
func _rules() -> void:
	await _session()
	world.catalog.load_catalog({"units": {
		"con": {"mobile": true, "builder": true, "build_options": [], "orders": ["move", "stop"]},
		"gun": {"mobile": true, "builder": false, "build_options": [], "orders": ["move", "stop"]}}})
	await _look()
	_unit(1, MIDDLE + Vector2(-120, 0))  # builder: rank 2
	world.apply_unit({"id": 2, "defid": "gun", "team": 0, "pos": Vector3(MIDDLE.x + 120, 0, MIDDLE.y),
		"dir": 0.0, "visibility": "own"})  # rank 3
	await _frames(5)
	var from := _screen(1) - Vector2(60, 60)
	var to := _screen(2) + Vector2(60, 60)
	# name, selected before, ctrl, shift, alt, expected marks (the box holds both units)
	for entry in [["rank filter", [], false, false, false, [2]],
			["Shift flattens the ranks", [], false, true, false, [1, 2]],
			["Ctrl flattens the ranks", [], true, false, false, [1, 2]],
			["Alt drops the top rank", [], false, false, true, [1]],
			["Ctrl removes selected units: only the others", [1], true, false, false, [2]]]:
		world.select(entry[1])
		await _drag_box(from, to, entry[2], entry[3], entry[4])
		var marks := _marked()
		_check(marks == entry[5], "%s: %s" % [entry[0], marks])
		await _end_box(to, entry[2], entry[3], entry[4])
		var chosen := world.selected.duplicate()
		chosen.sort()
		_check(marks.all(func(id): return id in chosen), "%s: the marked units are selected: %s" % [entry[0], chosen])
	# Click leeway: a quick short drag off a unit is a click on it.
	world.select([])
	_unit(4, MIDDLE + Vector2(-70, 60))  # close to unit 1, inside the short box
	await _frames(5)
	var on := _screen(1) - Vector2(8, 8)
	var off := _screen(4) + Vector2(30, 30)
	_motion(on)
	_check(view.pick_own(on) == 1 and view.pick_own(off) < 0 and absf(off.x - on.x) < 150.0
		and absf(off.y - on.y) < 150.0, "premise: short drag from unit 1 past unit 4: %s %s" % [on, off])
	_button(on, MOUSE_BUTTON_LEFT, true)
	_motion(off, MOUSE_BUTTON_MASK_LEFT)
	controls.press_ms = Time.get_ticks_msec() + 100000  # inside the leeway time however slow the run
	_check(controls.boxing and controls.preselection() == [1], "within the leeway the unit stays marked: %s"
		% [controls.preselection()])
	controls.press_ms = Time.get_ticks_msec() - 1000
	var late := controls.preselection()
	late.sort()
	_check(late == [1, 4], "after the leeway the box counts: %s" % [late])
	await _end_box(off)
	world.apply_unit({"id": 4, "defid": "con", "team": 0, "pos": Vector3(5000, 0, 500), "dir": 0.0,
		"visibility": "own"})
	await _frames(5)
	# Over the interface.
	world.select([])
	var panel := ColorRect.new()
	panel.position = _screen(1) - Vector2(30, 30)
	panel.size = Vector2(60, 60)
	_motion(_screen(1))
	await _frames()
	_check(_marked() == [1], "premise: marked without a panel")
	hud.add_child(panel)
	await _frames()
	_motion(_screen(1) + Vector2(1, 0))
	await _frames()
	_check(root.gui_get_hovered_control() == panel and _marked() == [], "over the interface: no mark: %s" % [_marked()])
	panel.queue_free()
	await _frames()
	_motion(_screen(1))
	await _frames()
	_check(_marked() == [1], "mark back without the panel")
	world.phase = "over"
	world.game_changed.emit()
	await _frames()
	_check(_marked() == [], "no mark after the game: %s" % [_marked()])
	await _session()

class CrowdView extends WorldView:
	var crowd: Array = []

	func own_in_rect(_rect: Rect2, _centers := true) -> Array:
		return crowd

# Cost of a frame while the box holds many units: linear (milliseconds), quadratic code needs seconds.
func _cost() -> void:
	var count := 40000
	var ids := range(100000, 100000 + count)
	var kept := world.units.duplicate()
	var crowd := CrowdView.new()
	crowd.crowd = ids
	for id in ids:
		world.units[id] = {"defid": "con", "team": 0}
		crowd.highlights[id] = null  # rings exist already: the unchanged set of a running box
	var real := controls.view
	controls.view = crowd
	controls.press_unit = -1
	controls.pressed = true
	controls.boxing = true
	var start := Time.get_ticks_msec()
	var found := controls.preselection()
	var first := Time.get_ticks_msec() - start
	start = Time.get_ticks_msec()
	crowd.highlight(found)
	var second := Time.get_ticks_msec() - start
	_check(found.size() == count and crowd.highlights.size() == count, "premise: all units in the box")
	_check(first < LIMIT_MS, "pre-selection of %d units: %d ms" % [count, first])
	_check(second < LIMIT_MS, "highlight of %d unchanged units: %d ms" % [count, second])
	controls.pressed = false
	controls.boxing = false
	controls.view = real
	crowd.highlights.clear()
	crowd.free()
	world.units = kept
	await _session()

# Last part: the real start of the --shots camera run (client/shots.gd) leaves no mark, whatever the mouse does.
func _still() -> void:
	await _look()
	_unit(1, MIDDLE)
	await _frames(5)
	var at := _screen(1)
	_motion(at)
	await _frames()
	_check(_marked() == [1], "premise: hover marks the unit")
	OS.set_environment("ZKG_SHOTS_ONLY", "7-overview")
	var shots := Shots.new()
	shots.state = world
	shots.view = view
	shots.controls = controls
	shots.hud = hud
	shots.set_process(false)
	root.add_child(shots)
	shots.set_process(false)
	shots._run()  # waits for the picture to settle; freed before that
	await _look()
	_check(_marked() == [], "shots start removes the mark: %s" % [_marked()])
	_motion(_screen(1))
	await _frames()
	_check(_marked() == [], "pointer moved over a unit: still no mark: %s" % [_marked()])
	_button(_screen(1) - Vector2(60, 60), MOUSE_BUTTON_LEFT, true)
	_motion(_screen(1) + Vector2(60, 60), MOUSE_BUTTON_MASK_LEFT)
	await _frames()
	_check(_marked() == [] and not controls.boxing, "dragging: no box, no mark: %s" % [_marked()])
	shots.free()
