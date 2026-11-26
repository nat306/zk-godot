extends CanvasLayer
# Statusanzeige oben rechts (Platz der Uhr wie in Zero-K) und kurzer Hinweis bei abgelehntem Befehl.

const Style := preload("res://widgets/shared/style.gd")

@onready var text: Label = $Chip/Row/Text
@onready var dot: Panel = $Chip/Row/Dot
@onready var toast: Label = $Toast

var waiting := false
var clock := 0.0
var fade: Tween

func _ready() -> void:
	var chip: StyleBoxFlat = _padded(Style.stylebox(Style.PANEL, Style.RADIUS, Style.EDGE, 1, 9))
	$Chip.add_theme_stylebox_override("panel", chip)
	text.add_theme_font_override("font", Style.bold_font())
	text.add_theme_color_override("font_color", Style.TEXT)
	dot.add_theme_stylebox_override("panel", Style.stylebox(Color.WHITE, 5))
	toast.add_theme_stylebox_override("normal",
		_padded(Style.stylebox(Color(Style.PANEL, 0.94), Style.RADIUS, Color(Style.BAD, 0.8), 1, 9)))
	toast.add_theme_color_override("font_color", Style.TEXT)

static func _padded(source: StyleBoxFlat) -> StyleBoxFlat:
	var s: StyleBoxFlat = source.duplicate()
	s.content_margin_left = 13.0
	s.content_margin_right = 14.0
	s.content_margin_top = 6.0
	s.content_margin_bottom = 6.0
	return s

func _process(delta: float) -> void:
	clock += delta
	if waiting:
		dot.modulate.a = 0.55 + 0.45 * sin(clock * 3.0)

func show_waiting() -> void:
	_show("Warte auf Bridge", Style.ENERGY)
	waiting = true

# Spielzeit (30 Frames je Sekunde).
func show_frame(frame: int, paused := false) -> void:
	var seconds := frame / 30
	_show(("II  " if paused else "") + "%d:%02d" % [seconds / 60, seconds % 60],
		Style.ENERGY if paused else Style.GOOD)

func show_failure(message: String) -> void:
	_show(message, Style.BAD)

# Fehlercode kurz zeigen, blendet sich aus.
func notify(code: String) -> void:
	toast.text = "✕  " + code
	toast.modulate.a = 1.0
	if fade != null:
		fade.kill()  # sonst blendet der alte Tween den neuen Hinweis zu frueh aus
	fade = toast.create_tween()
	fade.tween_interval(2.0)
	fade.tween_property(toast, "modulate:a", 0.0, 0.5)

func _show(message: String, color: Color) -> void:
	waiting = false
	text.text = message
	dot.self_modulate = color
	dot.modulate.a = 1.0
