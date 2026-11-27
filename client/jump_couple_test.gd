extends "res://couple_test.gd"
# --jump-couple-test=<flag file>: jump against the real bridge and Zero-K (tests/couple_run.py jump, jumpraids
# spawned by zkg_behaviourprobe.lua): catalog field, button and key, arc, command and the jumps themselves.
# One line "KOPPLUNG PASS|FAIL" per point. Exit 0 without FAIL.

const UNIT := "jumpraid"
const AT := Vector3(3500, 0, 2000)  # behaviour_check.py ORDERS_OWN "jump"
const HOP := Vector3(300, 0, 0)

var jumper := -1
var peak := 0.0  # highest y of the jumper since it was reset

func _run() -> void:
	if not _verdict("verbindung", await _wait(func(): return main.link.is_open(), 240.0), "bridge connected"):
		return _done()
	var spawned := func(): return _of(["own"], UNIT).filter(func(id): return _dist(state.position_of(id), AT) < 80.0)
	if not _verdict("jumper", await _wait(func(): return state.phase == "running" and not spawned.call().is_empty(),
			200.0), "a jumpraid at the start spot"):
		return _done()
	jumper = spawned.call()[0]
	state.unit_changed.connect(func(id):
		if id == jumper:
			peak = maxf(peak, state.position_of(id).y))
	var jump: Dictionary = state.catalog.info(UNIT).get("jump", {})
	_verdict("catalog_jump", jump.get("range") == 400.0 and jump.get("height", 0.0) > 0.0,
		"%s, types with jump: %d" % [jump, state.catalog.units.values().filter(func(t): return t.has("jump")).size()])
	await _sleep(3.0)
	state.select([jumper])
	var offered := await _wait(func(): return panel.tiles.has("jump"), 10.0)
	if not _verdict("button", offered and panel.tiles["jump"].key == "J", "jump button with key J"):
		return _done()
	var from: Vector3 = state.position_of(jumper)
	var first := from + HOP
	var second := first + Vector3(0, 0, 300)
	await _look(first, 1500.0)
	await _key(KEY_J)
	_motion(_screen_of(from + Vector3(700, 0, 0)))
	await _frames()
	_verdict("arc_far", view.jump.arcs.size() == 1 and not view.jump.arcs[0]["in_range"], str(view.jump.arcs))
	_motion(_screen_of(first))
	await _frames()
	_verdict("arc_near", view.jump.arcs.size() == 1 and view.jump.arcs[0]["in_range"] \
		and view.jump.arcs[0]["height"] == jump.get("height"), str(view.jump.arcs))
	var ground: float = from.y
	peak = ground
	var before := sent.size()
	await _click(_screen_of(first))
	var command := _sent_since(before, "cmd")
	_verdict("command", await _answered(command) and command.get("cmd") == 38521, str(command))
	var landed := await _wait(func(): return _dist(state.position_of(jumper), first) < 40.0 \
		and absf(state.position_of(jumper).y - ground) < 30.0, 20.0)
	_verdict("jump", landed and peak - ground > 40.0, "distance to target %.0f, highest point %.0f above the start" \
		% [_dist(state.position_of(jumper), first), peak - ground])
	# Queued while the jets reload: the order stays shown and the unit jumps after the reload.
	await _sleep(1.0)
	await _key(KEY_J)
	var before_queue := sent.size()
	peak = state.position_of(jumper).y
	ground = peak
	await _click(_screen_of(second), MOUSE_BUTTON_LEFT, {"shift": true})
	command = _sent_since(before_queue, "cmd")
	_verdict("command_queued", await _answered(command) and command.get("queue") == true, str(command))
	controls.cancel_mode()
	await _sleep(state.STALL_TIME + 1.0)
	var waiting := _dist(state.position_of(jumper), second) > 100.0
	var shown: bool = state.orders.has(jumper) and state.orders[jumper][0]["type"] == "jump"
	_verdict("reload_wait", not waiting or shown, "still waiting=%s, target shown=%s" % [waiting, shown])
	landed = await _wait(func(): return _dist(state.position_of(jumper), second) < 40.0 \
		and absf(state.position_of(jumper).y - ground) < 40.0, 30.0)
	_verdict("jump_queued", landed and peak - ground > 40.0, "distance to target %.0f, highest point %.0f above" \
		% [_dist(state.position_of(jumper), second), peak - ground])
	_done()
