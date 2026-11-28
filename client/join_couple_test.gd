extends "res://couple_test.gd"
# --join-couple-test=<flag file> --join-case=ok|nohelper|nobridge (tests/join_run.py, ZKG-156): the engine joins
# a local dedicated server with a start script with StartPosType=2. Commander and start position are chosen with
# mouse events through the bridge.
#   ok        match starts, own commander as chosen at the chosen spot, snapshots, move, end of the match.
#   nohelper  same, but the host forbids orders from widgets: the move must be rejected visibly.
#   nobridge  no bridge may connect: waits until the flag file exists, then expects the waiting display.
# Lines "KOPPLUNG PASS|FAIL" as in couple_test.gd; exit 1 on any FAIL.

const CHOICE := "dyntrainer_recon"
const OFFSET := Vector2(120, 90)  # from the recommended start position
const PLAY := 30.0  # seconds of running match before the end, for more checksum records in the demo

var case := "ok"

func _run() -> void:
	get_window().size = Vector2i(1280, 720)
	state.unit_added.connect(_note)
	state.unit_changed.connect(_note)
	state.frame_changed.connect(func(_f): frames_seen += 1)
	if case == "nobridge":
		await _no_bridge()
	else:
		await _join()
	if not state.units.is_empty():
		_done()
		return
	print("KOPPLUNG ERGEBNIS %s" % [tally])
	get_tree().quit(1 if tally["FAIL"] > 0 else 0)

func _no_bridge() -> void:
	var told := await _wait(func(): return FileAccess.file_exists(flag), 300.0)
	var hud: Node = main.hud
	_verdict("no_bridge_connection", told and not main.link.is_open() and state.map_name == "",
		"runner signal=%s open=%s map='%s'" % [told, main.link.is_open(), state.map_name])
	_verdict("no_bridge_reported", hud.waiting and hud.text.is_visible_in_tree() and hud.text.text == "Warte auf Bridge",
		"status text='%s'" % hud.text.text)

func _join() -> void:
	if not _verdict("connection", await _wait(func(): return main.link.is_open(), 240.0), "bridge at the client"):
		return
	if not _verdict("choice_open", await _wait(func(): return state.phase == "pregame" and state.start_box.open \
			and state.commanders.open and not state.catalog.units.is_empty(), 90.0),
			"phase=%s map=%s boxes=%d points=%d options=%d" % [state.phase, state.map_name, state.start_box.boxes.size(),
			state.start_box.points.size(), state.commanders.options.size()]):
		return
	if not await _choose_commander() or not await _choose_start():
		return
	var chosen: Vector2 = state.start_box.chosen
	if not _verdict("match_running", await _wait(func(): return state.phase == "running", 90.0), state.phase):
		return
	var commanders := func(): return _of(["own"]).filter(func(id): return state.units[id]["defid"].begins_with("dyn"))
	if not _verdict("commander", await _wait(func(): return state.frame > 60 and not commanders.call().is_empty(), 60.0),
			str(_of(["own"]).map(func(id): return state.units[id]["defid"]))):
		return
	com = commanders.call()[0]
	start = state.position_of(com)
	_verdict("commander_is_chosen", commanders.call().size() == 1 and state.units[com]["defid"] == CHOICE + "_base",
		str(state.units[com]["defid"]))
	_verdict("commander_at_chosen_spot", Vector2(start.x, start.z).distance_to(chosen) < 20.0,
		"chosen=%s commander=%s" % [chosen, start])
	var before_frames := frames_seen
	var first: int = state.frame
	await _sleep(5.0)
	var rate := (frames_seen - before_frames) / 5.0
	_verdict("snapshots", rate >= 3.0 and state.frame > first and state.snapshot_at > 0,
		"%.1f frame messages/s, %.1f game frames/s, interval %.3f s" % [rate, (state.frame - first) / 5.0,
		state.snapshot_interval])
	if case == "nohelper":
		await _rejected_move()
		return
	await _move()
	_verdict("no_rejection", rejected.is_empty(), str(rejected))
	await _sleep(PLAY)
	await _game_end()

func _choose_commander() -> bool:
	var card: Control = main.host.widget("commander_select").panel.card
	await _frames(10)
	var tiles: Array = card.tiles.filter(func(t): return t.id == CHOICE)
	if not _verdict("commander_tile", tiles.size() == 1 and tiles[0].is_visible_in_tree(),
			str(card.tiles.map(func(t): return t.id))):
		return false
	var before := sent.size()
	await _click(tiles[0].get_global_rect().get_center())
	var asked := sent.slice(before).any(func(m): return m.get("msg") == "commander" and m.get("commander") == CHOICE)
	var confirmed := await _wait(func(): return state.commanders.chosen == CHOICE, 15.0)
	return _verdict("commander_choice", asked and confirmed,
		"sent=%s confirmed by the game rules='%s'" % [asked, state.commanders.chosen])

func _choose_start() -> bool:
	if not _verdict("start_point_offered", not state.start_box.points.is_empty(), str(state.start_box.points)):
		return false
	var inside := func(p: Vector2): return state.start_box.boxes.any(
		func(box): return Geometry2D.is_point_in_polygon(p, box))
	var base: Vector2 = state.start_box.points[0]
	var spots: Array = [OFFSET, Vector2(-OFFSET.x, OFFSET.y), Vector2(OFFSET.x, -OFFSET.y), -OFFSET].map(
		func(d): return base + d).filter(inside)
	if not _verdict("start_spot_inside_box", not spots.is_empty(), "around %s" % base):
		return false
	var at: Vector2 = spots[0]
	await _look(Vector3(at.x, 0, at.y))
	var before := sent.size()
	await _click(_screen_of(Vector3(at.x, 0, at.y)))
	var asked := sent.slice(before).any(func(m): return m.get("msg") == "startpos")
	var confirmed := await _wait(func(): return state.start_box.chosen != null \
		and state.start_box.chosen.distance_to(at) < 20.0, 15.0)
	return _verdict("start_choice", asked and confirmed,
		"sent=%s asked=%s confirmed=%s" % [asked, at, state.start_box.chosen])

# NoHelperAIs=1: the same selection and right click as _move(); the order must be refused and shown.
func _rejected_move() -> void:
	if not _verdict("selection_click", await _select_click(com), str(state.selected)):
		return
	var side := 1.0 if start.x < state.map_size.x / 2 else -1.0
	var goal := start + Vector3(300 * side, 0, 0)
	await _look(goal, 900.0)
	var before := sent.size()
	var count := rejected.size()
	await _click(_screen_of(goal), MOUSE_BUTTON_RIGHT)
	var command := _sent_since(before, "move")
	var answered := await _wait(func(): return rejected.size() > count or accepted.has(command.get("id")), 15.0)
	await _frames(2)
	var toast: Label = main.hud.toast
	_verdict("move_rejected", not command.is_empty() and answered and rejected.slice(count) == ["order_rejected"] \
		and not accepted.has(command.get("id")), "sent=%s rejected=%s" % [not command.is_empty(), rejected])
	_verdict("rejection_visible", toast.is_visible_in_tree() and toast.modulate.a > 0.5 \
		and toast.text.ends_with("order_rejected"), "toast='%s' alpha=%.2f" % [toast.text, toast.modulate.a])
	var first: int = state.frame
	await _sleep(10.0)
	var moved := _dist(state.position_of(com), start)
	_verdict("commander_stays", state.frame > first + 60 and moved < 5.0,
		"frames %d -> %d, moved %.1f" % [first, state.frame, moved])
