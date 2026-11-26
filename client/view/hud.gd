extends CanvasLayer
# Statusanzeige unten links und kurzer Hinweis bei abgelehntem Befehl.

@onready var text: Label = $Chip/Row/Text
@onready var dot: Panel = $Chip/Row/Dot
@onready var toast: Label = $Toast

var waiting := false
var clock := 0.0
var fade: Tween

func _process(delta: float) -> void:
	clock += delta
	if waiting:
		dot.modulate.a = 0.55 + 0.45 * sin(clock * 3.0)

func show_waiting() -> void:
	_show("Warte auf Bridge", Color(1.0, 0.72, 0.2))
	waiting = true

# Spielzeit (30 Frames je Sekunde).
func show_frame(frame: int, paused := false) -> void:
	var seconds := frame / 30
	_show(("II  " if paused else "") + "%d:%02d" % [seconds / 60, seconds % 60],
		Color(1.0, 0.72, 0.2) if paused else Color(0.3, 0.9, 0.5))

func show_failure(message: String) -> void:
	_show(message, Color(0.95, 0.35, 0.3))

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
