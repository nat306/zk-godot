extends "res://widgets/host/api_widget.gd"
# Changed game options before the match, ZK gui_custommodoptions_info.lua: a window with one collapsed row per
# option and, with notes, a second window above it. Both go away when the match starts.

const Style := preload("res://widgets/shared/style.gd")

const LEFT := 50.0
const UP := 480.0     # top edge above the bottom of the window
const WIDTH := 220.0
const HEIGHT := 180.0

var options: PanelContainer = null
var notes: PanelContainer = null
var rows: VBoxContainer = null
var closed := {}      # window title -> true

func start() -> void:
	api.state.map_changed.connect(_fresh)
	api.state.game_changed.connect(_show)
	api.screen.resized.connect(_place)
	_fresh()

func _fresh() -> void:
	closed.clear()
	for window in [options, notes]:
		if window != null:
			api.screen.remove_child(window)
			window.queue_free()
	options = null
	notes = null
	var data: Dictionary = api.state.modoptions
	if not data.is_empty():
		rows = VBoxContainer.new()
		for entry in data["changed"]:
			_row(entry)
		options = _window("Active modoptions:", rows)
		if data.get("notes", "") != "":
			var label := Label.new()
			label.text = data["notes"].replace("\\n", "\n")
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			notes = _window("Modoption notes:", label)
	_place()
	_show()

func _row(entry: Dictionary) -> void:
	var name_row := Button.new()
	name_row.flat = true
	name_row.toggle_mode = true
	name_row.alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_row.focus_mode = Control.FOCUS_NONE
	name_row.clip_text = true
	name_row.text = entry["name"]
	var value := Label.new()
	value.text = "    value: " + entry["value"]
	value.tooltip_text = entry["desc"]
	value.mouse_filter = Control.MOUSE_FILTER_STOP
	value.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	value.visible = false
	name_row.toggled.connect(func(open): value.visible = open)
	rows.add_child(name_row)
	rows.add_child(value)

func _window(title: String, content: Control) -> PanelContainer:
	var window := PanelContainer.new()
	window.theme = Style.tooltip_theme()
	window.add_theme_stylebox_override("panel", Style.stylebox(Style.PANEL, Style.RADIUS, Style.EDGE))
	var column := VBoxContainer.new()
	var head := HBoxContainer.new()
	var caption := Label.new()
	caption.text = title
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.clip_text = true
	var close := Button.new()
	close.text = "x"
	close.tooltip_text = "Close window"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func():
		closed[title] = true
		_show())
	head.add_child(caption)
	head.add_child(close)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)
	column.add_child(head)
	column.add_child(scroll)
	window.add_child(column)
	window.set_meta("title", title)
	api.screen.add_child(window)
	return window

func _place() -> void:
	var room: Vector2 = api.screen.get_viewport_rect().size
	var size := Vector2(WIDTH, minf(HEIGHT, room.y / 2.0))
	var top := room.y - UP
	for entry in [[options, top], [notes, top - size.y * 1.1]]:
		if entry[0] != null:
			entry[0].position = Vector2(LEFT, maxf(entry[1], 0.0))
			entry[0].size = size

func _show() -> void:
	for window in [options, notes]:
		if window != null:
			window.visible = api.state.phase == "pregame" and not closed.has(window.get_meta("title"))
