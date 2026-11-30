extends SceneTree
# Info widgets with the real host, state, view and input, without a bridge (tests/test_info_widgets.py):
# godot --headless --path client --script res://host_test/info_run.gd -- --part=modoptions|input|typing|points

const Host := preload("res://widgets/host/host.gd")
const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const Controls := preload("res://input/controls.gd")
const Commands := preload("res://state/commands.gd")
const Marks := preload("res://widgets/shared/map_marks.gd")

var world: WorldState
var view: WorldView
var controls: Controls
var host: Host
var checks := 0
var failed := false

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	print("INFO %s: %s" % ["ok" if ok else "FAIL", text])
	failed = failed or not ok

func _frames() -> void:
	for i in 3:
		await process_frame

func _setup() -> void:
	world = WorldState.new()
	view = WorldView.new()
	controls = Controls.new()
	var commands := Commands.new(world)
	commands.send = func(_msg): return true
	host = Host.new()
	host.settings.path = "user://info_widgets.cfg"
	var hud := CanvasLayer.new()
	controls.keys = host.keys
	for node in [view, controls, host, hud]:
		root.add_child(node)
	view.setup(world)
	controls.setup(world, view, commands)
	host.setup({"state": world, "controls": controls, "commands": commands, "hud": hud, "view": view, "pictures": null})
	host.load_all()
	for node in [hud, controls, view]:
		host.tree_exited.connect(node.queue_free)

func _hello(extra := {}) -> void:
	world.handle({"protocol_version": 8, "msg": "hello", "map": "Test Map", "map_size": [4096, 4096], "my_team": 0,
		"my_ally_team": 0, "spectator": false, "teams": []}.merged(extra))

func _game(phase: String) -> void:
	world.handle({"protocol_version": 8, "msg": "game", "frame": 1, "phase": phase, "paused": false, "speed": 1.0})

func _run() -> void:
	root.size = Vector2i(1280, 720)
	var part := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--part="):
			part = argument.trim_prefix("--part=")
	_setup()
	await _frames()
	for id in ["modoptions_info", "input_display", "point_tracker", "minimap"]:
		_check(host.widget(id) != null, "widget %s loaded: %s" % [id, host.errors])
	if not failed:
		match part:
			"modoptions": await _modoptions()
			"input": await _input_display()
			"typing": await _typing()
			"points": await _points()
			_: _check(false, "unknown part")
	host.free()
	await _frames()
	if part == "points":
		_check(Marks.all().is_empty(), "no mark left after the widget stopped")
	if not failed:
		print("INFO PART OK %s: %d checks" % [part, checks])
	quit(1 if failed else 0)

func _labels(node: Node) -> Array:
	return node.find_children("*", "Label", true, false)

func _modoptions() -> void:
	var widget: Node = host.widget("modoptions_info")
	_hello()
	_game("pregame")
	_check(widget.options == null, "no window without changed options")
	var data := {"changed": [{"name": "Flag", "value": "1", "desc": "what it does"},
		{"name": "Number", "value": "2", "desc": ""}], "notes": "one\\ntwo"}
	_hello({"modoptions": data})
	_game("pregame")
	await _frames()
	_check(widget.options != null and widget.options.visible and widget.notes.visible, "both windows before the match")
	_check(widget.options.position == Vector2(50, 240) and widget.options.size == Vector2(220, 180),
		"place of the options: %s %s" % [widget.options.position, widget.options.size])
	_check(widget.notes.position == Vector2(50, 42), "notes above: %s" % widget.notes.position)
	var texts := _labels(widget.options).map(func(l): return l.text)
	_check("Active modoptions:" in texts and "    value: 1" in texts, "texts: %s" % [texts])
	_check(_labels(widget.notes).any(func(l): return l.text == "one\ntwo"), "line break in the notes")
	var rows: Array = widget.rows.get_children()
	_check(rows.size() == 4 and rows[0].text == "Flag" and rows[2].text == "Number", "one row per option")
	_check(not rows[1].visible and rows[1].tooltip_text == "what it does", "collapsed by default")
	rows[0].button_pressed = true
	_check(rows[1].visible and not rows[3].visible, "a click opens one row")
	var close: Button = widget.options.find_children("*", "Button", true, false)[0]
	_check(close.text == "x" and close.tooltip_text == "Close window", "close button")
	close.pressed.emit()
	_check(not widget.options.visible and widget.notes.visible, "each window closes alone")
	_game("pregame")
	_check(not widget.options.visible, "stays closed")
	_game("running")
	_check(not widget.notes.visible, "gone with the start of the match")
	_hello({"modoptions": {"changed": data["changed"]}})
	_game("pregame")
	_check(widget.options.visible and widget.notes == null, "a new greeting shows it again, without notes")
	_game("running")
	_check(not widget.options.visible, "not during the match")
	_hello({"modoptions": {"changed": [{"name": 5}]}})
	_game("pregame")
	_check(widget.options == null, "broken data shows nothing")

