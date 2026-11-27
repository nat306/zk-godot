extends "res://widgets/host/api_widget.gd"
# Commanderwahl vor Spielbeginn: sichtbar, solange die Bridge die Wahl als offen meldet. Eine Kachel waehlt
# und klappt das Fenster ein; das Kreuz klappt es ohne Wahl ein, die Kachel am Rand oeffnet es wieder.

const View := preload("res://widgets/commander_select/panel.gd")

var panel: View

func start() -> void:
	panel = View.new()
	api.screen.add_child(panel)
	panel.picked.connect(_choose)
	api.state.commanders_changed.connect(_refresh)
	api.state.catalog_changed.connect(func(): panel.load_pictures())  # neuer Katalog: Bilder sind verworfen
	_refresh()

func _choose(id: String) -> void:
	if api.intents.choose_commander(id):
		panel.collapse(true)

func _refresh() -> void:
	panel.show_choice(api.state.commanders(), api.pictures)
