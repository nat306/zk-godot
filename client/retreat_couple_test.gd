extends "res://gestures_couple_test.gd"
# --retreat-couple-test=<flag file>: retreat zones and order options against the real bridge and Zero-K
# (tests/couple_run.py retreat, scene gestures of behaviour_check.py spawned by zkg_behaviourprobe.lua) through the
# tiles of the widgets "retreat" and "behaviour" and mouse events. --without-gesture is the counter run: the same
# steps without the tiles (no zone tile, no cancel tile, the switches keep their defaults). Zones are read from the
# bridge's game message, queues from the probe's lines in the infolog, retreat states from the command
# descriptions the bridge reads from the engine for the selection. One line
# "RESULT <name>: works|no effect|untestable - <detail>". Exit 0 if every result is "works"; in the counter run
# every result must be "no effect".

const FIGHT_CMD := 16
const DOUBLE_CLICK_MS := 270  # DoubleClickTime in the springsettings.cfg of couple_run.py retreat
const CHECKS := ["zone_place", "zone_remove", "retreat_cancel", "double_click_fight", "guard_kept"]
const ZONE := Vector3(3600, 0, 2600)
const FIGHT_GOAL := Vector3(4700, 0, 2000)

func _run() -> void:
	gesture = not "--without-gesture" in OS.get_cmdline_user_args()
	if not await _wait(func(): return main.link.is_open(), 240.0) \
			or not await _wait(func(): return state.phase == "running" and _find(), 200.0):
		print("BROKEN scene not there: %s" % ids)
		return _done()
	await _sleep(3.0)
	# Saved settings of an earlier run must not decide a result.
	_defaults()
	await _zones()
	await _cancel()
	await _double_click()
	await _guard()
	_defaults()
	_done()

func _defaults() -> void:
	var intents: RefCounted = main.host.widget("behaviour").api.intents
	intents.set_input_option("double_click_fight", false)
	intents.set_input_option("shift_removes_guard", true)

func _zone_at(point: Vector3) -> bool:
	return state.havens.any(func(z): return z["visibility"] == "own" and _dist(z["pos"], point) < 20.0)

func _press_zone_tile() -> void:
	await _click(main.host.widget("retreat").panel.chip.get_global_rect().get_center())

# A click on the retreat tile and one on the ground places a zone; the same inside the zone removes it.
func _zones() -> void:
	var widget: Node = main.host.widget("retreat")
	await _select(["ward"])
	await _look(ZONE, 1500.0)
	var offered := await _wait(func(): return not widget.panel.chip.disabled, 10.0)
	var empty: bool = state.havens.is_empty()
	var before := sent.size()
	if gesture:
		await _press_zone_tile()
	await _click(_screen_of(ZONE))
	var placed := await _wait(func(): return _zone_at(ZONE), 8.0)
	await _sleep(0.5)
	var drawn: int = widget.marks.drawn.size()
	_result("zone_place", offered and empty, placed and drawn == 1,
		"%s sent %s, zones of the game %s, rings drawn %d" % ["tile and map click" if gesture else "map click only",
		JSON.stringify(_sent_since(before, "cmd")), state.havens, drawn])
	if not gesture:  # premise of the removal: a zone, placed through the tile
		await _select(["ward"])
		await _press_zone_tile()
		await _click(_screen_of(ZONE))
		await _wait(func(): return _zone_at(ZONE), 8.0)
	await _select(["ward"])
	await _look(ZONE, 1500.0)
	var there := _zone_at(ZONE)
	var spot := ZONE + Vector3(60, 0, 40)  # inside the radius, not its centre
	before = sent.size()
	if gesture:
		await _press_zone_tile()
	await _click(_screen_of(spot))
	var gone := await _wait(func(): return state.havens.is_empty(), 8.0)
	await _sleep(0.5)
	_result("zone_remove", there, gone and widget.marks.drawn.is_empty(),
		"%s sent %s, zones of the game %s" % ["tile and click inside" if gesture else "click inside without the tile",
		JSON.stringify(_sent_since(before, "cmd")), state.havens])

