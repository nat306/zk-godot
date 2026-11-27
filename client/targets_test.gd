extends "res://play_test.gd"
# --targets-test: target commands against the mock scene targets (tests/test_client.py) through real mouse and
# keyboard events: button and key, target selection, cancel, Shift queue and the jump arc. Exit 0 only if all
# expectations hold.

const JumpArc := preload("res://view/jump_arc.gd")
const LEFT := MOUSE_BUTTON_LEFT
const RIGHT := MOUSE_BUTTON_RIGHT
const JUMPERS := [400, 401]
const TRANSPORT := 410
const RAID := 312  # cannot jump
const NEAR := Vector3(1700, 0, 2900)   # in range of both jumpers (400 elmos)
const FAR := Vector3(2300, 0, 2900)    # out of range
const AWAY := Vector3(1900, 0, 3300)   # empty ground
const REFUSED := Vector3(1900, 0, 2750)  # the mock never queues a jump onto this spot
const NORTH := [Vector3(1700, 0, 2550), Vector3(1850, 0, 2450)]  # the mock flies these jumps

func _run() -> void:
	await _until(func(): return state.phase == "running" and state.units.has(TRANSPORT) \
		and state.catalog.units.has("jumpraid"), "scene targets present", 90.0)
	if failed:
		return
	await _frames(10)
	_wall()
	await _jump()
	await _jump_queue()
	await _jump_marks()
	await _guard()
	await _reclaim()
	await _transport()
	await _special()
	if not failed:
		print("TEST OK: %d checks, %d commands" % [checks, sent.size()])
		get_tree().quit(0)

func _body(m: Dictionary) -> Dictionary:
	var out := m.duplicate()
	for key in ["protocol_version", "id", "seq"]:
		out.erase(key)
	return out

# The single command sent since "from" (and accepted by the mock), else {}.
func _one(from: int) -> Dictionary:
	if not _check(sent.size() == from + 1, "one command: %s" % [sent.slice(from).map(_body)]):
		return {}
	var m: Dictionary = sent[from]
	await _until(func(): return accepted.has(m["id"]), "accepted: %s" % _body(m))
	return _body(m)

func _at(params: Array, point: Vector3) -> bool:
	return params.size() >= 3 and Vector2(params[0] - point.x, params[2] - point.z).length() < 4.0

func _select(units: Array) -> void:
	controls.cancel_mode()
	state.select(units)
	await _frames(20)  # the catalog answers the selection

func _aim(point: Vector3, mods := {}) -> void:
	_motion(_screen_of(point), 0, mods)
	await _frames()

# Button of the command in the widget, pressed with the left mouse button.
func _use_button(name: String) -> bool:
	var tile: Control = panel.tiles.get(name)
	if not _check(tile != null and tile.is_visible_in_tree(), "button %s shown" % name):
		return false
	await _click(tile.get_global_rect().get_center())
	return _check(controls.order == name and panel.tiles[name].active,
		"button %s starts the target selection" % name)

# Right click and Esc leave the target selection without a command.
func _cancels(key: Key, name: String) -> void:
	var before := sent.size()
	for way in ["right click", "Esc"]:
		await _key(key)
		_check(controls.order == name, "%s: target selection" % name)
		if way == "Esc":
			await _key(KEY_ESCAPE)
		else:
			await _click(_screen_of(AWAY), RIGHT)
		_check(controls.order == "" and sent.size() == before and not view.jump.visible,
			"%s cancelled by %s without a command" % [name, way])

func _wall() -> void:
	var start := Vector3(0, 0, 0)
	var target := Vector3(400, 0, 0)
	var flat := func(_x, _z): return 0.0
	var wall := func(x, _z): return 400.0 if x > 200.0 and x < 220.0 else 0.0
	var low := func(x, _z): return 150.0 if x > 200.0 and x < 220.0 else 0.0
	_check(JumpArc.blocked_at(start, target, 180.0, flat) < 0.0, "flat ground: free")
	var hit: float = JumpArc.blocked_at(start, target, 180.0, wall)
	_check(hit > 0.4 and hit < 0.6, "a wall higher than the arc blocks half way: %s" % hit)
	_check(JumpArc.blocked_at(start, target, 180.0, low) < 0.0, "a wall below the arc does not block")
	_check(JumpArc.point(start, target, 180.0, 0.5) == Vector3(200, 180, 0) \
		and JumpArc.point(start, target, 180.0, 1.0) == target, "parabola: top in the middle, ends on the target")

