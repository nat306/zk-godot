extends SceneTree
# Chat widget with the real host, state and input, without a bridge (tests/test_chat.py):
# godot --headless --path client --script res://host_test/chat_run.gd

const Host := preload("res://widgets/host/host.gd")
const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const Controls := preload("res://input/controls.gd")
const Commands := preload("res://state/commands.gd")

var world: WorldState
var controls: Controls
var host: Host
var panel: Control
var sent := []
var online := true
var checks := 0
var failed := false
var finished := false

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	print("CHAT %s: %s" % ["ok" if ok else "FAIL", text])
	failed = failed or not ok

func _frames() -> void:
	for i in 3:
		await process_frame

func _setup() -> void:
	world = WorldState.new()
	var view := WorldView.new()
	controls = Controls.new()
	var commands := Commands.new(world)
	commands.send = func(msg):
		if online:
			sent.append(msg)
		return online
	host = Host.new()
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

func _event(code: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	return event

func _press(code: Key, mods := {}, unicode := 0) -> void:
	for down in [true, false]:
		var event := _event(code)
		event.unicode = unicode if down else 0
		event.pressed = down
		event.alt_pressed = mods.get("alt", false)
		event.ctrl_pressed = mods.get("ctrl", false)
		event.shift_pressed = mods.get("shift", false)
		root.push_input(event)
	await _frames()

func _type(text: String) -> void:
	for i in text.length():
		var c := text.unicode_at(i)
		var code: Key = (String.chr(c).to_upper().unicode_at(0) if c < 128 else KEY_UNKNOWN) as Key
		await _press(code, {}, c)

func _game(phase: String) -> void:
	world.handle({"protocol_version": 8, "msg": "game", "frame": 1, "phase": phase, "paused": false, "speed": 1.0})

func _hello(allies: int, spectator := false) -> void:
	var teams := [{"id": 0, "ally_team": 0, "color": [1, 0, 0], "name": "me", "ai": false},
		{"id": 1, "ally_team": 1, "color": [0, 1, 0], "name": "foe", "ai": false}]
	for i in allies:
		teams.append({"id": 2 + i, "ally_team": 0, "color": [0, 0, 1], "name": "friend", "ai": false})
	world.handle({"protocol_version": 8, "msg": "hello", "map": "Test Map", "map_size": [4096, 4096], "my_team": 0,
		"my_ally_team": 0, "spectator": spectator, "teams": teams})

func _line(kind: String, text: String, extra := {}) -> void:
	world.handle({"protocol_version": 8, "msg": "chat", "frame": 1, "kind": kind, "text": text}.merged(extra))

func _texts() -> Array:
	return panel.lines.get_children().map(func(label): return label.text)

func _last() -> Dictionary:
	return {} if sent.is_empty() else sent[-1]

func _run() -> void:
	root.size = Vector2i(1280, 720)
	_setup()
	await _frames()
	_check(host.errors.is_empty() and host.widget("chat") != null, "widget loaded: %s" % [host.errors])
	if failed:
		quit(1)
		return
	panel = host.widget("chat").panel
	await _input_line()
	await _channels()
	await _lines()
	await _clicks()
	host.free()
	await _frames()
	_check(finished, "all parts ran")
	if not failed:
		print("CHAT OK: %d checks" % checks)
	quit(1 if failed else 0)

func _input_line() -> void:
	_check(world.chat_message("all", "x").is_empty(), "no message without a connection")
	_hello(0)
	_game("running")
	await _frames()
	_check(not panel.is_open(), "closed at the start")
	await _press(KEY_ENTER)
	_check(panel.is_open() and root.gui_get_focus_owner() == panel.input and controls.context() == "fokus",
		"Enter opens the input and takes the focus")
	_check(sent.is_empty(), "the opening Enter sends nothing: %s" % [sent])
	await _type("stop it")
	_check(panel.input.text == "stop it" and sent.is_empty(), "typed keys go into the input only: %s %s"
		% [panel.input.text, sent])
	await _press(KEY_ENTER)
	_check(sent.size() == 1 and _last() == {"protocol_version": 8, "msg": "say", "channel": "all", "text": "stop it"},
		"Enter sends to all without allies: %s" % [sent])
	_check(not panel.is_open() and controls.context() == "global", "sending closes the input")
	await _press(KEY_ENTER)
	await _type("secret")
	await _press(KEY_ESCAPE)
	_check(not panel.is_open() and sent.size() == 1 and panel.input.text == "" and controls.context() == "global",
		"Escape closes and sends nothing")
	await _press(KEY_ENTER)
	await _press(KEY_ENTER)
	_check(not panel.is_open() and sent.size() == 1, "an empty line closes the input")
	await _press(KEY_KP_ENTER)
	_check(panel.is_open(), "keypad Enter opens")
	await _type("kept")
	online = false
	await _press(KEY_ENTER)
	_check(panel.is_open() and panel.input.text == "kept", "a line that cannot be sent stays")
	await _type("x")
	_check(panel.input.is_editing() and panel.input.text == "keptx", "and takes keys without another Enter")
	online = true
	panel.input.release_focus()
	await _frames()
	_check(not panel.is_open() and sent.size() == 1, "losing the focus closes the input")
	await _press(KEY_ENTER)
	_check(panel.input.max_length == 127, "input limited to 127 characters")
	var other := LineEdit.new()
	panel.close()
	root.add_child(other)
	other.grab_focus()
	await _press(KEY_ENTER, {"alt": true})
	_check(not panel.is_open() and host.keys.resolve(_event(KEY_ESCAPE)) == "",
		"another text field: the chat takes no key")
	other.free()
	await _press(KEY_ENTER)
	world.clear()
	await _frames()
	_check(not panel.is_open(), "disconnect closes the input")
	_check(world.chat_message("all", "x").is_empty(), "no message after the disconnect")

func _channels() -> void:
	_hello(1)
	_game("running")
	sent.clear()
	var cases := [[{}, "allies", "plain Enter with allies"], [{"alt": true}, "allies", "Alt+Enter"],
		[{"ctrl": true}, "all", "Ctrl+Enter"], [{"shift": true}, "all", "Shift+Enter"]]
	for case in cases:
		await _press(KEY_ENTER, case[0])
		_check(panel.is_open() and panel.channel == case[1] and sent.is_empty() == (case == cases[0]),
			"%s opens for %s: %s" % [case[2], case[1], panel.channel])
		await _type("hi")
		await _press(KEY_ENTER)
		_check(_last().get("channel") == case[1] and _last().get("text") == "hi", "%s sends: %s" % [case[2], _last()])
	var before := sent.size()
	await _press(KEY_ENTER)
	await _type("go")
	await _press(KEY_ENTER, {"ctrl": true})
	_check(panel.is_open() and panel.channel == "all" and panel.input.text == "go" and sent.size() == before,
		"Ctrl+Enter in the input switches to all: %s %s" % [panel.channel, sent.slice(before)])
	await _press(KEY_ENTER, {"alt": true})
	_check(panel.channel == "allies" and panel.tag.text == "Allies" and sent.size() == before,
		"Alt+Enter in the input switches to the allies")
	await _press(KEY_ENTER)
	_check(sent.size() == before + 1 and _last().get("channel") == "allies", "then Enter sends there")
	_hello(0, true)
	await _press(KEY_ENTER)
	_check(panel.channel == "allies", "spectators write to the spectators by default")
	panel.close()
	_check(world.chat_message("all", " a\nb\u202ec\u0007 ").get("text") == "a b c", "one line without controls")
	_check(world.chat_message("all", " \n\t ").is_empty() and world.chat_message("team", "x").is_empty(),
		"nothing to say or unknown channel: no message")
	_check(world.chat_message("all", "x".repeat(600)).get("text").length() == 127, "long text cut")
	_check(world.chat_message("all", "\u00e4".repeat(100)).get("text") == "\u00e4".repeat(63), "cut to 127 bytes")

func _lines() -> void:
	world.clear()
	_hello(1)
	_game("running")
	await _frames()
	_check(_texts().is_empty(), "a new connection starts empty")
	_line("all", "[color=red]x[/color] [url]y[/url]", {"name": "[b]eve", "spectator": false})
	_line("spectators", "hm", {"name": "obs", "spectator": true})
	_line("game", "Alice paused the game")
	_check(_texts() == ["<[b]eve> [color=red]x[/color] [url]y[/url]", "[obs] hm", "Alice paused the game"],
		"foreign text is shown literally: %s" % [_texts()])
	_check(panel.lines.get_children().all(func(l): return l is Label), "plain labels, no markup")
	_line("all", "one\ntwo\u001b\u2066", {"name": "a\rb", "spectator": false})
	_check(_texts()[-1] == "<a b> one two  ", "control characters replaced: %s" % [_texts()[-1].c_escape()])
	var count := _texts().size()
	_line("shout", "x")
	_line("all", "   ")
	_line("all", "", {"name": "x"})
	world.handle({"protocol_version": 8, "msg": "chat", "kind": "all", "text": 5})
	world.handle({"protocol_version": 6, "msg": "chat", "kind": "all", "text": "old"})
	_check(world.chat.size() == count and _texts().size() == count, "invalid lines dropped: %s" % [_texts()])
	_line("console", "engine noise")
	_check(not "engine noise" in _texts(), "console lines hidden by default")
	host.settings.set_value("chat", "console", true)
	await _frames()
	_check("engine noise" in _texts(), "setting console shows them")
	for i in 70:
		_line("allies", "n%d" % i)
	_check(world.chat.size() == 60 and _texts().size() == 8 and _texts()[-1] == "n69",
		"history 60, shown 8: %d %d" % [world.chat.size(), _texts().size()])
	panel.refresh(Time.get_ticks_msec() + 31000)
	_check(_texts().is_empty(), "lines fade out")
	await _press(KEY_ENTER)
	panel.refresh(Time.get_ticks_msec() + 31000)
	_check(_texts().size() == 8, "the open input shows them again")
	_line("all", "W".repeat(256), {"name": "long", "spectator": false})
	await _frames()
	var box: Rect2 = panel.get_global_rect()
	var menu_top: float = 720 - host.widget("build_menu").panel.size.y - 8
	_check(box.position.x >= 0 and box.position.y >= 0 and box.end.x <= 400 and box.end.y <= menu_top,
		"panel above the command and build menu: %s %s" % [box, menu_top])
	panel.close()

func _click(at: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.position = at
		event.global_position = at
		event.pressed = down
		root.push_input(event, true)
	await _frames()

# Mouse presses through the viewport, as the window delivers them.
func _clicks() -> void:
	var outside := Vector2(800, 300)
	for button in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
		await _press(KEY_ENTER)
		await _type("hi")
		var before := sent.size()
		await _click(panel.input.get_global_rect().get_center(), button)
		_check(panel.is_open() and root.gui_get_focus_owner() == panel.input, "click into the input keeps it: %d" % button)
		await _click(outside, button)
		_check(not panel.is_open() and root.gui_get_focus_owner() == null and controls.context() == "global",
			"click on the world closes the input: %d" % button)
		_check(sent.slice(before).all(func(m): return m["msg"] != "say"), "nothing said by the click")
	await _press(KEY_ENTER)
	await _click(outside, MOUSE_BUTTON_WHEEL_UP)
	_check(panel.is_open(), "the wheel is no click")
	await _click(panel.lines.get_global_rect().position + Vector2(2, 2))
	_check(not panel.is_open(), "click on the chat lines closes the input")
	await _press(KEY_ENTER)
	await _click(host.widget("build_menu").panel.get_global_rect().position + Vector2(2, 2))
	_check(not panel.is_open(), "click on another panel closes the input")
	controls.commands.shift_pressed = false
	await _press(KEY_ENTER)
	await _press(KEY_SHIFT, {"shift": true})
	_check(not controls.commands.shift_pressed, "Shift while typing is no game key")
	panel.close()
	await _press(KEY_SHIFT, {"shift": true})
	_check(controls.commands.shift_pressed, "Shift outside the input is reported")
	var url := "see http://example.com/page now"
	_check(world.chat_message("all", url).get("text") == url, "URL sent unchanged")
	_check(world.chat_message("all", "u//" + "x".repeat(121)).get("text", "").length() == 124, "fits with the joiner")
	_check(world.chat_message("all", "u//" + "x".repeat(122)).is_empty(), "too long with the joiner: not sent")
	_check(world.chat_message("all", "u///" + "x".repeat(118)).is_empty(), "two joiners counted")
	_check(world.chat_message("all", "//" + "x".repeat(125)).get("text", "").length() == 127, "leading slashes")
	finished = true
