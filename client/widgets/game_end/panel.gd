extends Control
# Zeichnet das Spielende: abgedunkeltes Bild mit Zeichen und Ergebnis, blendet ein; darunter der Knopf zum
# Beenden.

signal quit_pressed

const Style := preload("res://widgets/shared/style.gd")
const Tile := preload("res://widgets/shared/tile.gd")
const CARD := Vector2(460, 290)
const BUTTON := Vector2(96, 48)
const TITLES := {"won": "Sieg", "lost": "Niederlage", "draw": "Unentschieden", "": "Spielende"}
const COLORS := {"won": Color(0.38, 0.92, 0.55), "lost": Color(1.0, 0.4, 0.34), "draw": Color(1.0, 0.82, 0.3),
	"": Color(0.8, 0.86, 0.94)}

var result := ""
var title := ""
var fade := 0.0
var button := Tile.new(BUTTON)

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # die Kamera bleibt bedienbar
	z_index = 1  # ueber der uebrigen Oberflaeche, die vor den Widget-Flaechen liegt
	visible = false
	theme = Style.tooltip_theme()
	button.icon = "exit"
	button.tooltip_text = "Beenden"
	button.clicked.connect(func(mouse, _event):
		if mouse == MOUSE_BUTTON_LEFT:
			quit_pressed.emit())
	add_child(button)

func show_game(over: bool, outcome: String) -> void:
	if over and not visible:
		fade = 0.0
	visible = over
	result = outcome
	title = TITLES.get(result, TITLES[""]) if over else ""
	queue_redraw()

func _card() -> Rect2:
	return Rect2((size / 2.0 - CARD / 2.0).round(), CARD)

func _process(delta: float) -> void:
	var card := _card()
	button.position = Vector2(card.get_center().x - BUTTON.x / 2.0, card.end.y - BUTTON.y - 36.0)
	if visible and fade < 1.0:
		fade = minf(1.0, fade + delta * 1.8)
		queue_redraw()

func _draw() -> void:
	var color: Color = COLORS.get(result, COLORS[""])
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.01, 0.02, 0.04, 0.55 * fade))
	var middle := size / 2.0
	var card := _card()
	Style.panel(self, card, fade)
	Style.box(self, Rect2(middle.x - 60, card.end.y - 18, 120, 4), Color(color, 0.9 * fade), 2)
	var mark := middle + Vector2(0, -72)
	draw_circle(mark, 40.0, Color(color, 0.14 * fade), true, -1.0, true)
	draw_arc(mark, 40.0, 0.0, TAU, 48, Color(color, fade), 3.0, true)
	Style.icon(self, result if result != "" else "draw", mark, 22.0, Color(color, fade))
	Style.text(self, Vector2(card.position.x, middle.y + 32), title, 46, Color(color.lightened(0.35), fade),
		HORIZONTAL_ALIGNMENT_CENTER, card.size.x, true)
