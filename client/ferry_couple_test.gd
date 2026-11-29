extends "res://gestures_couple_test.gd"
# --ferry-couple-test=<flag file>: ferry routes and Newton firezones against the real bridge and Zero-K
# (tests/couple_run.py ferry, own scene spawned by zkg_behaviourprobe.lua) through the tiles of the widgets "ferry"
# and "firezone" and mouse events. --without-gesture is the counter run: the same clicks without the tiles (and
# without the right click which discards, and without the move order onto the start). Routes and zones are read
# from the bridge's game message, which reads them from the Zero-K widgets. One line
# "RESULT <name>: works|no effect|untestable - <detail>". Exit 0 if every result is "works"; in the counter run
# every result must be "no effect".

const CHECKS := ["route_place", "route_discard", "route_assign", "route_remove", "zone_set", "zone_clear"]
const UNITS := {"trans": ["gunshiptrans", Vector2(3000, 2200)], "newton": ["turretimpulse", Vector2(3400, 2700)]}
const START := Vector3(3600, 0, 1600)
const END := Vector3(4300, 0, 1800)
const SPARE := Vector3(2200, 0, 1500)
const ZONE_FROM := Vector3(3300, 0, 2880)
const ZONE_TO := Vector3(3520, 0, 3000)

func _find() -> bool:
	for key in UNITS:
		var spot := Vector3(UNITS[key][1].x, 0, UNITS[key][1].y)
		var near := _of(["own"], UNITS[key][0]).filter(func(id): return _dist(state.position_of(id), spot) < 150.0)
		if near.is_empty():
			return false
		ids[key] = near[0]
	return true

func _run() -> void:
	gesture = not "--without-gesture" in OS.get_cmdline_user_args()
	if not await _wait(func(): return main.link.is_open(), 240.0) \
			or not await _wait(func(): return state.phase == "running" and _find(), 200.0):
		print("BROKEN scene not there: %s" % ids)
		return _done()
	await _sleep(3.0)
	await _place_route()
	await _discard()
	await _assign()
	await _remove()
	await _zone()
	_done()

func _chip(widget: String, name: String) -> Control:
	return main.host.widget(widget).panel.tiles[name]

func _tap(widget: String, name: String) -> void:
	await _click(_chip(widget, name).get_global_rect().get_center())

func _route() -> Dictionary:
	for route in state.ferry.get("routes", []):
		if route["path"].size() >= 2 and route["path"][0].distance_to(Vector2(START.x, START.z)) < 20.0:
			return route
	return {}

# Places the route through the tile (premise of later steps, also in the counter run).
func _make_route() -> void:
	await _select(["trans"])
	await _look(START.lerp(END, 0.5), 2200.0)
	await _tap("ferry", "setferry")
	await _click(_screen_of(START))
	await _wait(func(): return state.ferry.has("pending") and controls.order == "setferry", 8.0)
	await _click(_screen_of(END))
	await _wait(func(): return not _route().is_empty(), 8.0)

func _place_route() -> void:
	await _select(["trans"])
	await _look(START.lerp(END, 0.5), 2200.0)
	var offered := await _wait(func(): return _chip("ferry", "setferry").visible, 10.0)
	var empty: bool = state.ferry.is_empty()
	var before := sent.size()
	if gesture:
		await _tap("ferry", "setferry")
	await _click(_screen_of(START))
	var pending := await _wait(func(): return state.ferry.has("pending") and controls.order == "setferry", 8.0)
	await _click(_screen_of(END))
	var made := await _wait(func(): return not _route().is_empty(), 8.0)
	await _sleep(0.5)
	var drawn: int = main.host.widget("ferry").marks.drawn.size()
	_result("route_place", offered and empty, pending and made and drawn == 2,
		"%s sent %s, ferry of the game %s, lines drawn %d" % ["tile and two clicks" if gesture else "two clicks only",
		JSON.stringify(sent.slice(before)), state.ferry, drawn])

