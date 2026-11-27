extends SceneTree
# The shortcuts that keep large games fast must not change what is seen (tests/test_performance.py), no bridge:
# godot --headless --path client --script res://host_test/performance_run.gd
# Building sites: the index answers like a search through all units. Metal spots: free ones show and turn.
# Standing units: they look exactly like units that run the full update every frame.

const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const UnitView := preload("res://view/unit_view.gd")
const UnitModel := preload("res://view/unit_model.gd")
const UnitCatalog := preload("res://view/unit_catalog.gd")
const DEFS := ["staticmex", "energysolar", "shieldraid"]
const STEP := 1.0 / 60.0

var checks := 0
var failed := false

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	if not ok:
		print("PERF FAIL: %s" % text)
		failed = true

func _run() -> void:
	create_timer(60.0).timeout.connect(func(): quit(1))  # do not hang after a script error
	var finished := 0
	_sites()
	finished += 1
	await _spots()
	finished += 1
	await _standing()
	finished += 1
	_check(finished == 3, "all parts ran")
	await process_frame
	if not failed:
		print("PERF OK: %d checks" % checks)
	quit(1 if failed else 0)

# ---- Building sites

# The expected answer: the first unit of the type within SITE of the point.
func _search(state: WorldState, def: String, point: Vector3) -> int:
	for id in state.units:
		var u: Dictionary = state.units[id]
		if u["defid"] == def and Vector2(u["pos"].x - point.x, u["pos"].z - point.z).length() <= WorldState.SITE:
			return id
	return -1

func _sites() -> void:
	var state := WorldState.new()
	var random := RandomNumberGenerator.new()
	random.seed = 126
	var place := func():  # crowded, across cell borders, also left of the origin
		return Vector3(random.randf_range(-40.0, 120.0), 0, random.randf_range(-40.0, 120.0))
	var asked := 0
	var found := 0
	var wrong := 0
	for round in 400:
		for change in 3:
			var id := random.randi_range(1, 60)
			if random.randf() < 0.2:
				state.remove_unit(id)
				continue
			var old: Dictionary = state.units.get(id, {})
			var keep := not old.is_empty() and random.randf() < 0.6
			state.apply_unit({"id": id, "team": 0, "visibility": "own",
				"defid": old["defid"] if keep else DEFS[random.randi() % DEFS.size()],
				"pos": old["pos"] if keep and random.randf() < 0.5 else place.call()})
		if round == 300:
			state.clear()
		for ask in 12:
			var def: String = DEFS[ask % DEFS.size()]
			var point: Vector3 = place.call()
			if ask >= 6 and not state.units.is_empty():  # at and around a unit, up to just beyond the limit
				var u: Dictionary = state.units.values()[random.randi() % state.units.size()]
				def = u["defid"]
				point = u["pos"] + Vector3(WorldState.SITE * [0.0, 0.999, -0.999, 1.001, -1.001, 0.7][ask - 6], 5.0, 0)
			var expected := _search(state, def, point)
			asked += 1
			found += 1 if expected >= 0 else 0
			wrong += 1 if state.unit_at_site(def, point) != expected else 0
	_check(found > 1000 and asked - found > 1000, "setup: %d of %d questions hit a unit" % [found, asked])
	_check(wrong == 0, "building sites: %d of %d answers differ from the search" % [wrong, asked])

# ---- Metal spots

func _spots() -> void:
	var view := WorldView.new()
	root.add_child(view)
	var state := WorldState.new()
	view.setup(state)
	await process_frame
	state.set_map(Vector2(4096, 4096), "Test")
	state.catalog.spots = [Vector4(500, 0, 500, 2.0), Vector4(900, 0, 500, 2.0)]
	view.ghost.reset_spots()
	var nodes: Array = view.ghost.spot_nodes.map(func(entry): return entry[0])
	view.ghost.animate(1.0, true)
	_check(nodes.all(func(n): return n.visible and is_equal_approx(n.rotation.y, 0.6)), "free spots show and turn")
	state.apply_unit({"id": 1, "defid": "staticmex", "team": 0, "pos": Vector3(503, 0, 498), "dir": 0.0,
		"visibility": "own"})
	view.ghost.animate(2.0, true)
	_check(not nodes[0].visible and nodes[1].visible and is_equal_approx(nodes[1].rotation.y, 1.2),
		"a taken spot hides, the free one keeps turning")
	state.remove_unit(1)
	view.ghost.animate(3.0, true)
	_check(nodes[0].visible and is_equal_approx(nodes[0].rotation.y, 1.8) and is_equal_approx(nodes[0].scale.x, 0.8),
		"a freed spot shows again, turned by the current clock")
	view.queue_free()

