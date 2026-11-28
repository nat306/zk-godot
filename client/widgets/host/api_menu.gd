extends RefCounted
# Gemeinsamer Zustand des Befehlsmenues unten links (ADR 0011 W3: Widgets kennen sich nicht). Das Widget mit
# den Reitern setzt den offenen Reiter, die anderen richten sich danach. "" ist der Befehlsreiter.

signal tab_changed
# A widget opened a card below its tile at the top; the others close theirs (only one is open).
signal popover_opened(id: String)

var tab := ""
# Width a widget occupies at the bottom right (minimap on the right); the selection panel stays left of it.
var corner := 0.0

func open_popover(id: String) -> void:
	popover_opened.emit(id)

func show_tab(name: String) -> void:
	if name != tab:
		tab = name
		tab_changed.emit()
