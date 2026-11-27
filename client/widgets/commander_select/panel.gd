extends Control
# Zeichnet die Commanderwahl: Glasflaeche in der Bildmitte mit je einer Kachel (Modellbild, Rollenzeichen,
# Name); der Haken zeigt die bestaetigte Wahl, blass die Vorgabe. Eingeklappt bleibt eine Kachel am Rand.

signal picked(id: String)

const Style := preload("res://widgets/shared/style.gd")
const Tile := preload("res://widgets/shared/tile.gd")
const ROLES := {"assault": "defence", "recon": "move", "strike": "fight", "support": "repair", "knight": "special"}
const SIDE := 112.0
const GAP := 12.0
const PAD := 18.0
const HEAD := 40.0
const LABEL := 24.0
const COLUMNS := 6
const CHIP := 52.0
const CHIP_TOP := 160.0  # wie der Seitenknopf des Zero-K-Fensters
const CARD_TOP := 266.0  # a taller card starts below the start countdown while there is room

class Choice extends Tile:
	var id := ""
	var def := ""
	var label := ""
	var role := "special"
	var mark := ""  # "", "chosen", "default"

	func _draw() -> void:
		super()
		if picture != null:
			var badge := Rect2(5, size.y - 29, 24, 24)
			Style.box(self, badge, Style.BADGE, 7)
			Style.icon(self, role, badge.get_center(), 7.0, Style.TEXT)
		if mark != "":
			var sure := mark == "chosen"
			var at := Vector2(size.x - 17, 17)
			draw_circle(at, 11.0, Style.GOOD if sure else Style.BADGE, true, -1.0, true)
			Style.icon(self, "won", at, 6.0, Color(Style.BADGE, 1.0) if sure else Style.DIM)

class Card extends Control:
	var tiles: Array = []

	func _draw() -> void:
		Style.panel(self, Rect2(Vector2.ZERO, size))
		Style.icon(self, "special", Vector2(PAD + 9, HEAD / 2.0 + 4), 9.0, Style.ACCENT)
		for t in tiles:
			Style.text(self, Vector2(t.position.x - GAP / 2.0, t.position.y + SIDE + 17), t.label, 13,
				Style.ACCENT if t.mark == "chosen" else Style.TEXT, HORIZONTAL_ALIGNMENT_CENTER, SIDE + GAP, true)

var card := Card.new()
var close_button := Tile.new(Vector2(28, 28))
var reopen := Tile.new(Vector2(CHIP, CHIP))
var open := false
var collapsed := false
var _pictures: Node  # api.pictures

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # die Karte bleibt ausserhalb des Fensters bedienbar
	z_index = 1
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(card)
	close_button.icon = "lost"
	close_button.tint = Style.DIM
	close_button.clicked.connect(func(button, _event):
		if button == MOUSE_BUTTON_LEFT:
			collapse(true))
	card.add_child(close_button)
	reopen.icon = "special"
	reopen.tint = Style.ACCENT
	reopen.clicked.connect(func(button, _event):
		if button == MOUSE_BUTTON_LEFT:
			collapse(false))
	add_child(reopen)
	_show()

# data: api.state.commanders(); pictures: api.pictures, texture(def) liefert Texture2D oder null.
func show_choice(data: Dictionary, pictures: Node) -> void:
	_pictures = pictures
	open = data.get("open", false)
	if not open:
		collapsed = false
		_build([])
	else:
		var options: Array = data["options"]
		if options.map(func(o): return o["id"]) != card.tiles.map(func(t): return t.id):
			_build(options)
		var chosen: String = data["chosen"]
		for t in card.tiles:
			t.mark = "chosen" if t.id == chosen else ("default" if chosen == "" and t.id == data["default"] else "")
			t.active = t.mark == "chosen"
			t.queue_redraw()
			if t.mark != "":
				reopen.icon = t.role
				reopen.queue_redraw()
		card.queue_redraw()
	_show()

func collapse(on: bool) -> void:
	collapsed = on
	_show()

func _show() -> void:
	card.visible = open and not collapsed
	reopen.visible = open and collapsed

func _build(options: Array) -> void:
	for t in card.tiles:
		card.remove_child(t)
		t.queue_free()
	card.tiles.clear()
	var columns := clampi(options.size(), 1, COLUMNS)
	var rows := ceili(options.size() / float(columns))
	for i in options.size():
		var o: Dictionary = options[i]
		var t := Choice.new(Vector2(SIDE, SIDE))
		t.id = o["id"]
		t.def = o["def"]
		t.label = o["name"]
		t.role = ROLES.get(o["chassis"], "special")
		t.position = Vector2(PAD + (i % columns) * (SIDE + GAP), HEAD + (i / columns) * (SIDE + LABEL + GAP))
		t.clicked.connect(_clicked.bind(t.id))
		card.add_child(t)
		card.tiles.append(t)
	card.size = Vector2(PAD * 2 + columns * SIDE + (columns - 1) * GAP,
		HEAD + rows * (SIDE + LABEL) + maxi(rows - 1, 0) * GAP + PAD - 6)
	close_button.position = Vector2(card.size.x - close_button.size.x - 8, 7)
	load_pictures()
	card.queue_redraw()

# Modellbilder holen; ohne Bild (headless) steht das Rollenzeichen in der Kachel.
func load_pictures() -> void:
	for t in card.tiles:
		t.picture = _pictures.texture(t.def)
		t.icon = t.role if t.picture == null else ""
		t.queue_redraw()

func _clicked(button: int, _event: InputEventMouseButton, id: String) -> void:
	if button == MOUSE_BUTTON_LEFT:
		picked.emit(id)

func _process(_delta: float) -> void:
	var view := get_viewport_rect().size
	var at := ((view - card.size) / 2.0).round()
	at.y = maxf(at.y, minf(CARD_TOP, view.y - card.size.y - PAD))
	card.position = at
	reopen.position = Vector2(view.x - CHIP - 8, CHIP_TOP)