func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	root.push_input(event)

func _button(index: MouseButton, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = index
	event.pressed = down
	event.position = Vector2(700, 300)
	root.push_input(event)

func _input_display() -> void:
	var widget: Node = host.widget("input_display")
	widget.set_process(false)
	_hello()
	_game("running")
	_key(KEY_A, true)
	_button(MOUSE_BUTTON_LEFT, true)
	_check(not widget.keys_panel.visible and not widget.mouse_panel.visible and widget.text == "", "off by default")
	_key(KEY_A, false)
	_button(MOUSE_BUTTON_LEFT, false)
	_check(host.settings.value("input_display", "keyReleaseTimeout") == 0.6
		and host.settings.value("input_display", "mouseReleaseTimeout") == 0.3, "default timeouts")
	_check(host.settings.set_value("input_display", "enable", true) == "", "switched on")
	await _frames()
	_check(widget.keys_panel.visible and widget.mouse_panel.visible, "visible when on")
	_check(widget.keys_panel.position == Vector2(0, 656) and widget.mouse_panel.position == Vector2(60, 592),
		"places at 720: %s %s" % [widget.keys_panel.position, widget.mouse_panel.position])
	_key(KEY_CTRL, true)
	_check(widget.text == "Ctrl", "modifier alone: " + widget.text)
	_key(KEY_SHIFT, true)
	_check(widget.text == "Ctrl + Shift", "two modifiers: " + widget.text)
	_key(KEY_SPACE, true)
	_check(widget.text == "Space + Ctrl + Shift", "order: " + widget.text)
	_key(KEY_SPACE, false)
	_key(KEY_A, true)
	_check(widget.text == "Ctrl + Shift + A", "with a key: " + widget.text)
	_key(KEY_B, true)
	_check(widget.text == "Ctrl + Shift + A", "the first key stays: " + widget.text)
	_key(KEY_A, false)
	widget.step(0.59)
	_check(widget.text == "Ctrl + Shift + A", "held until the timeout")
	widget.step(0.02)
	_check(widget.text == "Ctrl + Shift", "then the modifiers: " + widget.text)
	_key(KEY_SHIFT, false)
	_key(KEY_CTRL, false)
	widget.step(0.61)
	_check(widget.text == "", "empty in the end: " + widget.text)
	_key(KEY_F5, true)
	_check(widget.text == "", "function keys have no character")
	_key(KEY_F5, false)
	_key(KEY_ESCAPE, true)
	_check(widget.text == "" and widget.pressed, "Escape is a key without a visible character")
	_key(KEY_ESCAPE, false)
	_key(KEY_ALT, true)
	_key(KEY_7, true)
	_check(widget.text == "Alt + 7", "digit: " + widget.text)
	host.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	widget.step(0.61)
	_check(widget.text == "" and widget.held.is_empty(), "focus lost: " + widget.text)
	for entry in [[MOUSE_BUTTON_LEFT, 1], [MOUSE_BUTTON_MIDDLE, 2], [MOUSE_BUTTON_RIGHT, 3]]:
		_button(entry[0], true)
		_check(widget.button == entry[1], "button %d shown" % entry[1])
		widget.step(1.0)
		_check(widget.button == entry[1], "stays while held")
		_button(entry[0], false)
		widget.step(0.0)
		widget.step(0.2)
		_check(widget.button == entry[1], "held until the timeout")
		widget.step(0.11)
		_check(widget.button == 0, "then neutral")
	await _frames()
	_check(host.settings.set_value("input_display", "enable", false) == "", "switched off")
	_check(not widget.keys_panel.visible and not widget.mouse_panel.visible, "hidden again")

# One press and release with the character, as typing produces it.
func _type(text: String) -> void:
	for i in text.length():
		var c := text.unicode_at(i)
		for down in [true, false]:
			var event := InputEventKey.new()
			event.keycode = String.chr(c).to_upper().unicode_at(0) as Key
			event.physical_keycode = event.keycode
			event.unicode = c if down else 0
			event.pressed = down
			root.push_input(event)
		await process_frame

# Only a widget with the right "eingabe" gets input, and nothing while a text field has the focus.
func _typing() -> void:
	var widget: Node = host.widget("input_display")
	widget.set_process(false)
	_hello()
	_game("running")
	_check(host.settings.set_value("input_display", "enable", true) == "", "switched on")
	var got := {}  # widget id -> what its api reported
	for id in host.running:
		got[id] = []
		host.running[id]["api"].input_seen.connect(func(input): got[id].append(input))
	await _type("q")
	_button(MOUSE_BUTTON_LEFT, true)
	_button(MOUSE_BUTTON_LEFT, false)
	_check(got["input_display"].size() == 4, "with the right: %s" % [got["input_display"]])
	var others: Array = got.keys().filter(func(id): return id != "input_display" and not got[id].is_empty())
	_check(got.size() > 3 and others.is_empty(), "nothing without the right: %s" % [others])

	# The real chat: Enter opens it while Ctrl is still held.
	_key(KEY_CTRL, true)
	_button(MOUSE_BUTTON_RIGHT, true)
	_check(widget.text == "Ctrl" and widget.button == 3, "shown before typing: " + widget.text)
	var chat: Node = host.widget("chat")
	got["input_display"].clear()
	_key(KEY_ENTER, true)
	await _frames()
	_check(chat.panel.is_open() and root.gui_get_focus_owner() == chat.panel.input, "the chat is open")
	_check(got["input_display"].size() == 2 and got["input_display"][-1] == {"kind": "reset"},
		"the opening Enter, then reset: %s" % [got["input_display"]])
	_check(widget.text == "" and widget.button == 0 and widget.held.is_empty() and widget.buttons.is_empty()
		and not widget.pressed and widget.key_wait.is_empty() and widget.mouse_wait.is_empty(),
		"cleared at once: '%s' %d %s" % [widget.text, widget.button, widget.held])
	got["input_display"].clear()
	_key(KEY_ENTER, false)
	_key(KEY_CTRL, false)
	await _type("secret")
	_check(chat.panel.input.text == "secret", "typed into the chat: " + chat.panel.input.text)
	# A click beside the field: still typing when it arrives, the chat closes with it.
	_button(MOUSE_BUTTON_MIDDLE, true)
	widget.step(0.1)
	_check(got["input_display"].is_empty() and widget.text == "" and widget.button == 0,
		"nothing while typing: %s '%s'" % [got["input_display"], widget.text])

	await _frames()
	_button(MOUSE_BUTTON_MIDDLE, false)
	_check(got["input_display"].is_empty(), "no release of a click while typing: %s" % [got["input_display"]])

	# A key still held when the field closes: neither its repeat nor its release gets out.
	_key(KEY_ENTER, true)
	_key(KEY_ENTER, false)
	await _frames()
	_check(chat.panel.is_open(), "the chat is open again")
	got["input_display"].clear()
	_key(KEY_X, true)
	chat.panel.close()
	await _frames()
	var repeat := InputEventKey.new()
	repeat.keycode = KEY_X
	repeat.physical_keycode = KEY_X
	repeat.pressed = true
	repeat.echo = true
	root.push_input(repeat)
	_key(KEY_X, false)
	widget.step(0.1)
	_check(got["input_display"].is_empty() and widget.text == "", "nothing afterwards: %s" % [got["input_display"]])
	await _type("a")
	_check(got["input_display"].size() == 2 and widget.text == "A",
		"input again after the field: %s" % [got["input_display"]])

	# Any other text field.
	for field in [LineEdit.new(), TextEdit.new()]:
		root.add_child(field)
		_key(KEY_SHIFT, true)
		field.grab_focus()
		_check(widget.text == "" and widget.held.is_empty(), "%s: cleared: '%s'" % [field.get_class(), widget.text])
		got["input_display"].clear()
		_key(KEY_SHIFT, false)
		await _type("pw")
		_check(got["input_display"].is_empty() and widget.text == "",
			"%s: nothing while typing: %s" % [field.get_class(), got["input_display"]])
		field.free()
		await _frames()

func _marks_of(points: Array) -> void:
	world.handle({"protocol_version": 8, "msg": "events", "frame": 2, "events": [], "dropped": 0, "points": points})

func _points() -> void:
	var widget: Node = host.widget("point_tracker")
	var minimap: Node = host.widget("minimap")
	widget.set_process(false)
	_hello()
	_game("running")
	_marks_of([{"pos": [1000, 0, 1200], "color": [1, 0, 0], "label": "here"}, {"pos": [5, 0], "color": [1, 0, 0]},
		{"pos": [1, 0, 1], "color": "red"}])
	_check(widget.points.size() == 1, "one valid point: %s" % [widget.points])
	_check(Marks.all() == [{"at": Vector2(1000, 1200), "color": Color(1, 0, 0, 1)}], "minimap mark: %s" % [Marks.all()])
	await _frames()
	_check(minimap.marked == Marks.revision, "the minimap draws it")
	_check(minimap.mark_boxes == [Rect2(minimap.to_map(Vector2(1000, 1200)) - Vector2(8, 8), Vector2(16, 16))],
		"box drawn on the minimap: %s" % [minimap.mark_boxes])
	_check(not host.found["point_tracker"]["manifest"]["rechte"].has("absichten"), "no commands")
	var seen: Dictionary = host.running["point_tracker"]["api"].map.project(Vector3(1000, 0, 1200))
	_check(seen.has("at") and seen.has("behind"), "projection: %s" % [seen])
	widget.step(7.5)
	_check(is_equal_approx(Marks.all()[0]["color"].a, 0.5), "half faded after 7.5 s")
	widget.step(7.4)
	_check(widget.points.size() == 1, "still there before 15 s")
	widget.step(0.2)
	_check(widget.points.is_empty() and Marks.all().is_empty(), "gone after 15 s")
	var many := []
	for i in 50:
		many.append({"pos": [i, 0, i], "color": [0, 1, 0]})
	_marks_of(many)
	_marks_of(many)
	_check(widget.points.size() == 50, "at most 50: %d" % widget.points.size())
	_hello()
	_check(widget.points.is_empty(), "a new greeting clears")
	var size := Vector2(1280, 720)
	var mark: Dictionary = widget.placement(Vector2(100, 100), false, size)
	_check(mark["screen"] and mark["at"] == Vector2(100, 100), "on screen")
	mark = widget.placement(Vector2(1920, 360), false, size)
	_check(mark["side"] == "right" and mark["arrow"][0] == Vector2(1280, 360) and mark["text"] == Vector2(1264, 360)
		and mark["arrow"][1].x == 1264 and absf(mark["arrow"][1].y - 360) == 16, "right edge: %s" % [mark])
	mark = widget.placement(Vector2(-640, 720), false, size)
	_check(mark["side"] == "left" and mark["arrow"][0] == Vector2(0, 540), "left edge: %s" % [mark])
	mark = widget.placement(Vector2(640, -1000), false, size)
	_check(mark["side"] == "top" and mark["arrow"][0] == Vector2(640, 0) and mark["text"] == Vector2(640, 24),
		"top edge: %s" % [mark])
	mark = widget.placement(Vector2(640, 1440), false, size)
	_check(mark["side"] == "bottom" and mark["arrow"][0] == Vector2(640, 720) and mark["text"] == Vector2(640, 696),
		"bottom edge: %s" % [mark])
	mark = widget.placement(Vector2(740, 360), true, size)
	_check(mark["side"] == "left", "behind the camera: opposite side: %s" % [mark])
	_marks_of([{"pos": [4000, 0, 4000], "color": [0, 0, 1], "label": "far"}])
	await _frames()
	_check(widget.points.size() == 1, "drawn without error")
