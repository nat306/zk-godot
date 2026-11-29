extends VBoxContainer
# The latest chat lines above the command menu and, while open, the input line. Lines are plain labels: text
# of other players is shown as it is, never read as markup. Lines fade out unless the input is open.

signal submitted(channel: String, text: String)
signal left  # the input lost the focus
signal toggled(open: bool)

const Style := preload("res://widgets/shared/style.gd")

const WIDTH := 380.0
const LEFT := 8.0
const BOTTOM := 198.0  # above the command and build menu (build menu top: 191 from the bottom)
const SHOWN := 8
const SHOWN_MS := 30000
const FONT := 13
const INPUT_LENGTH := 127  # characters; CHAT_INPUT in state/world_state.gd also limits the bytes
const COLORS := {"all": Style.TEXT, "allies": Style.GOOD, "spectators": Style.ENERGY, "private": Style.ACCENT,
	"host": Style.DIM, "game": Style.DIM, "console": Style.DIM}
const CHANNELS := {"all": "All", "allies": "Allies"}

var lines: VBoxContainer
var row: HBoxContainer
var tag: Label
var input: LineEdit
var channel := "all"
var _history: Array = []

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	offset_left = LEFT
	offset_right = LEFT + WIDTH
	offset_top = -BOTTOM
	offset_bottom = -BOTTOM
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	lines = VBoxContainer.new()
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lines.add_theme_constant_override("separation", 1)
	add_child(lines)
	row = HBoxContainer.new()
	row.visible = false
	add_child(row)
	tag = _label(Style.TEXT)
	tag.autowrap_mode = TextServer.AUTOWRAP_OFF
	tag.custom_minimum_size.x = 48
	row.add_child(tag)
	input = LineEdit.new()
	input.max_length = INPUT_LENGTH
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input.context_menu_enabled = false
	input.add_theme_font_size_override("font_size", FONT)
	input.text_submitted.connect(func(text): submitted.emit(channel, text))
	input.focus_exited.connect(func(): if row.visible: left.emit())
	row.add_child(input)
	var timer := Timer.new()
	timer.wait_time = 0.5
	timer.autostart = true
	timer.timeout.connect(refresh)
	add_child(timer)

# Open the input for "all" or "allies"; already open: only the channel changes, the text stays.
func open(to: String) -> void:
	channel = to
	tag.text = CHANNELS[to]
	tag.add_theme_color_override("font_color", COLORS[to])
	row.visible = true
	toggled.emit(true)
	input.grab_focus()
	input.edit()
	refresh()

func close() -> void:
	if not row.visible:
		return
	row.visible = false
	toggled.emit(false)
	input.clear()
	input.release_focus()
	refresh()

func is_open() -> bool:
	return row.visible

func show_lines(history: Array) -> void:
	_history = history
	refresh()

func refresh(now := Time.get_ticks_msec()) -> void:
	var shown := _history.slice(maxi(0, _history.size() - SHOWN))
	if not row.visible:
		shown = shown.filter(func(line): return now - line["at"] < SHOWN_MS)
	var wanted := shown.map(func(line): return [text_of(line), COLORS[line["kind"]]])
	if wanted == lines.get_children().map(func(l): return [l.text, l.get_theme_color("font_color")]):
		return
	for child in lines.get_children():
		lines.remove_child(child)
		child.queue_free()
	for entry in wanted:
		var label := _label(entry[1])
		label.text = entry[0]
		lines.add_child(label)

static func text_of(line: Dictionary) -> String:
	if line["name"].is_empty():
		return line["text"]
	return ("[%s] %s" if line["spectator"] else "<%s> %s") % [line["name"], line["text"]]

func _label(color: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.max_lines_visible = 3
	label.custom_minimum_size.x = 1
	label.add_theme_font_size_override("font_size", FONT)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 4)
	return label
