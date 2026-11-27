extends Control
# Hinweis am oberen Rand, solange eine Startposition zu waehlen ist: Auftrag, nach der Wahl ein Haken.

const Style := preload("res://widgets/shared/style.gd")
const TOP := 112.0  # unter Wirtschaftsleiste und Hinweiszeile
const HIGH := 40.0

var chosen := false
var label := ""

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

func show_choice(on: bool, done: bool) -> void:
	visible = on
	chosen = done
	label = "Startposition gewählt" if done else "Startposition anklicken"
	size = Vector2(Style.text_width(label, 14, true) + 58.0, HIGH)
	queue_redraw()

func _process(_delta: float) -> void:
	position = Vector2((get_viewport_rect().size.x - size.x) / 2.0, TOP).round()

func _draw() -> void:
	Style.panel(self, Rect2(Vector2.ZERO, size))
	Style.icon(self, "won" if chosen else "move", Vector2(24, HIGH / 2.0), 8.0, Style.GOOD if chosen else Style.ACCENT)
	Style.text(self, Vector2(42, HIGH / 2.0 + 5), label, 14, Style.GOOD if chosen else Style.TEXT,
		HORIZONTAL_ALIGNMENT_LEFT, -1, true)