func _jump() -> void:
	await _select(JUMPERS + [RAID])
	await _look(Vector3(1800, 0, 2900), 1500.0)
	_check(panel.tiles.has("jump") and panel.tiles["jump"].key == "J", "jump button with key J")
	_check(not view.jump.visible, "no arc without the target selection")
	await _cancels(KEY_J, "jump")
	if not await _use_button("jump"):
		return
	await _aim(NEAR)
	var arcs: Array = view.jump.arcs
	_check(view.jump.visible and arcs.size() == 2 and view.jump.mesh.get_surface_count() == 1,
		"one arc per jumper, the other unit has none: %d" % arcs.size())
	if arcs.size() != 2:
		return
	_check(arcs.all(func(a): return a["in_range"] and a["range"] == 400.0 and a["height"] == 180.0 \
		and not a["estimate"] and a["blocked"] < 0.0 and _at([a["target"].x, 0, a["target"].z], NEAR)),
		"arc data from the catalog, in range: %s" % [arcs])
	_check(arcs.map(func(a): return a["start"]) == JUMPERS.map(func(id): return state.units[id]["pos"]),
		"arcs start at the units")
	await _aim(FAR)
	_check(view.jump.arcs.size() == 2 and view.jump.arcs.all(func(a): return not a["in_range"]), "out of range")
	await _aim(NEAR)
	var before := sent.size()
	await _click(_screen_of(NEAR))
	var m: Dictionary = await _one(before)
	_check(m.get("cmd") == 38521 and m.get("units") == JUMPERS and _at(m.get("params", []), NEAR) \
		and not m.has("queue"), "jump command: %s" % m)
	_check(controls.order == "" and not view.jump.visible, "arc gone after the click")
	_check(JUMPERS.all(func(id): return state.orders.get(id, []).size() == 1 \
		and state.orders[id][0]["type"] == "jump"), "jump target noted")
	state.tick(state.STALL_TIME + 1.0)
	state.tick(state.STALL_TIME + 1.0)
	_check(state.orders.get(400, []).size() == 1, "a jump waiting for its reload keeps its target")

# Shift keeps the selection and queues; the next arc starts at the last open target.
func _jump_queue() -> void:
	await _key(KEY_J)
	var second := Vector3(1900, 0, 3000)
	await _aim(second, {"shift": true})
	_check(view.jump.arcs.size() == 2 and view.jump.arcs.all(func(a):
		return _at([a["start"].x, 0, a["start"].z], NEAR) and not a["estimate"] and a["in_range"]),
		"with Shift the arc starts at the queued jump target: %s" % [view.jump.arcs])
	await _aim(second)
	_check(view.jump.arcs.size() == 2 and view.jump.arcs[0]["start"] == state.units[400]["pos"],
		"without Shift it starts at the unit")
	var before := sent.size()
	await _click(_screen_of(second), LEFT, {"shift": true})
	var m: Dictionary = await _one(before)
	_check(m.get("queue") == true and controls.order == "jump" and state.orders.get(400, []).size() == 2,
		"queued jump, the selection stays: %s" % m)
	await _key(KEY_ESCAPE)
	_check(controls.order == "" and not view.jump.visible, "Esc ends the queued selection")
	state.add_order(400, {"command": "x", "type": "attack", "target": AWAY}, false)
	await _key(KEY_J)
	await _aim(second, {"shift": true})
	_check(view.jump.arcs[0]["estimate"] and _at([view.jump.arcs[0]["start"].x, 0, view.jump.arcs[0]["start"].z], AWAY),
		"after a command that is no movement the start is an estimate")
	controls.cancel_mode()
	before = sent.size()
	await _key(KEY_S)
	await _until(func(): return sent.size() > before and accepted.has(sent[-1]["id"]), "stop accepted")

