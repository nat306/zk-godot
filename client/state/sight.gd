extends RefCounted
# Sichtstand der eigenen Allianz (PROTOCOL.md: hello.sight_grid, snapshot.sight): ein Bild in Rastergroesse mit
# R Sicht, G Radar, B eigener Stoersender, A schon erkundet (je 0 oder 255), Zeile 0 im Norden. Dazu die Texturen
# "jetzt" und "vorher" und die globalen Shader-Parameter (project.godot, [shader_globals]):
#   zkg_sight, zkg_sight_prev  sampler2D; UV = Kartenposition (x, z in Elmos) / (zkg_sight_cell * textureSize)
#   zkg_sight_blend            0 (vorher) bis 1 (jetzt), mix(prev, sight, blend)
#   zkg_sight_cell             Zellgroesse in Elmos
#   zkg_sight_on               Nebel zeichnen: Raster bekannt und enabled; sonst gelten die uebrigen nicht
# "Erkundet" gilt je Spiel: es uebersteht eine neue Verbindung und verfaellt bei einem anderen Spiel
# (hello passt nicht, Frame laeuft zurueck, Spielbeginn nach Spielende) und beim Allianzwechsel eines Zuschauers
# (zweites volles Raster einer Verbindung). Nach einem Wechsel nennt erst das naechste hello die Allianz, darum
# verfaellt es auch mit der naechsten Verbindung.

# Raster neu, geaendert, nicht mehr bekannt oder Nebel geschaltet (nicht je Ueberblendschritt)
signal sight_changed
# A second full grid on one connection: a spectator now sees another alliance
signal alliance_changed

const ALPHABET := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
const MAX_CELLS := 128      # Vertrag: hoechstens so viele Zellen je Achse
const MAX_CELL := 1.0e6
const BLEND_TIME := 0.25    # Sekunden, Abstand der Meldungen
const EXPLORED := 0xFF000000
# RGBA (Byte 0 zuerst) je Zellwert aus 1 Sicht, 2 Radar, 4 eigener Stoersender; Sicht setzt auch A.
const WORDS: Array[int] = [0, 0xFF0000FF, 0x0000FF00, 0xFF00FFFF, 0x00FF0000, 0xFFFF00FF, 0x00FFFF00, 0xFFFFFFFF]

var cell := 0.0             # Zellgroesse in Elmos, 0: kein Raster
var size := Vector2i.ZERO   # Spalten, Zeilen
var known := false          # volles Raster dieser Verbindung liegt vor
var blend := 1.0
var enabled := true:        # Schalter fuer den Nebel (ersetzt Ctrl+L)
	set(value):
		if value == enabled:
			return
		enabled = value
		_publish_on()
		sight_changed.emit()
var image: Image = null       # jetzt
var prev_image: Image = null  # vorher
var texture := ImageTexture.new()
var prev_texture := ImageTexture.new()

var _data := PackedByteArray()  # RGBA je Zelle
var _game: Array = []  # Kennzeichen des Spiels aus hello
var _frame := 0        # letzter Frame mit bekanntem Raster
var _over := false     # Spielende gesehen
var _forget := false   # "erkundet" beim naechsten vollen Raster verwerfen
var _published := false

# ---- Nachrichten (aufgerufen von world_state.gd)

func hello(msg: Dictionary) -> void:
	var was := known
	known = false
	var grid = msg.get("sight_grid")
	var fresh_cell := 0.0
	var fresh_size := Vector2i.ZERO
	if grid is Dictionary:
		var c = grid.get("cell")
		var s = grid.get("size")
		if _int_in(c, 1, MAX_CELL) and s is Array and s.size() == 2 \
				and _int_in(s[0], 1, MAX_CELLS) and _int_in(s[1], 1, MAX_CELLS):
			fresh_cell = c
			fresh_size = Vector2i(int(s[0]), int(s[1]))
		else:
			push_warning("sight_grid ungueltig")
	# Teamnamen und Farben bleiben aussen vor: sie koennen sich im selben Spiel aendern. spectator ebenso
	# (wer aufgibt, wird Zuschauer).
	var teams = msg.get("teams")
	var game := [msg.get("engine"), msg.get("game"), msg.get("map"), msg.get("map_size"), msg.get("my_ally_team"),
		teams.map(func(t): return [t.get("id"), t.get("ally_team"), t.get("ai")] if t is Dictionary else null)
			if teams is Array else null]
	if fresh_size == Vector2i.ZERO:
		_drop()
	elif fresh_size != size or fresh_cell != cell or game != _game:
		_drop()
		cell = fresh_cell
		size = fresh_size
		_game = game
		_data.resize(size.x * size.y * 4)  # neue Bytes sind 0
		_data.fill(0)
		_create()
	else:
		_hide()
	if was:
		sight_changed.emit()

# Verbindung verloren: Abdeckung unbekannt, "erkundet" bleibt fuer dasselbe Spiel.
func disconnect_bridge() -> void:
	if not known:
		return
	known = false
	_hide()
	sight_changed.emit()

func game_phase(phase: String) -> void:
	if phase == "over":
		_over = true
	elif _over and phase in ["pregame", "running"]:
		_over = false
		_forget = true

