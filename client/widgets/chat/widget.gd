extends "res://widgets/host/api_widget.gd"
# Chat and game messages: the latest lines of state.chat and one input line. Zero-K keys: Enter opens it (allies
# or all by the team), Alt+Enter allies, Ctrl+Enter all, Escape closes.

const View := preload("res://widgets/chat/panel.gd")
const INPUT_KEYS := ["chat.to_allies", "chat.to_all", "chat.cancel"]  # only while the own input is open

var panel: View

func start() -> void:
	panel = View.new()
	api.screen.add_child(panel)
	panel.submitted.connect(_send)
	panel.left.connect(panel.close)
	panel.toggled.connect(_input_keys)
	_input_keys(false)
	api.bind("chat.open", func(): panel.open("allies" if api.state.chat_to_allies() else "all"))
	api.bind("chat.allies", func(): panel.open("allies"))
	api.bind("chat.all", func(): panel.open("all"))
	api.bind("chat.to_allies", func(): panel.open("allies"))
	api.bind("chat.to_all", func(): panel.open("all"))
	api.bind("chat.cancel", panel.close)
	api.state.chat_changed.connect(_refresh)
	api.state.game_changed.connect(_game)
	api.setting_changed.connect(func(_key): _refresh())
	_refresh()

func _input_keys(open: bool) -> void:
	for action in INPUT_KEYS:
		api.enable_key(action, open)

func _send(channel: String, text: String) -> void:
	# An empty line only closes the input; a line that cannot be sent stays.
	if text.strip_edges().is_empty() or api.intents.say(channel, text):
		panel.close()
	else:
		panel.input.edit.call_deferred()  # Enter ends the editing after this; else the next Enter only restarts it

func _game() -> void:
	if api.state.phase.is_empty():
		panel.close()

func _refresh() -> void:
	var console: bool = api.setting("console") == true
	panel.show_lines(api.state.chat.filter(func(line): return console or line["kind"] != "console"))
