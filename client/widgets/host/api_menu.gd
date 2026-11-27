extends RefCounted
# Gemeinsamer Zustand des Befehlsmenues unten links (ADR 0011 W3: Widgets kennen sich nicht). Das Widget mit
# den Reitern setzt den offenen Reiter, die anderen richten sich danach. "" ist der Befehlsreiter.

signal tab_changed

var tab := ""
# Breite, die ein Widget unten rechts belegt (Minimap rechts); das Auswahlfenster bleibt links davon.
var corner := 0.0

func show_tab(name: String) -> void:
	if name != tab:
		tab = name
		tab_changed.emit()
