extends Control
# Leistung: je Sekunde eine Log-Zeile; die kleine Anzeige oben links (Bildrate) schaltet die Aktion
# debug_perf.toggle ein (Standard B, widgets/host/keys.gd).

const Style := preload("res://widgets/shared/style.gd")
const WorldState := preload("res://state/world_state.gd")
const Keys := preload("res://widgets/host/keys.gd")

var state: WorldState
var keys: Keys
var text := "– FPS"
var frames := 0
var worst_us := 0
var last_us := 0
var since_us := 0

func setup(world: WorldState) -> void:
	state = world
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = Vector2(8, 8)
	size = Vector2(150, 30)

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and keys.resolve(event) == "debug_perf.toggle":
		visible = not visible
		get_viewport().set_input_as_handled()

func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	if last_us == 0:
		last_us = now
		since_us = now
		return
	frames += 1
	worst_us = maxi(worst_us, now - last_us)
	last_us = now
	if now - since_us < 1000000:
		return
	var fps := frames * 1000000.0 / (now - since_us)
	var worst := worst_us / 1000.0
	var age := Time.get_ticks_msec() - state.snapshot_at if state.snapshot_at > 0 else -1
	print("perf: fps=%.1f worst_ms=%.1f units=%d snapshot_age_ms=%d" % [fps, worst, state.units.size(), age])
	text = "%d FPS  ·  max %d ms" % [roundi(fps), roundi(worst)]
	frames = 0
	worst_us = 0
	since_us = now
	queue_redraw()

func _draw() -> void:
	Style.panel(self, Rect2(Vector2.ZERO, size))
	Style.text(self, Vector2(12, 20), text, 12, Style.TEXT, HORIZONTAL_ALIGNMENT_LEFT, size.x - 16)
