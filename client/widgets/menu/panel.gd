extends Control
# Zeichnet die Menueleiste (Knopf in der rechten oberen Ecke) und das Menue in der Bildmitte: eine Reihe
# Kacheln, bei der Rueckfrage Frage mit Ja und Nein. Daneben bleibt die Karte bedienbar (wie Zero-K).

signal button_pressed
signal resumed
signal grab_toggled
signal quit_asked
signal confirmed
signal declined

const Style := preload("res://widgets/shared/style.gd")
const Tile := preload("res://widgets/shared/tile.gd")
const Card := preload("res://widgets/shared/card.gd")
const BUTTON := 32.0
const SIDE := 64.0
const GAP := 10.0
const PAD := 14.0
const TITLE := 36.0

var button := Tile.new(Vector2(BUTTON, BUTTON))
var card := Card.new()
var tiles := {}  # "resume", "grab", "quit" bzw. "yes", "no" -> Tile

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 2  # auch ueber dem Endbildschirm
	theme = Style.tooltip_theme()
	button.icon = "menu"
	button.clicked.connect(func(mouse, _event):
		if mouse == MOUSE_BUTTON_LEFT:
			button_pressed.emit())
	add_child(button)
	card.visible = false
	add_child(card)

func show_page(page: String, grab: bool, key: String) -> void:
	button.tooltip_text = "Menü" + ("" if key == "" else " (%s)" % key)
	button.active = page != ""
	button.queue_redraw()
	card.clear()
	tiles.clear()
	card.visible = page != ""
	if page == "menu":
		_row(0.0, [["resume", "play", "Weiterspielen", resumed, Style.TEXT, false],
			["grab", "grab", "Maus im Fenster festhalten", grab_toggled, Style.TEXT, grab],
			["quit", "exit", "Beenden", quit_asked, Style.BAD, false]])
	elif page == "confirm":
		_row(TITLE, [["yes", "won", "Ja, beenden", confirmed, Style.BAD, false],
			["no", "lost", "Nein", declined, Style.TEXT, false]])
		_title("Beenden?")
	_place()

func _row(top: float, entries: Array) -> void:
	card.size = Vector2(PAD * 2.0 + entries.size() * (SIDE + GAP) - GAP, PAD * 2.0 + top + SIDE)
	if top > 0.0:
		card.size.x = maxf(card.size.x, 200.0)
	var left := (card.size.x - entries.size() * (SIDE + GAP) + GAP) / 2.0
	for i in entries.size():
		var entry: Array = entries[i]
		var tile := Tile.new(Vector2(SIDE, SIDE))
		tile.icon = entry[1]
		tile.tooltip_text = entry[2]
		tile.tint = entry[4]
		tile.active = entry[5]
		tile.position = Vector2(left + i * (SIDE + GAP), PAD + top)
		var told: Signal = entry[3]
		tile.clicked.connect(func(mouse, _event):
			if mouse == MOUSE_BUTTON_LEFT:
				told.emit())
		card.add_child(tile)
		tiles[entry[0]] = tile

# Eigener Knoten: auf der Karte selbst laege die Schrift unter der Glasflaeche.
func _title(value: String) -> void:
	var line := Control.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.draw.connect(func():
		Style.text(line, Vector2(0, PAD + 20.0), value, 20, Style.TEXT, HORIZONTAL_ALIGNMENT_CENTER, card.size.x, true))
	card.add_child(line)

func _place() -> void:
	var view := get_viewport_rect().size if is_inside_tree() else size
	button.position = Vector2(view.x - BUTTON - 8.0, 8.0)
	card.position = ((view - card.size) / 2.0).round()

func _process(_delta: float) -> void:
	_place()
