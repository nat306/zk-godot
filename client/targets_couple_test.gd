extends "res://couple_test.gd"
# --targets-couple-test=<flag file>: the commands with a target against the real bridge and Zero-K
# (tests/couple_run.py targets, scene of behaviour_check.py spawned by zkg_behaviourprobe.lua) through mouse and
# keyboard events. What the engine did comes from the probe's ZKGB lines in the infolog next to the flag file.
# One line "KOPPLUNG PASS|FAIL" per point. Exit 0 without FAIL.

const JUMP_CMD := 38521
const LEFT := MOUSE_BUTTON_LEFT

var engine := {}   # unit id -> last "ZKGB x" line as Dictionary
var peak := {}     # unit id -> highest altitude above ground since it was reset
var wrecks := []   # features of the last complete report
var group := {}    # "ZKGB group" line
var level := 0.0   # height of the jumpers before the first jump (the client has no terrain heights headless)
var _seen := []
var _read := 0

func _poll() -> void:
	var file := FileAccess.open(flag.get_base_dir().path_join("infolog.txt"), FileAccess.READ)
	if file == null or file.get_length() <= _read:
		return
	file.seek(_read)
	var text := file.get_buffer(file.get_length() - _read).get_string_from_utf8()
	var cut := text.rfind("\n")
	if cut < 0:
		return
	text = text.substr(0, cut + 1)
	_read += text.to_utf8_buffer().size()
	for line in text.split("\n", false):
		var at := line.find("ZKGB ")
		if at < 0:
			continue
		var words := line.substr(at + 5).split(" ", false)
		var v := {}
		for w in words.slice(1):
			var pair := w.split("=")
			if pair.size() == 2:
				v[pair[0]] = pair[1]
		match words[0]:
			"x":
				var id := int(v["id"])
				engine[id] = v
				peak[id] = maxf(peak.get(id, 0.0), float(v["alt"]))
			"f":
				_seen.append(v)
			"end":
				wrecks = _seen
				_seen = []
			"group":
				group = v
			"jumpspot", "nojumpgroup", "spawn":
				print("KOPPLUNG INFO %s" % line.substr(at))

func _process(_delta: float) -> void:
	if flag != "":
		_poll()

func _own(def: String) -> Array:
	var list := _of(["own"], def)
	list.sort_custom(func(a, b): return state.position_of(a).z < state.position_of(b).z)
	return list

func _ground_at(x: float, z: float) -> Vector3:
	return Vector3(x, 0, z)

func _select(units: Array) -> void:
	controls.cancel_mode()
	state.select(units)
	await _sleep(1.0)  # the bridge answers with the command catalog

func _send(action: Callable, type := "cmd") -> Dictionary:
	var before := sent.size()
	await action.call()
	var command := _sent_since(before, type)
	var ok := await _answered(command)
	var out := command.duplicate()
	out["ok"] = ok
	for key in ["protocol_version", "id", "seq", "msg", "type"]:
		out.erase(key)
	return out

func _click_at(point: Vector3, mods := {}) -> Dictionary:
	return await _send(func(): await _click(_screen_of(point), LEFT, mods))

func _drag_area(center: Vector3, radius: float) -> Dictionary:
	return await _send(func():
		var to := _screen_of(center + Vector3(radius, 0, 0))
		await _drag(_screen_of(center), to)
		await _release(to))

func _unit(id: int, key: String) -> String:
	return str(engine.get(id, {}).get(key, "?"))

func _run() -> void:
	if not _verdict("connection", await _wait(func(): return main.link.is_open(), 240.0), "bridge connected"):
		return _done()
	var ready := func(): return state.phase == "running" and not group.is_empty() and _own("jumpraid").size() >= 10 \
		and _own("gunshiptrans").size() == 1 and _own("shieldraid").size() >= 2 and _own("striderdante").size() == 2 \
		and _own("bomberassault").size() == 2 and _own("athena").size() == 1 and _own("cloakcon").size() == 2 and wrecks.size() == 5
	if not _verdict("scene", await _wait(ready, 200.0), "group %s, own %s" % [group,
			_of(["own"]).map(func(id): return state.units[id]["defid"])]):
		return _done()
	await _sleep(8.0)  # spawned units settle, aircraft take off
	await _jump_group()
	await _transport()
	await _manual_fire()
	await _wreck_areas()
	await _mex()
	_done()

# ---- Jump

func _marks(units: Array) -> Array:
	return units.map(func(id): return state.orders.get(id, []).filter(func(o): return o["type"] == "jump").size())