# Marks follow the engine's command queue, not the distance to the target.
func _jump_marks() -> void:
	await _select(JUMPERS)
	await _look(Vector3(1800, 0, 2650), 1500.0)
	var targets := func(id: int) -> Array: return state.orders.get(id, []).map(func(o): return o["target"].z)
	# A refused target (accepted by the bridge, never in the queue) loses its mark.
	await _key(KEY_J)
	var before := sent.size()
	await _click(_screen_of(REFUSED))
	await _one(before)
	_check(JUMPERS.all(func(id): return state.orders.get(id, []).size() == 1), "refused jump marked at first")
	if not await _until(func(): return JUMPERS.all(func(id): return not state.orders.has(id)),
			"the mark of a refused jump disappears: %s" % [state.orders], 10.0):
		return
	# Landings beside the target: each mark ends when the engine finished its jump, the queued one stays.
	for k in 2:
		await _key(KEY_J)
		before = sent.size()
		await _click(_screen_of(NORTH[k]), LEFT, {"shift": true} if k > 0 else {})
		await _one(before)
	controls.cancel_mode()
	_check(JUMPERS.all(func(id): return state.orders.get(id, []).size() == 2), "two jumps marked: %s" % [state.orders])
	if not await _until(func(): return JUMPERS.all(func(id): return targets.call(id).size() == 1 \
			and absf(targets.call(id)[0] - NORTH[1].z) < 4.0), "first mark gone after landing: %s" % [state.orders], 10.0):
		return
	_check(JUMPERS.all(func(id): return absf(state.units[id]["pos"].x - NORTH[0].x) > 40.0),
		"landed beside the first target")
	await _until(func(): return JUMPERS.all(func(id): return not state.orders.has(id)),
		"all marks gone after the last landing: %s" % [state.orders], 10.0)

# Press the button or key, click a unit, drag a circle; "ground": a click on empty ground sends radius 0.
func _area_command(units: Array, name: String, key: Key, cmd: int, target: int, ground: bool) -> void:
	await _cancels(key, name)
	if not await _use_button(name):
		return
	var before := sent.size()
	await _click(_screen(target))
	var m: Dictionary = await _one(before)
	_check(m.get("cmd") == cmd and m.get("units") == units and m.get("params") == [target] and controls.order == "",
		"%s on a unit: %s" % [name, m])
	await _key(key)
	before = sent.size()
	await _drag(_screen_of(AWAY), _screen_of(AWAY + Vector3(150, 0, 0)))
	await _release(_screen_of(AWAY + Vector3(150, 0, 0)))
	m = await _one(before)
	var p: Array = m.get("params", [])
	_check(m.get("cmd") == cmd and p.size() == 4 and _at(p, AWAY) and absf(p[3] - 150.0) < 4.0, "%s circle: %s" % [name, m])
	await _key(key)
	before = sent.size()
	await _click(_screen_of(AWAY), LEFT, {"shift": true})
	if ground:
		m = await _one(before)
		p = m.get("params", [])
		_check(m.get("queue") == true and p.size() >= 3 and _at(p, AWAY) and (p.size() < 4 or p[3] == 0.0),
			"%s on empty ground, queued: %s" % [name, m])
	else:
		_check(sent.size() == before and controls.order == name, "%s on empty ground: nothing" % name)
		await _drag(_screen_of(AWAY), _screen_of(AWAY + Vector3(150, 0, 0)))
		_button(_screen_of(AWAY + Vector3(150, 0, 0)), LEFT, false, {"shift": true})
		await _frames()
		m = await _one(before)
	_check(controls.order == name, "%s: Shift keeps the selection" % name)
	controls.cancel_mode()

