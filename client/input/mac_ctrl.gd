extends RefCounted
# macOS: Ctrl-Klick dient wie in Zero-K der Auswahl. Godot macht daraus schon im Fenstersystem die rechte Taste
# (platform/macos/godot_content_view.mm, mouseDown: und mouseUp:); hier wird das zurueckgedreht, bevor
# Oberflaeche und Welt das Ereignis sehen. Dies ist die einzige Stelle, die das regelt. Folge: auf dem Mac zaehlt
# auch ein Druck der rechten Taste mit gehaltenem Ctrl als linker; Rechtsklick bleibt rechte Taste oder zwei
# Finger ohne Ctrl.

var held := false  # der laufende Druck wurde umgedeutet (Ctrl darf vor dem Loslassen losgelassen werden)

# An das Fenstersignal window_input haengen: es kommt vor der Verteilung desselben Ereignisobjekts.
func adapt(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed:
				held = event.ctrl_pressed
			if held:
				event.button_index = MOUSE_BUTTON_LEFT
				event.button_mask = _swapped(event.button_mask)
				held = event.pressed
	elif event is InputEventMouseMotion and held:
		event.button_mask = _swapped(event.button_mask)

static func _swapped(mask: int) -> int:
	if not mask & MOUSE_BUTTON_MASK_RIGHT:
		return mask
	return (mask & ~MOUSE_BUTTON_MASK_RIGHT) | MOUSE_BUTTON_MASK_LEFT