# Waits until no jumper has a mark; early counts samples with a unit high above the flat jump area and without a mark.
func _marks_gone(units: Array, seconds: float) -> Dictionary:
	var early := [0]
	var gone := await _wait(func():
		for id in units:
			if not state.orders.has(id) and state.position_of(id).y - level > 40.0:
				early[0] += 1
		return units.all(func(id): return not state.orders.has(id)), seconds)
	return {"gone": gone, "early": early[0]}

func _jump_group() -> void:
	var units := _own("jumpraid").slice(0, 10)
	var center := _ground_at(float(group["x"]), float(group["z"]))
	var steep := _ground_at(float(group["steepx"]), float(group["steepz"]))
	var away := (center - steep).normalized()
	var side := Vector3(-away.z, 0, away.x)
	var first := center + away * 140.0
	level = state.position_of(units[0]).y
	await _select(units)
	await _look(center, 1500.0)
	_verdict("jump_button", panel.tiles.has("jump") and panel.tiles["jump"].key == "J", "%d jumpers" % units.size())
	# Group jump onto one point: the game spreads the landings.
	peak.clear()
	await _key(KEY_J)
	var m := await _click_at(first)
	_verdict("group_command", m["ok"] and m.get("cmd") == JUMP_CMD and m.get("units", []).size() == 10 \
		and _marks(units).all(func(n): return n == 1), "%s marks %s" % [m.get("params"), _marks(units)])
	var end := await _marks_gone(units, 40.0)
	var off: Array = units.map(func(id): return roundi(_dist(state.position_of(id), first)))
	var high: Array = units.map(func(id): return roundi(peak.get(id, 0.0)))
	_verdict("group_jump", end["gone"] and end["early"] == 0 and off.all(func(d): return d < 200) and high.all(func(h): return h > 40),
		"marks gone=%s, landed %s elmos from the target (over 40: %d), highest %s, in the air without mark: %d" \
		% [end["gone"], off, off.filter(func(d): return d > 40).size(), high, end["early"]])
	await _sleep(12.0)  # jump jets load again
	# Refused target: accepted by the bridge, never queued by the game.
	var before: Array = units.map(func(id): return state.position_of(id))
	await _look(steep, 900.0)
	peak.clear()
	await _key(KEY_J)
	m = await _click_at(steep)
	var params: Array = m.get("params", [0, 0, 0])
	var marked := _marks(units)
	var started := Time.get_ticks_msec()
	end = await _marks_gone(units, 15.0)
	var moved: Array = range(10).map(func(i): return roundi(_dist(state.position_of(units[i]), before[i])))
	_verdict("blocked_jump", m["ok"] and _dist(_ground_at(params[0], params[2]), steep) < 24.0 \
		and marked.all(func(n): return n == 1) and end["gone"] and moved.all(func(d): return d < 30) \
		and units.all(func(id): return peak.get(id, 0.0) < 30.0),
		"target %s (steep spot %s), marks %s gone=%s after %.1f s, moved %s" % [params, steep, marked, end["gone"],
		(Time.get_ticks_msec() - started) / 1000.0, moved])
	# Queue of three: valid, refused, valid.
	var second := first + side * 150.0
	var third := first - side * 100.0
	await _look(first, 1500.0)
	await _key(KEY_J)
	await _click_at(second, {"shift": true})
	await _look(steep, 900.0)
	await _click_at(steep, {"shift": true})
	await _look(first, 1500.0)
	m = await _click_at(third, {"shift": true})
	controls.cancel_mode()
	marked = _marks(units)
	var two := await _wait(func(): return _marks(units).all(func(n): return n <= 2), 8.0)
	var one := await _wait(func(): return _marks(units).all(func(n): return n <= 1), 40.0)
	var left: Array = units.map(func(id): return state.orders[id][0]["target"] if state.orders.has(id) else null)
	var last_kept := left.all(func(t): return t == null or _dist(t, third) < 24.0)
	end = await _marks_gone(units, 60.0)
	off = units.map(func(id): return roundi(_dist(state.position_of(id), third)))
	_verdict("jump_queue", m["ok"] and marked.all(func(n): return n == 3) and two and one and last_kept \
		and end["gone"] and end["early"] == 0 and off.all(func(d): return d < 200),
		"marks %s, refused one gone=%s, last one kept=%s, all gone=%s, landed %s from the last target, no mark in air: %d" \
		% [marked, two, last_kept, end["gone"], off, end["early"]])

