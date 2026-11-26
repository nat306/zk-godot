extends "res://widgets/host/api_widget.gd"
# Leistung: je Sekunde eine Log-Zeile, auch bei verborgener Anzeige; die Aktion debug_perf.toggle (Standard B)
# blendet die Anzeige ein und aus.

const View := preload("res://widgets/debug_perf/panel.gd")

var panel: View
var frames := 0
var worst_us := 0
var last_us := 0
var since_us := 0

func start() -> void:
	panel = View.new()
	api.screen.add_child(panel)
	api.bind("debug_perf.toggle", _toggle)

func _toggle() -> void:
	panel.visible = not panel.visible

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
	var at: int = api.state.snapshot_at
	var age := Time.get_ticks_msec() - at if at > 0 else -1
	var units: int = api.state.unit_ids().size()
	print("perf: fps=%.1f worst_ms=%.1f units=%d snapshot_age_ms=%d" % [fps, worst, units, age])
	panel.show_text("%d FPS  ·  max %d ms" % [roundi(fps), roundi(worst)])
	frames = 0
	worst_us = 0
	since_us = now