func _discard() -> void:
	await _select(["trans"])
	await _look(SPARE, 1500.0)
	await _tap("ferry", "setferry")
	await _click(_screen_of(SPARE))
	var pending := await _wait(func(): return state.ferry.has("pending") and controls.order == "setferry", 8.0)
	var before := sent.size()
	if gesture:
		await _click(_screen_of(SPARE + Vector3(200, 0, 0)), MOUSE_BUTTON_RIGHT)
	var gone := await _wait(func(): return not state.ferry.has("pending"), 6.0)
	_result("route_discard", pending, gone, "%s sent %s, ferry of the game %s" % [
		"right click" if gesture else "no right click", JSON.stringify(sent.slice(before)), state.ferry])
	if state.ferry.has("pending"):  # leave nothing behind
		await _click(_screen_of(SPARE + Vector3(200, 0, 0)), MOUSE_BUTTON_RIGHT)
		await _wait(func(): return not state.ferry.has("pending"), 6.0)
	controls.cancel_mode()

func _assign() -> void:
	if _route().is_empty():
		await _make_route()
	await _select(["trans"])
	await _look(START, 1500.0)
	var premise: bool = not _route().is_empty() and _route()["transports"] == 0
	var before := sent.size()
	if gesture:
		await _click(_screen_of(START), MOUSE_BUTTON_RIGHT)
	var assigned := await _wait(func(): return _route().get("transports", 0) == 1, 8.0)
	_result("route_assign", premise, assigned, "%s sent %s, route %s" % [
		"move onto the start" if gesture else "no move order", JSON.stringify(sent.slice(before)), _route()])

func _remove() -> void:
	if _route().is_empty():
		await _make_route()
	await _select(["trans"])
	await _look(START, 1500.0)
	var there := not _route().is_empty()
	var before := sent.size()
	if gesture:
		await _tap("ferry", "setferry")
	await _click(_screen_of(START))
	var gone := await _wait(func(): return _route().is_empty(), 8.0)
	await _sleep(0.5)
	_result("route_remove", there, gone and main.host.widget("ferry").marks.drawn.is_empty(),
		"%s sent %s, ferry of the game %s" % ["tile and click on the start" if gesture else "click on the start",
		JSON.stringify(sent.slice(before)), state.ferry])

func _draw_zone() -> void:
	await _drag(_screen_of(ZONE_FROM), _screen_of(ZONE_TO))
	await _release(_screen_of(ZONE_TO))

func _zoned() -> bool:
	return state.firezones.get("zones", []).any(func(z): return ids["newton"] in z["newtons"])

func _zone() -> void:
	await _select(["newton"])
	await _look(ZONE_FROM, 1200.0)
	var offered := await _wait(func(): return _chip("firezone", "setfirezone").visible, 10.0)
	var empty := not _zoned()
	var before := sent.size()
	if gesture:
		await _tap("firezone", "setfirezone")
	await _draw_zone()
	var made := await _wait(_zoned, 8.0)
	await _sleep(0.5)
	var drawn: int = main.host.widget("firezone").marks.drawn.size()
	_result("zone_set", offered and empty, made and drawn == 2,
		"%s sent %s, firezones of the game %s, lines drawn %d" % ["tile and drag" if gesture else "drag only",
		JSON.stringify(sent.slice(before)), state.firezones, drawn])
	if not _zoned():  # premise of the removal: a zone, set through the tile
		await _select(["newton"])
		await _look(ZONE_FROM, 1200.0)
		await _tap("firezone", "setfirezone")
		await _draw_zone()
		await _wait(_zoned, 8.0)
	await _select(["newton"])
	var there := _zoned()
	before = sent.size()
	if gesture:
		await _tap("firezone", "cancelfirezone")
	var gone := await _wait(func(): return not _zoned(), 8.0)
	_result("zone_clear", there, gone, "%s sent %s, firezones of the game %s" % [
		"remove tile" if gesture else "without the remove tile", JSON.stringify(sent.slice(before)),
		state.firezones])

func _done() -> void:
	var wanted := "works" if gesture else "no effect"
	var good: bool = CHECKS.all(func(name): return results.get(name) == wanted)
	print("SUMMARY ferry wanted=%s results=%s rejected=%d" % [wanted, results, rejected.size()])
	get_tree().quit(0 if good and rejected.is_empty() else 1)