# ---- Standing units

# A model with every part PieceRig moves, named as the converted assets name them.
func _pieces(names: Array) -> Node3D:
	var top := Node3D.new()
	for name in names:
		var n := Node3D.new()
		n.name = name
		n.position = Vector3(1, 2, 3)
		var mesh := MeshInstance3D.new()
		mesh.mesh = BoxMesh.new()
		n.add_child(mesh)
		top.add_child(n)
		mesh.owner = top
		n.owner = top
	return top

func _view(defid: String, kind: String) -> UnitView:
	var unit := {"defid": defid, "visibility": "own", "team": 0, "dir": 0.3}
	var view := UnitView.new()
	view.setup(unit, UnitCatalog.look(unit, null, {}), null, Vector3(100, 0, 100))
	if kind != "":
		var building := kind == "building"
		var parts := _pieces(["fan", "radar_head", "head", "tamper", "drill1", "hinge_l"] if building else
			["lthigh", "rthigh", "lshin", "rshin", "lfoot", "rfoot", "pelvis", "head"])
		view.model.add_child(parts)
		var rig := UnitModel.PieceRig.new()
		rig.setup(parts, {"cadence": 9.0}, building)
		view.rig = rig
	view.clock = 2.5
	return view

# Everything the unit shows.
func _look(view: UnitView) -> Array:
	var out := [view.position, view.base.visible, view.base.transparency,
		view.dust != null and view.dust.emitting]
	for n in view.find_children("*", "Node3D", true, false):
		out.append((n as Node3D).transform)
		out.append((n as Node3D).visible)
	return out

func _same(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if a[i] is Transform3D or a[i] is Vector3:
			if not a[i].is_equal_approx(b[i]):
				return false
		elif a[i] != b[i]:
			return false
	return true

func _standing() -> void:
	for case in [["shieldraid", ""], ["shieldraid", "walker"], ["staticmex", "building"], ["energysolar", ""],
			["dynstrike1", ""], ["gunshipraid", ""]]:
		var quick := _view(case[0], case[1])
		var full := _view(case[0], case[1])  # the reference: never takes the shortcut
		root.add_child(quick)
		root.add_child(full)
		var settled := 0
		var differ := -1
		var moved := 0  # frames in which something changed while the quick one stood
		var previous: Array = []
		for frame in 900:
			if frame % 6 == 0:  # snapshots: standing, walking, turning on the spot, standing, a jump
				var target := Vector3(100, 0, 100)
				var dir := 0.3
				if frame >= 120:
					target = Vector3(100 + minf(frame - 120, 120.0), 0, 100)
				if frame >= 420:
					dir = 2.0
				if frame >= 780:
					target = Vector3(2000, 0, 100)
				for v in [quick, full]:
					full.settled = false
					v.move_to(target, dir, 0.1)
			if frame == 540 or frame == 570 or frame == 660:  # under construction, progressing, finished
				for v in [quick, full]:
					v.set_build({540: 0.2, 570: 0.7, 660: -1.0}[frame])
			var far := 0.0 if frame < 300 else (0.5 if frame < 360 else 1.0 if frame < 400 else 0.0)
			full.settled = false
			var was: bool = quick.settled
			quick.animate(STEP, far)
			full.animate(STEP, far)
			var now := _look(quick)
			if was:
				settled += 1
				moved += 1 if not previous.is_empty() and not _same(now, previous) else 0
			previous = now
			if differ < 0 and not _same(now, _look(full)):
				differ = frame
		_check(settled > 400, "%s %s: stood in %d of 900 frames" % [case[0], case[1], settled])
		_check(differ < 0, "%s %s: looks differ from the full update from frame %d" % [case[0], case[1], differ])
		if case[1] != "":
			_check(moved > 300, "%s %s: parts keep moving while standing (%d frames)" % [case[0], case[1], moved])
		quick.free()
		full.free()
