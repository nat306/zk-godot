extends Control
# Draws the start phase in the upper middle: during the countdown a large number, otherwise one line with
# the reason, below it the players the game waits for. It takes no clicks (the map stays usable).

const Style := preload("res://widgets/shared/style.gd")
const TOP := 158.0  # below the hint of the start position, above the commander choice
const SIZE := Vector2(360, 78)
const LINE := 24.0
const PAD := 16.0
const LAST_SECONDS := 3
const NAME_LENGTH := 20
const TITLES := {"choose": "Pick a start position", "waiting": "Waiting for players", "starting": "Starting",
	"countdown": "Game starts in"}

class Card extends Control:
	var title := ""
	var number := ""  # seconds, empty outside the countdown
	var names: Array = []  # {"text", "color"}: the line of players waited for

	func _draw() -> void:
		Style.panel(self, Rect2(Vector2.ZERO, size))
		if number == "":
			Style.text(self, Vector2(0, 47), title, 24, Style.GOOD if title == TITLES["starting"] else Style.TEXT,
				HORIZONTAL_ALIGNMENT_CENTER, size.x, true)
		else:
			var color := Style.ENERGY if int(number) <= LAST_SECONDS else Style.ACCENT
			Style.text(self, Vector2(0, 22), title, 14, Style.DIM, HORIZONTAL_ALIGNMENT_CENTER, size.x, true)
			Style.text(self, Vector2(0, 66), number, 44, color, HORIZONTAL_ALIGNMENT_CENTER, size.x, true)
			var half := Style.text_width(number, 44, true) / 2.0
			Style.text(self, Vector2(size.x / 2.0 + half + 6, 66), "s", 18, Style.DIM)
		var width := 0.0
		for part in names:
			width += Style.text_width(part["text"], 13)
		var x := roundf((size.x - width) / 2.0)
		for part in names:
			Style.text(self, Vector2(x, SIZE.y + 12), part["text"], 13, part["color"])
			x += Style.text_width(part["text"], 13)

var card := Card.new()

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.visible = false
	add_child(card)

# data: api.state.start_phase; empty hides the panel.
func show_phase(data: Dictionary) -> void:
	card.visible = not data.is_empty()
	if data.is_empty():
		return
	card.title = TITLES[data["stage"]]
	card.number = str(data["countdown"]) if data["stage"] == "countdown" else ""
	card.names = _line(data["waiting"])
	card.size = SIZE + Vector2(0, 0 if card.names.is_empty() else LINE)
	card.queue_redraw()

# "Waiting for a, b (not connected), +2": as many names as fit into one line.
func _line(waiting: Array) -> Array:
	if waiting.is_empty():
		return []
	var parts := [{"text": "Waiting for ", "color": Style.DIM}]
	var room := SIZE.x - 2.0 * PAD - Style.text_width("Waiting for , +999", 13)
	for i in waiting.size():
		var missing: bool = waiting[i]["state"] == "missing"
		var player: String = waiting[i]["name"]
		if player.length() > NAME_LENGTH:
			player = player.left(NAME_LENGTH - 1) + "…"
		var text := ("" if i == 0 else ", ") + player + (" (not connected)" if missing else "")
		room -= Style.text_width(text, 13)
		if room < 0.0 and i > 0:
			parts.append({"text": ", +%d" % (waiting.size() - i), "color": Style.DIM})
			break
		parts.append({"text": text, "color": Style.BAD if missing else Style.ENERGY})
	return parts

func _process(_delta: float) -> void:
	card.position = Vector2((get_viewport_rect().size.x - card.size.x) / 2.0, TOP).round()
