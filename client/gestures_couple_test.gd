extends "res://couple_test.gd"
# --gestures-couple-test=<flag file>: two gestures against the real bridge and Zero-K (tests/couple_run.py
# gestures, scene gestures of behaviour_check.py spawned by zkg_behaviourprobe.lua) through mouse and keyboard
# events: a group moved by right click with Ctrl keeps its formation (ZK "Raw Move Issue"), and a Shift queued
# right click drops guard and patrol of a constructor (ZK "Guard Remove"). A dragged patrol path keeps all its
# waypoints although Shift is pressed in the middle of the drag. --without-gesture is the counter run: the same
# steps without the Ctrl modifier and without any Shift key press. Engine state comes from the probe's ZKGB lines
# in the infolog next to the flag file. One line "RESULT <name>: works|no effect|untestable - <detail>".
# Exit 0 if every result is "works"; in the counter run every gesture result must be "no effect", while the
# patrol path works in both runs.

const MOVE_CMDS := [10, 31109]
const GUARD_CMD := 25
const PATROL_CMD := 15
const NAMES := ["ctrl_move", "guard_remove", "patrol_remove"]
const MARKS := {"form_a": Vector2(4300, 2300), "form_b": Vector2(4500, 2500), "ward": Vector2(2400, 1950),
	"drop_guard": Vector2(3300, 1300), "drop_patrol": Vector2(3300, 1650), "path_con": Vector2(1500, 3000)}
const PATH := [Vector3(1800, 0, 3000), Vector3(2400, 0, 3000), Vector3(3000, 0, 3000)]
const GOAL := Vector3(4600, 0, 2900)

var gesture := true
var queues := {}  # unit id -> command ids of its queue, last "ZKGB q" line
var results := {}
var ids := {}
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
		var at := line.find("ZKGB q ")
		if at < 0:
			continue
		var words := line.substr(at + 7).split(" ", false)
		if words.size() < 2:
			continue
		var list := []
		for part in words[words.size() - 1].trim_prefix("q=").split(";", false):
			list.append(int(part.get_slice(":", 0)))
		queues[int(words[1].trim_prefix("id="))] = list

func _process(_delta: float) -> void:
	if flag != "":
		_poll()

func _queue(key: String) -> Array:
	return queues.get(ids[key], [])

func _result(name: String, premise: bool, ok: bool, detail: String) -> void:
	results[name] = "untestable" if not premise else "works" if ok else "no effect"
	print("RESULT %s: %s - %s" % [name, results[name], detail])