# ---- Transport

func _carried(id: int, by: int) -> bool:
	return int(_unit(id, "carrier")) == by

func _down(id: int) -> bool:
	return int(_unit(id, "carrier")) == 0 and float(_unit(id, "alt")) < 10.0

func _transport() -> void:
	var carrier: int = _own("gunshiptrans")[0]
	var cargo := _own("shieldraid")
	cargo = cargo.filter(func(id): return _dist(state.position_of(id), _ground_at(2100, 950)) < 300.0)
	if cargo.size() != 2:
		_verdict("load_unit", false, "cargo %s" % [cargo])
		return
	var a: int = cargo[0]
	await _select([carrier])
	await _look(state.position_of(a), 900.0)
	await _key(KEY_L)
	var m := await _send(func(): await _click(_screen(a)))
	var ok := await _wait(func(): return _carried(a, carrier), 40.0)
	_verdict("load_unit", m["ok"] and m.get("cmd") == 75 and ok, "%s, carrier of %d: %s" % [m, a, _unit(a, "carrier")])
	var point := _ground_at(2350, 950)
	await _look(point, 900.0)
	await _key(KEY_U)
	m = await _click_at(point)
	ok = await _wait(func(): return _down(a), 60.0)
	_verdict("unload_point", m["ok"] and m.get("cmd") == 80 and ok and _dist(state.position_of(a), point) < 100.0,
		"%s, %.0f elmos from the point, carrier %s alt %s" % [m, _dist(state.position_of(a), point),
		_unit(a, "carrier"), _unit(a, "alt")])
	await _sleep(2.0)
	var middle: Vector3 = (state.position_of(cargo[0]) + state.position_of(cargo[1])) * 0.5
	var radius := _dist(state.position_of(cargo[0]), state.position_of(cargo[1])) * 0.5 + 80.0
	await _look(middle, 1300.0)
	await _key(KEY_L)
	m = await _drag_area(middle, radius)
	var loaded := func(): return cargo.filter(func(id): return _carried(id, carrier))
	ok = await _wait(func(): return not loaded.call().is_empty(), 60.0)
	_verdict("load_area", m["ok"] and m.get("cmd") == 75 and m.get("params", []).size() == 4 and ok,
		"%s, loaded %s" % [m, loaded.call()])
	if not ok:
		return
	var taken: int = loaded.call()[0]
	var area := _ground_at(2300, 1350)
	await _look(area, 1100.0)
	await _key(KEY_U)
	m = await _drag_area(area, 160.0)
	ok = await _wait(func(): return _down(taken), 60.0)
	_verdict("unload_area", m["ok"] and m.get("cmd") == 80 and m.get("params", []).size() == 4 and ok \
		and _dist(state.position_of(taken), area) < 190.0, "%s, %.0f elmos from the centre, carrier %s" \
		% [m, _dist(state.position_of(taken), area), _unit(taken, "carrier")])

# ---- Manual fire

# The manual weapon fired: its reload state (frame when ready again) moved ahead, or a bomber ran dry.
func _fired(id: int, before: String, seconds: float) -> bool:
	return await _wait(func(): return _unit(id, "manual") != before or _unit(id, "noammo") != "0", seconds)

func _shoot(name: String, id: int, button: String, cmd: int, target: int, point: Vector3) -> void:
	await _select([id])
	await _look(point, 1300.0)
	var before := _unit(id, "manual")
	if not _verdict(name + "_button", panel.tiles.has(button), "%s of %s" % [panel.tiles.keys(), state.units[id]["defid"]]):
		return
	await _key(KEY_D)
	var chosen: String = controls.order
	var m := await _send(func(): await _click(_screen(target) if target >= 0 else _screen_of(point)))
	var fired := await _fired(id, before, 60.0)
	_verdict(name, chosen == button and m["ok"] and m.get("cmd") == cmd \
		and m.get("params", []).size() == (1 if target >= 0 else 3) and fired,
		"key D chose %s, %s, weapon %s -> %s noammo=%s" % [chosen, m, before, _unit(id, "manual"), _unit(id, "noammo")])