# Retreat state of the selected units as the engine describes it (0 is off), -1 without the button.
func _retreat() -> int:
	return state.catalog.command("retreat").get("value", -1)

# A constructor with retreat on; the cancel tile of the options card switches it off.
func _cancel() -> void:
	var widget: Node = main.host.widget("retreat")
	await _select(["form_a"])
	controls.commands.set_state("retreat", 2)
	await _sleep(1.0)
	await _select([])  # a fresh selection: the value then comes from the engine, not from before
	await _select(["form_a"])
	var on := await _wait(func(): return _retreat() == 2, 10.0)
	await _click(widget.panel.chip.get_global_rect().get_center(), MOUSE_BUTTON_RIGHT)
	var before := sent.size()
	if gesture:
		await _tile(widget.panel.tiles, "cancel")
	await _sleep(1.0)
	await _select([])
	await _select(["form_a"])
	var off := await _wait(func(): return _retreat() == 0, 8.0)
	_result("retreat_cancel", on, off, "%s sent %s, retreat state of the unit now %d" % [
		"cancel tile" if gesture else "options card without the cancel tile",
		JSON.stringify(_sent_since(before, "cmd")), _retreat()])
	widget.panel.toggle_card()
	await _frames()

func _switch(key: String) -> void:
	var widget: Node = main.host.widget("behaviour")
	await _click(widget.panel.chip.get_global_rect().get_center())
	await _frames()
	await _tile(widget.panel.tiles, key)
	await _frames()
	await _click(widget.panel.chip.get_global_rect().get_center())

func _double_click() -> void:
	if gesture:
		await _switch("double_click_fight")
	await _select(["form_b"])
	await _look(FIGHT_GOAL, 1500.0)
	var before := sent.size()
	var at := _screen_of(FIGHT_GOAL)
	var start_ms := Time.get_ticks_msec()
	await _click(at, MOUSE_BUTTON_RIGHT)
	await _click(at, MOUSE_BUTTON_RIGHT)
	var gap := Time.get_ticks_msec() - start_ms
	var fight := _sent_since(before, "fight")
	var second := _sent_since(before, "move") if fight.is_empty() else fight
	var answered := await _answered(second)
	await _sleep(2.0)
	var held: Array = _queue("form_b").duplicate()
	var limit: int = state.double_click_ms
	_result("double_click_fight", answered and limit == DOUBLE_CLICK_MS and gap < limit, FIGHT_CMD in held,
		"two right clicks %d ms apart, double click time of the bridge %d ms, with the switch %s sent %s, queue %s" % [
		gap, limit, "on" if gesture else "off",
		JSON.stringify(sent.slice(before).map(func(m): return m.get("type"))), held])

# One constructor guards and gets a queued right click on the ground after a Shift press.
func _guard() -> void:
	if gesture:
		await _switch("shift_removes_guard")
	await _select(["drop_guard"])
	await _look(state.position_of(ids["ward"]), 900.0)
	await _click(_screen(ids["ward"]), MOUSE_BUTTON_RIGHT)
	var guarding := await _wait(func(): return GUARD_CMD in _queue("drop_guard"), 10.0)
	var goal := Vector3(3800, 0, 1100)
	await _select(["drop_guard"])
	await _look(goal, 900.0)
	var before := sent.size()
	await _shift(true)
	await _click(_screen_of(goal), MOUSE_BUTTON_RIGHT, {"shift": true})
	await _shift(false)
	var command := _sent_since(before, "move")
	var answered := await _answered(command)
	await _sleep(2.0)
	var after: Array = _queue("drop_guard").duplicate()
	var queued := after.any(func(c): return c in MOVE_CMDS)
	_result("guard_kept", guarding and answered and queued, GUARD_CMD in after,
		"queued right click with the switch %s sent %s, queue after %s" % ["off" if gesture else "on",
		JSON.stringify(command), after])

func _done() -> void:
	var wanted := "works" if gesture else "no effect"
	var good: bool = CHECKS.all(func(name): return results.get(name) == wanted)
	print("SUMMARY retreat wanted=%s results=%s rejected=%d" % [wanted, results, rejected.size()])
	get_tree().quit(0 if good and rejected.is_empty() else 1)