# Je Snapshot; value ist das Feld sight oder null (unveraendert). Eine ungueltige Meldung aendert nichts.
func apply(value, frame: int) -> void:
	if value != null and size != Vector2i.ZERO:
		_apply(value, frame)
	if known:
		_frame = frame

func tick(delta: float) -> void:
	if blend < 1.0:
		_set_blend(minf(1.0, blend + delta / BLEND_TIME))

# ---- Abfragen

func area() -> Vector2:  # von den Texturen bedeckte Flaeche in Elmos (kann ueber die Karte hinausragen)
	return Vector2(size) * cell

# ---- Intern

func _apply(value, frame: int) -> void:
	var rows := _rows(value)
	if rows.is_empty():
		push_warning("snapshot.sight ungueltig")
		return
	var full: bool = value["full"]
	if not full and not known:
		return  # Differenz ohne volles Raster: Abdeckung bleibt unbekannt
	var switched := full and known  # zweites volles Raster der Verbindung: andere Allianz
	var forget := switched or (full and not known and (_forget or frame < _frame))
	if forget:
		for i in range(3, _data.size(), 4):
			_data[i] = 0
	if full:
		_forget = switched
	var fade := known and not switched
	if fade:
		prev_image.set_data(size.x, size.y, false, Image.FORMAT_RGBA8, _data)  # Stand vor dieser Meldung
	for row in rows:
		_decode(row[0], row[1])
	image.set_data(size.x, size.y, false, Image.FORMAT_RGBA8, _data)
	if not fade:
		prev_image.set_data(size.x, size.y, false, Image.FORMAT_RGBA8, _data)
	known = true
	texture.update(image)
	prev_texture.update(prev_image)
	_set_blend(0.0 if fade else 1.0)
	_publish_on()
	if switched:
		alliance_changed.emit()
	sight_changed.emit()

# Gepruefte Zeilen [[Zeile, Text]] oder leer: aufsteigend, passende Laenge, nur Zeichen des Alphabets,
# bei full alle Zeilen.
func _rows(value) -> Array:
	if not value is Dictionary or not value.get("full") is bool or not value.get("rows") is Array:
		return []
	var list: Array = value["rows"]
	if list.size() > size.y or (value["full"] and list.size() != size.y):
		return []
	var out := []
	var last := -1
	for entry in list:
		if not entry is Array or entry.size() != 2 or not _int_in(entry[0], last + 1, size.y - 1) \
				or not entry[1] is String or entry[1].length() != (size.x + 1) / 2:
			return []
		for c in entry[1]:
			if not ALPHABET.contains(c):
				return []
		last = int(entry[0])
		out.append([last, entry[1]])
	return out

# Je Zeichen zwei Zellen: 8 * westlich + oestlich. "erkundet" (A) wird nur gesetzt.
func _decode(row: int, text: String) -> void:
	var at := row * size.x * 4
	var end := at + size.x * 4
	for i in text.length():
		var pair := ALPHABET.find(text[i])
		_data.encode_u32(at, WORDS[pair >> 3] | (_data.decode_u32(at) & EXPLORED))
		at += 4
		if at < end:
			_data.encode_u32(at, WORDS[pair & 7] | (_data.decode_u32(at) & EXPLORED))
			at += 4

func _create() -> void:
	image = Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBA8, _data)
	prev_image = image.duplicate()
	texture.set_image(image)
	prev_texture.set_image(prev_image)
	_set_blend(1.0)
	_published = true
	RenderingServer.global_shader_parameter_set(&"zkg_sight", texture)
	RenderingServer.global_shader_parameter_set(&"zkg_sight_prev", prev_texture)
	RenderingServer.global_shader_parameter_set(&"zkg_sight_cell", cell)
	_publish_on()

# Sicht, Radar und Stoersender leeren, "erkundet" behalten.
func _hide() -> void:
	for i in _data.size():
		if i & 3 != 3:
			_data[i] = 0
	image.set_data(size.x, size.y, false, Image.FORMAT_RGBA8, _data)
	prev_image.set_data(size.x, size.y, false, Image.FORMAT_RGBA8, _data)
	texture.update(image)
	prev_texture.update(prev_image)
	_set_blend(1.0)
	_publish_on()

# Kein Raster: alles vergessen.
func _drop() -> void:
	cell = 0.0
	size = Vector2i.ZERO
	image = null
	prev_image = null
	_data = PackedByteArray()
	_game = []
	_frame = 0
	_over = false
	_forget = false
	blend = 1.0
	_publish_on()

func _set_blend(value: float) -> void:
	blend = value
	RenderingServer.global_shader_parameter_set(&"zkg_sight_blend", blend)

func _publish_on() -> void:
	if _published:
		RenderingServer.global_shader_parameter_set(&"zkg_sight_on", known and enabled)

# Die Shader-Parameter ueberleben dieses Objekt: Texturen loesen.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _published:
		RenderingServer.global_shader_parameter_set(&"zkg_sight_on", false)
		RenderingServer.global_shader_parameter_set(&"zkg_sight", null)
		RenderingServer.global_shader_parameter_set(&"zkg_sight_prev", null)

static func _int_in(v, low: float, high: float) -> bool:
	return (v is float or v is int) and float(v) == floorf(float(v)) and v >= low and v <= high