func _guard() -> void:
	await _select([RAID])
	_check(not panel.tiles.has("areaguard"), "a unit without the command has no button")
	await _select([JUMPERS[0]])
	_check(not panel.tiles.has("areaguard") and not panel.tiles.has("settargetcircle"),
		"guard and target circle hidden by default as in Zero-K")
	await _look(Vector3(1600, 0, 3100), 1500.0)
	await _key(KEY_G)
	_check(controls.order == "areaguard", "key G works while the button is hidden")
	controls.cancel_mode()
	for name in ["areaguard", "settargetcircle"]:
		main.host.settings.set_value("orders", name, true)
	await _frames()
	await _area_command([JUMPERS[0]], "areaguard", KEY_G, 13922, RAID, true)
	await _area_command([JUMPERS[0]], "settargetcircle", KEY_T, 34925, RAID, true)

func _reclaim() -> void:
	await _select([CON])
	await _look(Vector3(1600, 0, 3100), 1500.0)
	await _area_command([CON], "reclaim", KEY_E, 90, RAID, false)
	# Resurrect shares T with the target circle and never takes a unit.
	await _cancels(KEY_T, "resurrect")
	if not await _use_button("resurrect"):
		return
	var before := sent.size()
	await _click(_screen(RAID))
	await _click(_screen_of(AWAY))
	_check(sent.size() == before and controls.order == "resurrect", "resurrect: no unit and no empty ground")
	await _drag(_screen_of(AWAY), _screen_of(AWAY + Vector3(150, 0, 0)))
	await _release(_screen_of(AWAY + Vector3(150, 0, 0)))
	var m: Dictionary = await _one(before)
	_check(m.get("cmd") == 125 and m.get("params", []).size() == 4, "resurrect circle: %s" % m)
	await _cancels(KEY_W, "areamex")
	if not await _use_button("areamex"):
		return
	before = sent.size()
	await _click(_screen_of(AWAY))
	m = await _one(before)
	_check(m.get("cmd") == 30100 and m.get("params", []).size() == 4 and m["params"][3] == 0.0, "mex click: %s" % m)

func _transport() -> void:
	await _select([TRANSPORT])
	await _look(Vector3(1500, 0, 3000), 1500.0)
	await _area_command([TRANSPORT], "loadunits", KEY_L, 75, RAID, false)
	await _cancels(KEY_U, "unloadunits")
	if not await _use_button("unloadunits"):
		return
	var before := sent.size()
	await _click(_screen_of(AWAY))
	var m: Dictionary = await _one(before)
	var p: Array = m.get("params", [])
	_check(m.get("cmd") == 80 and _at(p, AWAY) and p.size() == 4 and p[3] == 0.0, "unload at a point: %s" % m)
	await _key(KEY_U)
	before = sent.size()
	await _drag(_screen_of(AWAY), _screen_of(AWAY + Vector3(150, 0, 0)))
	await _release(_screen_of(AWAY + Vector3(150, 0, 0)))
	m = await _one(before)
	_check(m.get("cmd") == 80 and m.get("params", []).size() == 4 and absf(m["params"][3] - 150.0) < 4.0,
		"unload circle: %s" % m)
	await _key(KEY_G)
	_check(controls.order == "areaguard", "transport: guard")
	controls.cancel_mode()

# Weapons and beacon: D picks the command the selection offers.
func _special() -> void:
	for run in [[[JUMPERS[0]], "manualfire", 105], [[TRANSPORT], "airmanualfire", 38571]]:
		await _select(run[0])
		await _look(Vector3(1500, 0, 3000), 1500.0)
		await _cancels(KEY_D, run[1])
		if not await _use_button(run[1]):
			return
		var before := sent.size()
		await _click(_screen_of(AWAY))
		var m: Dictionary = await _one(before)
		_check(m.get("cmd") == run[2] and _at(m.get("params", []), AWAY), "%s at a point: %s" % [run[1], m])
		await _key(KEY_D)
		before = sent.size()
		await _click(_screen(RAID))
		m = await _one(before)
		_check(m.get("params") == [RAID], "%s on a unit: %s" % [run[1], m])
	await _select([TRANSPORT])
	if not await _use_button("placebeacon"):
		return
	var before := sent.size()
	await _click(_screen_of(AWAY), LEFT, {"shift": true})
	var m: Dictionary = await _one(before)
	_check(m.get("cmd") == 35170 and m.get("queue") == true and controls.order == "placebeacon", "beacon queued: %s" % m)
	controls.cancel_mode()