func _shift(down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_SHIFT
	event.physical_keycode = KEY_SHIFT
	event.pressed = down
	event.shift_pressed = down
	get_viewport().push_input(event, true)
	await _frames()

func _select(keys: Array) -> void:
	controls.cancel_mode()
	state.select(keys.map(func(k): return ids[k]))
	await _sleep(1.0)  # the bridge answers with the command catalog

func _find() -> bool:
	for key in MARKS:
		var spot := Vector3(MARKS[key].x, 0, MARKS[key].y)
		var near := _of(["own"], "cloakcon").filter(func(id): return _dist(state.position_of(id), spot) < 80.0)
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
	await _formation()
	await _shift_queue()
	await _patrol_path()
	_done()

# Two constructors 283 elmos apart, right click on the ground.
func _formation() -> void:
	var keys := ["form_a", "form_b"]
	await _select(keys)
	await _look(GOAL, 1500.0)
	var before := sent.size()
	await _click(_screen_of(GOAL), MOUSE_BUTTON_RIGHT, {"ctrl": gesture})
	# A movement click is followed by "Wanted Speed" (cmd 38825); judged is the movement message.
	var moves := sent.slice(before).filter(func(m): return m.get("cmd") == 31109 if gesture else m.get("type") == "move")
	var command: Dictionary = moves[0] if not moves.is_empty() else {}
	var answered := await _answered(command)
	var spot := func(key): return state.position_of(ids[key])
	var arrived := await _wait(func(): return keys.all(func(k): return _dist(spot.call(k), GOAL) < 260.0 \
		and _queue(k).is_empty()), 60.0)
	await _sleep(1.0)
	var gap := _dist(spot.call("form_a"), spot.call("form_b"))
	# The middle of the pair (4400, 2400): the offsets to it are kept at the goal.
	var kept: bool = _dist(spot.call("form_a"), GOAL + Vector3(-100, 0, -100)) < 90.0 \
		and _dist(spot.call("form_b"), GOAL + Vector3(100, 0, 100)) < 90.0
	_result("ctrl_move", answered and arrived, kept and gap > 200.0,
		"right click %s sent %s, units end %.0f apart at %s and %s" % ["with Ctrl" if gesture else "without Ctrl",
		JSON.stringify(command), gap, spot.call("form_a"), spot.call("form_b")])

# One constructor guards, one patrols (both through the client), then each gets a queued right click on the ground.
func _shift_queue() -> void:
	await _select(["drop_guard"])
	await _look(state.position_of(ids["ward"]), 900.0)
	await _click(_screen(ids["ward"]), MOUSE_BUTTON_RIGHT)
	var guarding := await _wait(func(): return GUARD_CMD in _queue("drop_guard"), 10.0)
	await _select(["drop_patrol"])
	var far := Vector3(3900, 0, 1650)
	await _look(far, 900.0)
	await _key(KEY_P)
	await _click(_screen_of(far))
	var patrolling := await _wait(func(): return PATROL_CMD in _queue("drop_patrol"), 10.0)
	for entry in [["guard_remove", "drop_guard", GUARD_CMD, guarding, Vector3(3800, 0, 1100)],
			["patrol_remove", "drop_patrol", PATROL_CMD, patrolling, Vector3(3500, 0, 2000)]]:
		var key: String = entry[1]
		await _select([key])
		await _look(entry[4], 900.0)
		var held: Array = _queue(key).duplicate()
		var before := sent.size()
		if gesture:
			await _shift(true)
		await _click(_screen_of(entry[4]), MOUSE_BUTTON_RIGHT, {"shift": true})
		if gesture:
			await _shift(false)
		var command := _sent_since(before, "move")
		var answered := await _answered(command)
		await _sleep(2.0)
		var after: Array = _queue(key).duplicate()
		var queued := after.any(func(c): return c in MOVE_CMDS)
		_result(entry[0], entry[3] and entry[2] in held and answered and command.get("queue") == true and queued,
			not entry[2] in after, "queued right click %s sent %s, queue before %s, after %s" \
			% ["after a Shift press" if gesture else "without a Shift press", JSON.stringify(command), held, after])

# One constructor gets a patrol path by dragging; in the gesture run Shift goes down and up half way. Zero-K gives
# the further waypoints past CommandNotify, so "Guard Remove" must leave the earlier ones in the queue.
func _patrol_path() -> void:
	await _select(["path_con"])
	await _look(PATH[1], 2200.0)
	await _key(KEY_P)
	var before := sent.size()
	var at := _screen_of(PATH[0])
	_motion(at)
	_button(at, MOUSE_BUTTON_LEFT, true)
	for leg in 2:
		if leg == 1 and gesture:
			await _shift(true)
			await _shift(false)
		for k in range(1, 9):
			at = _screen_of(PATH[leg].lerp(PATH[leg + 1], k / 8.0))
			_motion(at, MOUSE_BUTTON_MASK_LEFT)
			await _sleep(0.1)
	_button(at, MOUSE_BUTTON_LEFT, false)
	await _frames()
	var path := sent.slice(before).filter(func(m): return m.get("type") == "patrol")
	var answered := not path.is_empty()
	for command in path:
		answered = await _answered(command) and answered
	await _sleep(2.0)
	var held := _queue("path_con").count(PATROL_CMD)
	_result("patrol_path", answered and path.size() >= 8, held >= path.size(),
		"patrol path %s sent %d waypoints, %d patrol commands in the queue" % [
		"with a Shift press half way" if gesture else "without a Shift press", path.size(), held])

func _done() -> void:
	var wanted := "works" if gesture else "no effect"
	var good: bool = NAMES.all(func(name): return results.get(name) == wanted) and results.get("patrol_path") == "works"
	print("SUMMARY gestures wanted=%s results=%s rejected=%d" % [wanted, results, rejected.size()])
	get_tree().quit(0 if good and rejected.is_empty() else 1)
