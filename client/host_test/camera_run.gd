extends SceneTree
# Camera widget (turn at the start, Flip tile) with the real state, world view, input and commands, without a
# bridge (tests/test_camera.py):
# godot --headless --path client --script res://host_test/camera_run.gd
# Mouse events go through the window; sent commands are caught. The window is fixed at 1280x720.

const Host := preload("res://widgets/host/host.gd")
const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const Commands := preload("res://state/commands.gd")
const Controls := preload("res://input/controls.gd")
const AllyStarts := preload("res://state/ally_starts.gd")
const SIZE := Vector2(6144, 4096)
const WINDOW := Vector2i(1280, 720)
const OWN := Vector2(900, 3300)
const ENEMY := Vector2(5200, 800)

var checks := 0
var failed := false
var finished := false  # a script error aborts without a failing check
var sent: Array = []
var world: WorldState
var view: WorldView
var controls: Controls
var commands: Commands
var host: Node
var Axis: GDScript  # of the loaded widget: client code outside widgets/ names no widget file

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	print("CAMERA %s: %s" % ["ok" if ok else "FAIL", text])
	failed = failed or not ok

func _frames(count := 3) -> void:
	for i in count:
		await process_frame

func _run() -> void:
	for name in ["keys.cfg", "widgets.cfg"]:
		DirAccess.remove_absolute("user://" + name)
	create_timer(90.0).timeout.connect(func(): quit(1))  # do not hang after a script error
	root.size = WINDOW
	await _test()
	_check(finished, "all parts ran")
	if not failed:
		print("CAMERA OK: %d checks" % checks)
	quit(1 if failed else 0)

func _setup() -> void:
	world = WorldState.new()
	view = WorldView.new()
	controls = Controls.new()
	commands = Commands.new(world)
	commands.send = func(msg):
		if msg["msg"] == "command":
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
	_check(host.errors.is_empty() and host.widget("camera") != null, "widgets loaded: %s" % [host.errors])
	host.stop("build_menu")  # needs unit pictures, which this run does not have
	for node in [hud, controls, view]:
		host.tree_exited.connect(node.queue_free)

func _starts(own := OWN, enemy := ENEMY) -> Array:
	return [{"ally_team": 0, "origin": [own.x, own.y]}, {"ally_team": 1, "origin": [enemy.x, enemy.y]}]

# A new connection: hello as the bridge sends it, then the catalog.
func _session(starts = null, spectator := false, ally := 0) -> void:
	world.clear()
	var hello := {"protocol_version": 7, "msg": "hello", "map": "Test Map", "map_size": [SIZE.x, SIZE.y], "my_team": ally,
		"my_ally_team": ally, "spectator": spectator, "teams": []}
	if starts != null:
		hello["ally_starts"] = starts
	world.handle(hello)
	world.catalog.load_catalog({"units": {"con": {"mobile": true, "builder": true, "build_options": [],
		"orders": ["move", "fight", "patrol", "attack", "stop"]}}})
	await _frames()

func _phase(phase: String) -> void:
	world.phase = phase
	world.game_changed.emit()
	await _frames()

func _unit(id: int, at: Vector2) -> void:
	world.apply_unit({"id": id, "defid": "con", "team": 0, "pos": Vector3(at.x, 0, at.y), "dir": 0.0,
		"visibility": "own"})

# Direction on the map that points up the screen.
func _heading() -> Vector2:
	var ahead := -view.camera.global_transform.basis.z
	return Vector2(ahead.x, ahead.z).normalized()

func _faces(direction: Vector2) -> bool:
	return absf(_heading().angle_to(direction)) < 0.002

func _north() -> bool:
	return is_zero_approx(view.camera.yaw) and is_zero_approx(view.camera.yaw_goal)

func _on_ground(at: Vector2) -> Vector2:
	return view.camera.unproject_position(view.ground(Vector3(at.x, 0, at.y)))

func _on_unit(id: int) -> Vector2:
	var v: Node3D = view.views[id]
	return view.camera.unproject_position(v.position + Vector3(0, v.radius * 0.5, 0))

