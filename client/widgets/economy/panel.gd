extends Control
# Zeichnet die Leiste oben Mitte: je eine Zeile Metall und Energie mit Vorrat, Balken, Speicher, Einnahmen,
# Ausgaben und Saldo; darunter bei Ueberschuss oder Mangel ein Warnschild. Wann gewarnt wird, steht in rules.gd.

const Style := preload("res://widgets/shared/style.gd")
const Rules := preload("res://widgets/economy/rules.gd")
const ROW := 23.0
const TOP := 7.0
const GAP := 4.0  # Abstand des Warnschilds zur Leiste

# Warnschild: Dreieck und ein Wort. Es liegt ueber der Welt und laesst die Maus durch; der Rat steht im
# Tooltip der betroffenen Zeile.
class Note extends Control:
	const WORDS := {"metal": "Metallüberschuss", "energy": "Energiemangel"}
	const HINTS := {"metal": "Mehr Bauleistung einsetzen.", "energy": "Mehr Kraftwerke bauen."}

	var kind := ""

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = false

	func show_kind(fresh: String) -> void:
		visible = fresh != ""
		if kind == fresh:
			return
		kind = fresh
		if visible:
			size = Vector2(Style.text_width(WORDS[kind], 12, true) + 40.0, 24)
		queue_redraw()

	func _draw() -> void:
		if kind == "":
			return
		var all := Rect2(Vector2.ZERO, size)
		Style.panel(self, all)
		Style.box(self, all, Color(Style.BAD, 0.16), Style.RADIUS, Color(Style.BAD, 0.8))
		draw_colored_polygon(PackedVector2Array([Vector2(17, 4.5), Vector2(25, 18.5), Vector2(9, 18.5)]), Style.BAD)
		draw_rect(Rect2(16, 9, 2, 5), Style.PANEL)
		draw_rect(Rect2(16, 15.5, 2, 2), Style.PANEL)
		Style.text(self, Vector2(31, 16.5), WORDS[kind], 12, Style.TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1, true)

var values := {}  # "metal"/"energy" -> {"current", "storage", "income", "expense", "pull"}, leer ohne Meldung
var state := {}   # Rules.judge zu values
var note := Note.new()
var step := 0     # Blinkschritt 0..Rules.PERIOD-1
var clock := 0.0

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	size = Vector2(458, 58)
	visible = false
	theme = Style.tooltip_theme()
	add_child(note)

func show_values(fresh: Dictionary) -> void:
	values = fresh
	visible = values.size() == 2
	state = Rules.judge(values["metal"], values["energy"]) if visible else {}
	note.show_kind(state.get("warning", ""))
	_place_note()
	queue_redraw()

# Metall links, Energie rechts unter der Leiste; die Mitte bleibt fuer die Hinweiszeile frei.
func _place_note() -> void:
	note.position = Vector2(0.0 if note.kind == "metal" else size.x - note.size.x, size.y + GAP)

func blinking() -> bool:
	return not state.is_empty() and (state["blink_metal"] != Rules.OFF or state["blink_energy"] != Rules.OFF
		or state["flash_metal"] or state["flash_energy"])

func advance(delta: float) -> void:
	clock += delta
	var steps := int(clock / Rules.STEP)
	if steps == 0:
		return
	clock -= steps * Rules.STEP
	step = (step + steps) % Rules.PERIOD
	if blinking():
		queue_redraw()

func _process(delta: float) -> void:
	position = Vector2((get_viewport_rect().size.x - size.x) / 2.0, 8)
	advance(delta)

func _get_tooltip(at: Vector2) -> String:
	if values.size() != 2:
		return ""
	var key := "metal" if at.y < TOP + ROW else "energy"
	var tip := Rules.tooltip(key, values[key])
	return tip + "\n" + Note.HINTS[key] if note.kind == key else tip

# Farbe des Metallbalkens; blinkend zwischen blass und Warnfarbe.
func metal_color() -> Color:
	if state["blink_metal"] == Rules.OFF:
		return Style.METAL
	return Color(Style.METAL, 0.6).lerp(Style.BAD, Rules.glow(state["blink_metal"], step))

func _draw() -> void:
	if values.size() != 2:
		return
	Style.panel(self, Rect2(Vector2.ZERO, size))
	var y := TOP
	for key in ["metal", "energy"]:
		var r: Dictionary = values[key]
		var color := Style.METAL if key == "metal" else Style.ENERGY
		var net: float = r["income"] - r["expense"]
		var tone := Style.GOOD if net > -0.05 else Style.BAD
		var stored: bool = not state["no_" + key]
		Style.icon(self, key, Vector2(18, y + 10), 8.0, color)
		_number(Vector2(30, y + 15), 44, str(int(r["current"])) if stored else "0", 15, Style.TEXT, true)
		if stored:
			_bar(key, Rect2(82, y + 5, 188, 10), fill(r))
			Style.text(self, Vector2(276, y + 14), str(int(r["storage"])), 11, Style.DIM)
		else:
			_no_storage(Rect2(82, y, 188, ROW), state["flash_" + key])
		_number(Vector2(306, y + 14), 46, "+%.1f" % r["income"], 12, Style.GOOD)
		_number(Vector2(354, y + 14), 44, "−%.1f" % r["expense"], 12, Style.BAD)
		Style.box(self, Rect2(404, y + 1, 46, 18), Color(tone, 0.18), 5)
		Style.text(self, Vector2(404, y + 14.5), "%+.1f" % (net if absf(net) >= 0.05 else 0.0), 12, tone,
			HORIZONTAL_ALIGNMENT_CENTER, 46, true)
		y += ROW

# Fuellstand 0..1 und mehr; auch ganzzahlige Werte teilen als Bruch.
func fill(r: Dictionary) -> float:
	return float(r["current"]) / r["storage"]

func _bar(key: String, rect: Rect2, part: float) -> void:
	if key == "metal":
		Style.bar(self, rect, part, metal_color())
		return
	Style.bar(self, rect, part, Style.ENERGY)
	# Energiemangel: Warnfarbe ueber die ganze Balkenbreite, weil kaum Fuellung zu sehen ist.
	if state["blink_energy"] != Rules.OFF:
		Style.box(self, rect, Color(Style.BAD, Rules.glow(state["blink_energy"], step)), ceili(rect.size.y / 2.0))

# Farbe der Linie bei "Kein Lager"; mit flash pulsiert sie zur Warnfarbe.
func line_color(flash: bool) -> Color:
	return Style.DIM.lerp(Style.BAD, Rules.line_glow(step)) if flash else Style.DIM

# Statt des Balkens: Linie mit "Kein Lager", mit flash rot und pulsierend.
func _no_storage(rect: Rect2, flash: bool) -> void:
	var line := line_color(flash)
	var wide := Style.text_width("Kein Lager", 11) + 12.0
	var side := (rect.size.x - wide) / 2.0
	var middle := rect.position.y + 10.0
	for x in [rect.position.x, rect.end.x - side]:
		draw_line(Vector2(x, middle), Vector2(x + side, middle), line, 1.5)
	Style.text(self, Vector2(rect.position.x, middle + 4.0), "Kein Lager", 11, Style.BAD if flash else Style.DIM,
		HORIZONTAL_ALIGNMENT_CENTER, rect.size.x)

# Rechtsbuendige Zahl im Feld der Breite width.
func _number(at: Vector2, width: float, value: String, px: int, color: Color, bold := false) -> void:
	Style.text(self, at, value, px, color, HORIZONTAL_ALIGNMENT_RIGHT, width, bold)