func _manual_fire() -> void:
	var dantes := _own("striderdante")
	var bombers := _own("bomberassault")
	await _shoot("manual_fire_ground", dantes[0], "manualfire", 105, -1, state.position_of(dantes[0]) + Vector3(250, 0, 0))
	await _shoot("air_manual_fire_ground", bombers[0], "airmanualfire", 38571, -1, _ground_at(1700, 3100))
	FileAccess.open(flag.get_base_dir().path_join("zkg_targets.flag"), FileAccess.WRITE).close()
	var pylon := func(at: Vector3) -> Array:
		return _of(["enemy"], "energypylon").filter(func(id): return _dist(state.position_of(id), at) < 100.0)
	var near := [_ground_at(1350, 2400), _ground_at(1500, 3500)]
	# A pylon appears as a unit once the shooter's side sees it.
	var seen := await _wait(func(): return near.all(func(at): return not pylon.call(at).is_empty()), 30.0)
	if not _verdict("enemy_targets", seen, "pylons in sight: %s" % [_of(["enemy"])]):
		return
	var first: int = pylon.call(near[0])[0]
	await _shoot("manual_fire_unit", dantes[1], "manualfire", 105, first, state.position_of(first))
	var second: int = pylon.call(near[1])[0]
	await _shoot("air_manual_fire_unit", bombers[1], "airmanualfire", 38571, second, state.position_of(second))

# ---- Reclaim, resurrect, mex

func _wrecks_near(at: Vector3) -> Array:
	return wrecks.filter(func(f): return _dist(_ground_at(float(f["x"]), float(f["z"])), at) < 200.0)

func _wreck_areas() -> void:
	var cons := _own("cloakcon")
	var spot := _ground_at(4760, 835)
	var count := _wrecks_near(spot).size()
	await _select([cons[0]])
	await _look(spot, 1100.0)
	await _key(KEY_E)
	var m := await _drag_area(spot, 150.0)
	var ok := await _wait(func(): return _wrecks_near(spot).is_empty(), 90.0)
	_verdict("reclaim_area", count == 3 and m["ok"] and m.get("cmd") == 90 and m.get("params", []).size() == 4 and ok,
		"%s, wrecks %d -> %d" % [m, count, _wrecks_near(spot).size()])
	var athena: int = _own("athena")[0]
	var graves := _ground_at(4780, 1420)
	count = _wrecks_near(graves).size()
	var raised := func(): return _of(["own"], "shieldraid").filter(func(id):
		return _dist(state.position_of(id), graves) < 200.0)
	await _select([athena])
	await _look(graves, 1100.0)
	var button := await _wait(func(): return panel.tiles.has("resurrect"), 5.0)
	await _key(KEY_T)
	var chosen: String = controls.order
	m = await _drag_area(graves, 150.0)
	ok = await _wait(func(): return _wrecks_near(graves).is_empty() and raised.call().size() == 2, 120.0)
	_verdict("resurrect_area", button and chosen == "resurrect" and count == 2 and m["ok"] and m.get("cmd") == 125 \
		and m.get("params", []).size() == 4 and ok, "key T chose %s, %s, wrecks %d -> %d, raised %s" \
		% [chosen, m, count, _wrecks_near(graves).size(), raised.call()])

func _mex() -> void:
	var con: int = _own("cloakcon")[1]
	var at: Vector3 = state.position_of(con)
	var spots: Array = state.catalog.spots.map(func(s): return Vector3(s.x, s.y, s.z))
	spots.sort_custom(func(a, b): return _dist(a, at) < _dist(b, at))
	var mexes := func(spot: Vector3): return _of(["own"], "staticmex").filter(func(id):
		return _dist(state.position_of(id), spot) < 40.0)
	for run in ["key", "button"]:
		var spot: Vector3 = spots[0 if run == "key" else 1]
		await _select([con])
		await _look(spot, 900.0)
		if run == "key":
			await _key(KEY_W)
		else:
			var tile: Control = panel.tiles.get("areamex")
			if tile != null:
				await _click(tile.get_global_rect().get_center())
		var chosen: String = controls.order
		var m := await _click_at(spot)
		var ok := await _wait(func(): return not mexes.call(spot).is_empty() \
			and not state.units[mexes.call(spot)[0]].has("build"), 120.0)
		_verdict("mex_" + run, chosen == "areamex" and m["ok"] and m.get("cmd") == 30100 and ok,
			"chose %s, %s, finished mex at %s: %s" % [chosen, m, spot, mexes.call(spot)])

func _done() -> void:
	print("KOPPLUNG INFO Ablehnungen: %s, Befehle: %d, angenommen: %d" % [rejected, sent.size(), accepted.size()])
	print("KOPPLUNG ERGEBNIS %s" % [tally])
	get_tree().quit(1 if tally["FAIL"] > 0 else 0)