func _button(at: Vector2, button: int, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.position = at
	e.global_position = at
	e.button_index = button
	e.button_mask = (1 << (button - 1)) if down else 0
	e.pressed = down
	root.push_input(e, true)

func _motion(at: Vector2, mask := 0) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.global_position = at
	e.button_mask = mask
	root.push_input(e, true)

func _click(at: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	sent.clear()
	commands.burst_at = -Commands.BURST_MS
	_motion(at)
	_button(at, button, true)
	_button(at, button, false)
	await _frames(8)

func _drag(from: Vector2, to: Vector2) -> void:
	_motion(from)
	_button(from, MOUSE_BUTTON_LEFT, true)
	_motion(from.lerp(to, 0.5), MOUSE_BUTTON_MASK_LEFT)
	_motion(to, MOUSE_BUTTON_MASK_LEFT)
	_button(to, MOUSE_BUTTON_LEFT, false)
	await _frames(8)

func _chip() -> Control:
	return host.widget("camera").panel.chip

func _flip(button := MOUSE_BUTTON_LEFT) -> void:
	await _click(_chip().get_global_rect().get_center(), button)

func _turn_north() -> void:
	view.camera.frame_map(SIZE)
	await _frames()

func _test() -> void:
	_setup()
	if host.widget("camera") == null:
		return
	Axis = host.widget("camera").get_script().get_script_constant_map()["Axis"]
	_pure()
	await _frames()
	_check(not _chip().visible, "no match: no tile")
	var way := ENEMY - OWN

	# Start data missing.
	await _session()
	await _phase("pregame")
	_check(_chip().visible, "player before the start: tile shown")
	_check(_north() and controls.follow_start, "no start data: not turned, camera still follows the start")
	await _flip()
	_check(_north() and controls.follow_start, "no start data: Flip changes nothing")
	await _phase("running")
	_check(_north() and controls.follow_start, "no start data: not turned at the match start either")
	await _session([{"ally_team": 1, "origin": [ENEMY.x, ENEMY.y]}])
	await _phase("pregame")
	await _flip()
	_check(_north(), "own alliance without entry: not turned")

	# As the real game reports it to a player: nothing about the opponent but its alliance.
	await _session([{"ally_team": 0, "origin": [OWN.x, OWN.y]}, {"ally_team": 1}])
	await _phase("pregame")
	_check(_faces(Vector2(SIZE) / 2.0 - OWN), "opponent without a start: towards the map centre: %s" % _heading())

	# Main path: once before the start.
	await _session(_starts())
	await _phase("pregame")
	_check(_faces(way), "turned before the start, diagonal: heading %s, wanted %s" % [_heading(), way.normalized()])
	_check(_on_ground(OWN).y > _on_ground(ENEMY).y + 100.0, "own start below the enemy start")
	_check(not controls.follow_start, "turned: no jump to the first own unit any more")
	var seen := _on_ground(OWN)
	_check(seen.y > 360.0 and seen.y < 360.0 + 0.82 * 360.0 and seen.x > 0.0 and seen.x < 1280.0,
		"zoomed out overview: own start on the screen, lower half: %s" % seen)
	await _turn_north()
	await _phase("pregame")
	_check(_north(), "only once: another message before the start does not turn again")
	var before := view.camera.focus_goal
	_unit(1, OWN)
	await _phase("running")
	_check(_north() and view.camera.focus_goal == before, "match start: neither turned again nor moved")
	await _flip()
	_check(_faces(way), "Flip turns again")
	var tile := _chip().get_global_rect()
	_check(Rect2(Vector2.ZERO, Vector2(WINDOW)).encloses(tile), "tile inside the window: %s" % [tile])
	for id in ["pause", "menu"]:
		var compared := 0
		for node in host.widget(id).panel.find_children("*", "Control", true, false):
			if node.is_visible_in_tree() and node.mouse_filter != Control.MOUSE_FILTER_IGNORE:
				compared += 1
				_check(not node.get_global_rect().intersects(tile), "tile clear of %s: %s" % [id, node.get_global_rect()])
		_check(compared > 0, "%s has controls to compare" % id)

	# A new connection to the running match.
	await _session(_starts())
	await _phase("running")
	_check(_north() and controls.follow_start, "joined a running match: not turned")
	await _phase("pregame")
	await _session(_starts())
	await _phase("running")
	_check(_north(), "new connection forgets the earlier start phase")
	await _flip()
	_check(_faces(way), "joined a running match: Flip turns")

	# Only engine start boxes: fallback at the match start.
	var boxes := [{"ally_team": 0, "start_box": [0, 0, 1000, 4096]},
		{"ally_team": 1, "start_box": [5144, 0, 6144, 4096]}]
	await _session(boxes)
	await _phase("pregame")
	_check(_north(), "engine start boxes only: nothing before the start")
	await _phase("running")
	_check(_faces(Vector2.RIGHT), "engine start boxes: turned at the start, own side below")
	await _turn_north()
	await _phase("running")
	_check(_north(), "fallback also only once")

	# Spectator.
	await _session(_starts(), true)
	await _phase("pregame")
	_check(not _chip().visible and _north(), "spectator before the start: no tile, not turned")
	_check(host.widget("camera").flip() == false and _north() and controls.follow_start, "spectator: flip refused")
	await _phase("running")
	_check(not _chip().visible and _north(), "spectator at the start: not turned")

	# Automatic turn switched off with the right click.
	await _session(_starts())
	await _phase("pregame")
	_check(_chip().automatic and "(on)" in _chip().tooltip_text, "automatic turn on by default, shown on the tile")
	await _turn_north()
	await _flip(MOUSE_BUTTON_RIGHT)
	_check(host.settings.value("camera", "flip_on_start") == false and not _chip().automatic
		and "(off)" in _chip().tooltip_text, "right click switches it off")
	_check(_north() and sent.is_empty(), "right click on the tile turns nothing and sends nothing")
	await _session(_starts())
	await _phase("pregame")
	await _phase("running")
	_check(_north() and controls.follow_start, "switched off: not turned, camera follows the start as before")
	await _flip()
	_check(_faces(way), "switched off: Flip still turns")
	await _flip(MOUSE_BUTTON_RIGHT)
	_check(host.settings.value("camera", "flip_on_start") == true, "right click switches it on again")

	# Any angle, other side: close zoom, the own start lies below the screen centre.
	for pair in [[ENEMY, OWN], [Vector2(1500, 900), Vector2(3900, 3500)], [Vector2(3000, 600), Vector2(3100, 3600)]]:
		await _session(_starts(pair[0], pair[1]))
		view.camera.place(view.ground(Vector3(3072, 0, 2048)), 900.0, 0.0, -1.0)
		await _phase("running")
		await _flip()
		var axis: Dictionary = Axis.find(world.ally_starts, 0, SIZE, true)
		var at := _on_ground(pair[0])
		_check(_faces(axis["direction"]), "turned towards %s" % [axis["direction"]])
		_check(is_equal_approx(view.camera.distance_goal, 900.0), "zoom kept")
		_check(absf(at.x - 640.0) < 3.0 and absf(at.y - (360.0 + 0.52 * 360.0)) < 4.0,
			"own start below the centre: %s" % at)

	await _clicks()
	host.queue_free()
	await _frames()
	finished = true

# Selection and orders with a turned camera, and the minimap.
func _clicks() -> void:
	await _session(_starts())
	var minimap: Node = host.widget("minimap")
	var mapped: Vector2 = minimap.to_map(OWN)
	view.camera.place(view.ground(Vector3(OWN.x, 0, OWN.y)), 900.0, 0.0, -1.0)
	await _phase("pregame")
	await _phase("running")
	await _flip()
	_check(absf(view.camera.yaw) > 0.5, "camera turned for the click checks: %.2f" % view.camera.yaw)
	var centre := Vector2(view.camera.focus.x, view.camera.focus.z)
	var up := _heading()
	var right := up.rotated(PI / 2.0)
	_unit(1, centre - right * 120.0)
	_unit(2, centre + right * 120.0)
	_unit(3, centre + up * 260.0)
	await _frames(5)
	_check(_on_unit(2).x > _on_unit(1).x + 50.0 and _on_unit(3).y < _on_unit(1).y - 30.0, "units where expected")
	await _click(_on_unit(2))
	_check(world.selected == [2], "left click selects the clicked unit: %s" % [world.selected])
	await _click(_on_unit(3))
	_check(world.selected == [3], "left click selects the unit further ahead: %s" % [world.selected])
	var a := _on_unit(1)
	var b := _on_unit(2)
	await _drag(a - Vector2(40, 40), b + Vector2(40, 40))
	var picked := world.selected.duplicate()
	picked.sort()
	_check(picked == [1, 2], "box selects what is on the screen inside it: %s" % [picked])
	var target := centre + right * 200.0 - up * 150.0
	await _click(_on_ground(target), MOUSE_BUTTON_RIGHT)
	var goal := Vector2.INF
	if sent.size() == 1 and sent[0].has("target"):
		goal = Vector2(sent[0]["target"][0], sent[0]["target"][2])
	_check(goal.distance_to(target) < 8.0, "right click orders the clicked ground: %s, wanted %s" % [goal, target])
	_check(minimap.to_map(OWN) == mapped, "minimap not turned")
	var point := Vector2(4000, 1500)
	var spot: Vector2 = minimap.map.get_global_transform_with_canvas() * minimap.to_map(point)
	await _click(spot, MOUSE_BUTTON_RIGHT)
	goal = Vector2.INF
	if sent.size() == 1 and sent[0].has("target"):
		goal = Vector2(sent[0]["target"][0], sent[0]["target"][2])
	_check(goal.distance_to(point) < 30.0, "minimap right click orders the map point: %s" % goal)
	var turn := view.camera.yaw
	await _click(spot)
	var looks := Vector2(view.camera.focus_goal.x, view.camera.focus_goal.z)
	_check(looks.distance_to(point) < 30.0 and view.camera.yaw_goal == turn,
		"minimap left click looks there and keeps the heading: %s" % looks)

# Parser and axis rules without nodes.
func _pure() -> void:
	var read := AllyStarts.read([{"ally_team": 0, "origin": [0, 0], "start_box": [0, 0, 6144, 4096]},
		{"ally_team": 1.0, "origin": [7000, 10], "area": [100, 100, 100, 500]},
		{"ally_team": 2, "origin": ["1", 2], "start_box": [-1, 0, 5, 5]},
		{"ally_team": 1.5, "origin": [1, 1]}, {"origin": [1, 1]}, "x",
		{"ally_team": 3, "origin": [0, 700], "area": [0, 0, 100, 900], "start_box": [0, 0, 100, 4096]}], SIZE)
	_check(read.keys() == [0, 1, 2, 3] and read[0].is_empty() and read[1].is_empty() and read[2].is_empty(),
		"parser drops unusable values and entries: %s" % read)
	_check(read[3] == {"origin": Vector2(0, 700), "area": Rect2(0, 0, 100, 900), "start_box": Rect2(0, 0, 100, 4096)},
		"parser keeps usable values")
	_check(AllyStarts.read(null, SIZE).is_empty() and AllyStarts.read({}, SIZE).is_empty(), "parser: no list")
	var two := func(a: Vector2, b: Vector2) -> Dictionary:
		return {0: {"origin": a}, 1: {"origin": b}}
	var axis: Dictionary = Axis.find(two.call(OWN, Vector2(5200, 2800)), 0, SIZE, false)
	_check(axis.get("direction") == Vector2.RIGHT, "6.6 degrees off an axis: snapped")
	axis = Axis.find(two.call(OWN, Vector2(5200, 2400)), 0, SIZE, false)
	_check(axis.get("direction", Vector2.ZERO).y < -0.19, "11.8 degrees off an axis: kept")
	axis = Axis.find(two.call(Vector2(900, 300), Vector2(1300, 3800)), 0, SIZE, false)
	_check(axis.get("direction") == Vector2.DOWN, "snapped to the other axis")
	var three: Dictionary = two.call(OWN, ENEMY)
	three[2] = {}
	axis = Axis.find(three, 0, SIZE, false)
	_check(axis.get("direction", Vector2.ZERO).is_equal_approx((SIZE / 2.0 - OWN).normalized()),
		"several opponents: towards the map centre")
	axis = Axis.find({0: {"origin": OWN}, 1: {}}, 0, SIZE, false)
	_check(axis.get("direction", Vector2.ZERO).is_equal_approx((SIZE / 2.0 - OWN).normalized()),
		"opponent unknown: towards the map centre")
	_check(Axis.find(two.call(SIZE / 2.0, SIZE / 2.0), 0, SIZE, true).is_empty(), "no distance: no axis")
	_check(Axis.find(two.call(OWN, ENEMY), -1, SIZE, true).is_empty(), "unknown alliance: no axis")
	_check(Axis.find({0: {}, 1: {}}, 0, SIZE, true).is_empty(), "entries without data: no axis")
	var sides := {0: {"origin": Vector2(400, 900), "area": Rect2(0, 0, 800, 4096)},
		1: {"origin": Vector2(5700, 3000), "area": Rect2(5344, 0, 800, 4096)}}
	axis = Axis.find(sides, 0, SIZE, false)
	_check(axis.get("direction") == Vector2.RIGHT and axis.get("origin") == Vector2(400, 2048),
		"facing strips left and right: straight across from the middle: %s" % axis)
	var ends := {0: {"origin": Vector2(5000, 3800), "area": Rect2(0, 3400, 6144, 696)},
		1: {"origin": Vector2(900, 300), "area": Rect2(0, 0, 6144, 696)}}
	axis = Axis.find(ends, 0, SIZE, false)
	_check(axis.get("direction") == Vector2.UP and axis.get("origin") == Vector2(3072, 3800),
		"facing strips top and bottom: %s" % axis)
	var corners := {0: {"origin": Vector2(400, 900), "area": Rect2(0, 0, 1500, 1500)},
		1: {"origin": Vector2(5700, 3000), "area": Rect2(4644, 2596, 1500, 1500)}}
	axis = Axis.find(corners, 0, SIZE, false)
	_check(axis.get("origin") == Vector2(400, 900), "corner areas: no strip rule")
