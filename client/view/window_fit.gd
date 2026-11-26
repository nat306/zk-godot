extends RefCounted
# HiDPI: Godot misst Fenster in physischen Pixeln, auf Retina waere 1280x720 nur halb so gross.
# Das Startfenster waechst um den Bildschirmfaktor; HUD und Pick-Radius folgen ueber die Streckung
# "canvas_items" (project.godot). Ein per --resolution gesetztes Fenster bleibt unveraendert.

const MARGIN := 0.9  # Platz fuer Titelleiste und Rand

static func apply(window: Window) -> void:
	var base := Vector2i(
		ProjectSettings.get_setting("display/window/size/viewport_width"),
		ProjectSettings.get_setting("display/window/size/viewport_height"))
	if window.mode != Window.MODE_WINDOWED or window.size != base:
		return
	var screen := window.current_screen
	var rect := fit(base, DisplayServer.screen_get_scale(screen), DisplayServer.screen_get_usable_rect(screen))
	if rect.size != base:
		window.size = rect.size
		window.position = rect.position

# Basisgroesse mal Faktor, im nutzbaren Bereich zentriert; nie kleiner als die Basisgroesse.
static func fit(base: Vector2i, scale: float, usable: Rect2i) -> Rect2i:
	var room := Vector2(usable.size) * MARGIN / Vector2(base)
	var factor := maxf(1.0, minf(scale, minf(room.x, room.y)))
	var size := Vector2i((Vector2(base) * factor).round())
	return Rect2i(usable.position + (usable.size - size) / 2, size)
